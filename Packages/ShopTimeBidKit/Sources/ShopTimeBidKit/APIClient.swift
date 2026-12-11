import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum APIError: Error, Equatable, LocalizedError, Sendable {
    case invalidRequest(String)
    case network(String)
    case unauthorized(String?)
    case server(status: Int, message: String?)
    case decoding(String)
    case rateLimited(retryAfter: TimeInterval?)

    public var errorDescription: String? {
        switch self {
        case .invalidRequest(let m): return m
        case .network: return "You appear to be offline. Check your connection and try again."
        case .unauthorized(let m): return m ?? "Please sign in to continue."
        case .server(let status, let m):
            if let m, !m.isEmpty { return m }
            return status >= 500 ? "ShopTimeBid is having trouble right now. Please try again shortly." : "The request couldn't be completed (\(status))."
        case .decoding: return "We received an unexpected response from ShopTimeBid."
        case .rateLimited: return "Too many requests. Please wait a moment and try again."
        }
    }
}

/// Abstracts the network so the client can be unit tested without real HTTP.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    public let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response): (Data, URLResponse)
        do {
            #if canImport(FoundationNetworking)
            (data, response) = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<(Data, URLResponse), Error>) in
                session.dataTask(with: request) { d, r, e in
                    if let e { cont.resume(throwing: e) }
                    else if let r { cont.resume(returning: (d ?? Data(), r)) }
                    else { cont.resume(throwing: URLError(.badServerResponse)) }
                }.resume()
            }
            #else
            (data, response) = try await session.data(for: request)
            #endif
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch {
            throw APIError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.network("No HTTP response") }
        return (data, http)
    }
}

/// How requests are authenticated.
public enum Credential: Equatable, Sendable, Codable {
    /// `Authorization: Bearer stb_...`
    case apiKey(String)
    /// The browser-style session; cookies are attached by the URL session's cookie storage.
    case session
}

public struct User: Equatable, Sendable, Codable {
    public var id: String?
    public var email: String?
    public var displayName: String?

    public init(id: String? = nil, email: String? = nil, displayName: String? = nil) {
        self.id = id
        self.email = email
        self.displayName = displayName
    }

    public var shortName: String {
        if let d = displayName, !d.isEmpty { return d }
        if let e = email, let local = e.split(separator: "@").first { return String(local) }
        return "Bidder"
    }

    static func parse(_ any: Any?) -> User? {
        guard let dict = any as? [String: Any] else { return nil }
        let l = KeyLookup(dict)
        let id = l.string(["id", "userId", "user_id", "_id"]) ?? l.int(["id", "userId"]).map(String.init)
        let user = User(id: id, email: l.string(["email"]), displayName: l.string(["displayName", "display_name", "name", "username"]))
        return (user.id == nil && user.email == nil && user.displayName == nil) ? nil : user
    }
}

public struct AuthResult: Equatable, Sendable {
    public var user: User?
    public var apiKey: String?
    public var sessionId: String?
}

public struct BidResult: Equatable, Sendable {
    public var accepted: Bool
    public var message: String?
    public var state: AuctionState?
}

public enum ShopTimeBidAPI {
    public static let defaultBaseURL = URL(string: "https://shoptimebid.com")!
}

/// Client for the public ShopTimeBid API (https://shoptimebid.com/api/docs).
public final class APIClient: @unchecked Sendable {
    public let baseURL: URL
    private let transport: HTTPTransport
    private let lock = NSLock()
    private var _credential: Credential?
    public var userAgent: String

    public init(baseURL: URL = ShopTimeBidAPI.defaultBaseURL, transport: HTTPTransport = URLSessionTransport(), credential: Credential? = nil, userAgent: String = "ShopTimeBid-iOS/1.0") {
        self.baseURL = baseURL
        self.transport = transport
        self._credential = credential
        self.userAgent = userAgent
    }

    public var credential: Credential? {
        get { lock.lock(); defer { lock.unlock() }; return _credential }
        set { lock.lock(); _credential = newValue; lock.unlock() }
    }

    // MARK: Endpoints

