import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import ShopTimeBidKit

/// Records requests and replies with canned responses.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    struct Reply { var status: Int; var body: String; var headers: [String: String] = [:] }
    var replies: [Reply] = []
    var error: Error?
    private(set) var requests: [URLRequest] = []

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if let error { throw error }
        let reply = replies.isEmpty ? Reply(status: 200, body: "{}") : replies.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        return (Data(reply.body.utf8), response)
    }
}

final class APIClientTests: XCTestCase {
    var transport: MockTransport!
    var client: APIClient!

    override func setUp() {
        transport = MockTransport()
        client = APIClient(transport: transport)
    }

    func body(_ r: URLRequest) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: r.httpBody ?? Data())) as? [String: Any] ?? [:]
    }

    func testSearchBuildsRequestAndDecodes() async throws {
        transport.replies = [.init(status: 200, body: ProductDecodingTests.sampleSearchJSON)]
        let r = try await client.search("  cast iron skillet ")
        XCTAssertEqual(r.products.count, 2)
        let req = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(req.httpMethod, "GET")
        XCTAssertEqual(req.url?.absoluteString, "https://shoptimebid.com/api/search?q=cast%20iron%20skillet")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"))
    }

    func testSearchValidation() async {
        await XCTAssertThrowsAsync(try await self.client.search("   "), .invalidRequest("Enter something to search for."))
        await XCTAssertThrowsAsync(try await self.client.search(String(repeating: "a", count: 201)), .invalidRequest("That search is too long."))
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testSearchSurfacesUpstreamError() async {
        transport.replies = [.init(status: 200, body: #"{"query":"x","products":[],"error":"Search is busy"}"#)]
        await XCTAssertThrowsAsync(try await self.client.search("x"), .server(status: 200, message: "Search is busy"))
    }

    func testSearchDecodingError() async {
        transport.replies = [.init(status: 200, body: "<html>")]
        do { _ = try await client.search("x"); XCTFail("expected error") } catch let e as APIError {
            if case .decoding = e {} else { XCTFail("got \(e)") }
        } catch { XCTFail("\(error)") }
    }

    func testHTTPErrorMapping() async {
        transport.replies = [
            .init(status: 401, body: #"{"error":"Sign in required"}"#),
            .init(status: 429, body: "", headers: ["Retry-After": "12"]),
            .init(status: 500, body: "oops"),
            .init(status: 404, body: #"{"error":{"message":"No such item"}}"#)
        ]
        await XCTAssertThrowsAsync(try await self.client.search("a"), .unauthorized("Sign in required"))
        await XCTAssertThrowsAsync(try await self.client.search("a"), .rateLimited(retryAfter: 12))
        await XCTAssertThrowsAsync(try await self.client.search("a"), .server(status: 500, message: nil))
        await XCTAssertThrowsAsync(try await self.client.search("a"), .server(status: 404, message: "No such item"))
        XCTAssertEqual(APIError.server(status: 500, message: nil).errorDescription?.contains("trouble"), true)
    }

    func testNetworkFailure() async {
        transport.error = APIError.network("offline")
        await XCTAssertThrowsAsync(try await self.client.search("a"), .network("offline"))
    }

    func testAuctionRequestAndIdValidation() async throws {
        transport.replies = [.init(status: 200, body: #"{"endsAt":"2026-12-11T19:00:00Z","leadingAmount":12.5,"winner":null,"bidCount":3}"#)]
        let s = try await client.auction(itemId: "83136d54e97e44c344e8")
        XCTAssertEqual(transport.requests.last?.url?.path, "/api/item/83136d54e97e44c344e8/auction")
        XCTAssertEqual(s.leadingAmount, Decimal(string: "12.5"))
        XCTAssertEqual(s.bidCount, 3)
        await XCTAssertThrowsAsync(try await self.client.auction(itemId: "../me"), .invalidRequest("Invalid item."))
        await XCTAssertThrowsAsync(try await self.client.auction(itemId: ""), .invalidRequest("Invalid item."))
    }

    func testBidRequiresSignIn() async {
        await XCTAssertThrowsAsync(try await self.client.placeBid(itemId: "abc", amount: 5), .unauthorized("Sign in to place an offer."))
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testBidSendsBearerAndAmount() async throws {
        client.credential = .apiKey("stb_test123")
        transport.replies = [.init(status: 200, body: #"{"ok":true,"leadingAmount":"12.50","leader":{"displayName":"Mehul"}}"#)]
        let r = try await client.placeBid(itemId: "abc", amount: Decimal(string: "12.499")!)
        let req = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.url?.path, "/api/item/abc/bid")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer stb_test123")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual((body(req)["amount"] as? NSNumber)?.doubleValue, 12.5)
        XCTAssertTrue(r.accepted)
        XCTAssertEqual(r.state?.leadingAmount, Decimal(string: "12.5"))
        XCTAssertEqual(r.state?.leaderName, "Mehul")
    }

    func testBidRejectedByServer() async throws {
        client.credential = .session
        transport.replies = [
            .init(status: 200, body: #"{"ok":false,"error":"Offer must beat $15.00"}"#),
            .init(status: 400, body: #"{"error":"Auction closed"}"#)
        ]
        let r = try await client.placeBid(itemId: "abc", amount: 10)
        XCTAssertFalse(r.accepted)
        XCTAssertEqual(r.message, "Offer must beat $15.00")
        XCTAssertNil(transport.requests.last?.value(forHTTPHeaderField: "Authorization"), "session auth uses cookies, not a header")
        await XCTAssertThrowsAsync(try await self.client.placeBid(itemId: "abc", amount: 10), .server(status: 400, message: "Auction closed"))
        await XCTAssertThrowsAsync(try await self.client.placeBid(itemId: "abc", amount: 0), .invalidRequest("Enter an amount greater than zero."))
    }

    func testLoginParsesKeyAndUser() async throws {
        transport.replies = [.init(status: 200, body: #"{"user":{"id":7,"email":"a@b.co","displayName":"Ann"},"apiKey":"stb_abc","sessionId":"s1"}"#)]
        let r = try await client.login(email: " a@b.co ", password: "password1")
        XCTAssertEqual(r.apiKey, "stb_abc")
        XCTAssertEqual(r.sessionId, "s1")
        XCTAssertEqual(r.user, User(id: "7", email: "a@b.co", displayName: "Ann"))
        let req = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(req.url?.path, "/api/auth/login")
        XCTAssertEqual(body(req)["email"] as? String, "a@b.co")
        XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"), "login never sends an old key")
    }

    func testLoginValidationAndFailure() async {
        await XCTAssertThrowsAsync(try await self.client.login(email: "bad", password: "password1"), .invalidRequest("Enter a valid email address."))
        await XCTAssertThrowsAsync(try await self.client.login(email: "a@b.co", password: "short"), .invalidRequest("Password must be at least 8 characters."))
        transport.replies = [.init(status: 401, body: #"{"error":"Invalid email or password"}"#)]
        await XCTAssertThrowsAsync(try await self.client.login(email: "a@b.co", password: "password1"), .unauthorized("Invalid email or password"))
    }

    func testRegisterMarksHumanAccount() async throws {
        transport.replies = [.init(status: 200, body: #"{"user":{"email":"a@b.co"},"sessionId":"s9"}"#)]
        let r = try await client.register(email: "a@b.co", password: "password1", displayName: " Ann ", extra: ["street": "1 Main St", "city": ""])
        let b = body(try XCTUnwrap(transport.requests.last))
        XCTAssertEqual(b["agent"] as? Bool, false)
        XCTAssertEqual(b["displayName"] as? String, "Ann")
        XCTAssertEqual(b["street"] as? String, "1 Main St")
        XCTAssertNil(b["city"], "empty extras are not sent")
        XCTAssertNil(r.apiKey)
        XCTAssertEqual(r.sessionId, "s9")
        XCTAssertEqual(r.user?.shortName, "a")
    }

    func testMe() async throws {
        client.credential = .apiKey("stb_x")
        transport.replies = [.init(status: 200, body: #"{"user":{"id":"u1","displayName":"Ann"}}"#), .init(status: 200, body: #"{"email":"z@z.io"}"#), .init(status: 200, body: "[]")]
        let u = try await client.me()
        XCTAssertEqual(u.displayName, "Ann")
        XCTAssertEqual(transport.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer stb_x")
        let flat = try await client.me()
        XCTAssertEqual(flat.email, "z@z.io")
        do { _ = try await client.me(); XCTFail() } catch {}
    }

    func testUserShortName() {
        XCTAssertEqual(User(displayName: "Ann").shortName, "Ann")
        XCTAssertEqual(User(email: "bob@x.com").shortName, "bob")
        XCTAssertEqual(User().shortName, "Bidder")
    }
}

func XCTAssertThrowsAsync<T>(_ expression: @autoclosure () async throws -> T, _ expected: APIError, file: StaticString = #filePath, line: UInt = #line) async {
    do {
        _ = try await expression()
        XCTFail("Expected \(expected) but nothing was thrown", file: file, line: line)
    } catch let e as APIError {
        XCTAssertEqual(e, expected, file: file, line: line)
    } catch {
        XCTFail("Unexpected error \(error)", file: file, line: line)
    }
}