    public func search(_ query: String) async throws -> SearchResponse {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { throw APIError.invalidRequest("Enter something to search for.") }
        guard q.count <= 200 else { throw APIError.invalidRequest("That search is too long.") }
        let data = try await perform(makeRequest("GET", "/api/search", query: [URLQueryItem(name: "q", value: q)]))
        do {
            let response = try JSONDecoder().decode(SearchResponse.self, from: data)
            if response.products.isEmpty, let err = response.error { throw APIError.server(status: 200, message: err) }
            return response
        } catch let e as APIError {
            throw e
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    public func auction(itemId: String) async throws -> AuctionState {
        let data = try await perform(makeRequest("GET", "/api/item/\(try Self.validated(itemId))/auction"))
        return try AuctionState.parse(data: data)
    }

    public func placeBid(itemId: String, amount: Decimal) async throws -> BidResult {
        guard credential != nil else { throw APIError.unauthorized("Sign in to place an offer.") }
        let rounded = PriceParser.roundToCents(amount)
        guard rounded > 0 else { throw APIError.invalidRequest("Enter an amount greater than zero.") }
        let amountNumber = NSDecimalNumber(decimal: rounded).doubleValue
        var request = try makeRequest("POST", "/api/item/\(try Self.validated(itemId))/bid")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["amount": amountNumber])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let data = try await perform(request)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let l = KeyLookup(obj)
        let ok = l.bool(["ok", "success", "accepted"]) ?? (l.string(["error"]) == nil)
        let message = l.string(["message", "error", "detail"])
        let state = AuctionState.parse(obj)
        return BidResult(accepted: ok, message: message, state: state.isEmpty ? nil : state)
    }

    public func me() async throws -> User {
        let data = try await perform(makeRequest("GET", "/api/me"))
        let obj = try? JSONSerialization.jsonObject(with: data)
        if let dict = obj as? [String: Any], let u = User.parse(dict["user"]) ?? User.parse(dict) { return u }
        throw APIError.decoding("Unexpected /api/me response")
    }

    public func login(email: String, password: String) async throws -> AuthResult {
        let (e, p) = try Self.validatedCredentials(email: email, password: password)
        return try await auth("/api/auth/login", body: ["email": e, "password": p])
    }

    /// Registers a shopper account. `agent: false` marks it as a human account.
    public func register(email: String, password: String, displayName: String, extra: [String: String] = [:]) async throws -> AuthResult {
        let (e, p) = try Self.validatedCredentials(email: email, password: password)
        var body: [String: Any] = ["email": e, "password": p, "agent": false]
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { body["displayName"] = name }
        for (k, v) in extra where !v.isEmpty { body[k] = v }
        return try await auth("/api/auth/register", body: body)
    }

    private func auth(_ path: String, body: [String: Any]) async throws -> AuthResult {
        var request = try makeRequest("POST", path)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let data = try await perform(request, authenticate: false)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let l = KeyLookup(obj)
        return AuthResult(
            user: User.parse(obj["user"]) ?? User.parse(obj),
            apiKey: l.string(["apiKey", "api_key", "key", "token"]),
            sessionId: l.string(["sessionId", "session_id", "sid"])
        )
    }

    // MARK: Plumbing

    static func validated(_ itemId: String) throws -> String {
        let id = itemId.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty, id.count <= 64, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else {
            throw APIError.invalidRequest("Invalid item.")
        }
        return id
    }

    static func validatedCredentials(email: String, password: String) throws -> (String, String) {
        let e = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard EmailValidator.isValid(e) else { throw APIError.invalidRequest("Enter a valid email address.") }
        guard password.count >= 8 else { throw APIError.invalidRequest("Password must be at least 8 characters.") }
        return (e, password)
    }

    func makeRequest(_ method: String, _ path: String, query: [URLQueryItem] = []) throws -> URLRequest {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { throw APIError.invalidRequest("Bad base URL") }
        comps.path = path
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw APIError.invalidRequest("Bad URL") }
        var r = URLRequest(url: url, timeoutInterval: 30)
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return r
    }

    func perform(_ request: URLRequest, authenticate: Bool = true) async throws -> Data {
        var request = request
        if authenticate, case .apiKey(let key)? = credential {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200..<300:
            return data
        case 401, 403:
            throw APIError.unauthorized(Self.serverMessage(data))
        case 429:
            let retry = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw APIError.rateLimited(retryAfter: retry)
        default:
            throw APIError.server(status: response.statusCode, message: Self.serverMessage(data))
        }
    }

    static func serverMessage(_ data: Data) -> String? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let l = KeyLookup(obj)
        if let m = l.string(["error", "message", "detail", "reason"]) { return m }
        if let nested = obj["error"] as? [String: Any] { return KeyLookup(nested).string(["message", "detail"]) }
        return nil
    }
}

public enum EmailValidator {
    public static func isValid(_ email: String) -> Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."),
              !parts[1].hasPrefix("."), !parts[1].hasSuffix("."),
              !email.contains(where: { $0.isWhitespace }), email.count <= 254 else { return false }
        return true
    }
}
