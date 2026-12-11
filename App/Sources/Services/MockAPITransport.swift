import Foundation
import ShopTimeBidKit

/// Deterministic offline API used only when the app is launched with `-UITestMockAPI`
/// (UI tests and App Store screenshots). Never used in normal launches.
final class MockAPITransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var leading: [String: Double] = [:]
    private let start = Date()

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await Task.sleep(nanoseconds: 150_000_000)
        let path = request.url?.path ?? ""
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "q" })?.value ?? ""
        var status = 200
        var json: Any

        switch path {
        case "/api/search":
            json = ["query": query, "products": Self.products(for: query), "error": NSNull(), "cached": false]
        case "/api/auth/login":
            let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]
            if body?["password"] as? String == "password123" {
                json = ["user": ["id": "u1", "email": body?["email"] ?? "", "displayName": "Test Shopper"], "apiKey": "stb_mock"]
            } else {
                status = 401
                json = ["error": "Invalid email or password"]
            }
        case "/api/me":
            json = ["user": ["id": "u1", "email": "shopper@example.com", "displayName": "Test Shopper"]]
        default:
            if path.hasSuffix("/auction"), let id = path.split(separator: "/").dropLast().last.map(String.init) {
                let amount = lock.withLock { leading[id] } ?? 42
                json = ["endsAt": ISO8601DateFormatter().string(from: start.addingTimeInterval(3 * 3600 + 25 * 60)),
                        "leadingAmount": amount, "leader": "dana", "bidCount": 3, "status": "live"]
            } else if path.hasSuffix("/bid"), let id = path.split(separator: "/").dropLast().last.map(String.init) {
                let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]
                let amount = (body?["amount"] as? NSNumber)?.doubleValue ?? 0
                let current = lock.withLock { leading[id] } ?? 42
                if amount > current {
                    lock.withLock { leading[id] = amount }
                    json = ["ok": true, "leadingAmount": amount, "youAreLeading": true, "bidCount": 4]
                } else {
                    json = ["ok": false, "error": "Offer must beat $\(String(format: "%.2f", current))"]
                }
            } else {
                status = 404
                json = ["error": "Not found"]
            }
        }
        let data = try JSONSerialization.data(withJSONObject: json)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        return (data, response)
    }

    static func products(for query: String) -> [[String: Any]] {
        let q = query.isEmpty ? "item" : query
        let catalog: [(String, String, String, String, Bool)] = [
            ("Merino Crewneck \(q.capitalized)", "$89.00", "$129.00", "Nordstrom", true),
            ("Everyday \(q.capitalized) – Classic Fit", "$49.95", "", "Amazon.com", false),
            ("Premium \(q.capitalized) Pro", "$219.99", "$249.99", "Sweetwater", true),
            ("Compact \(q.capitalized)", "$24.50", "", "Target", false)
        ]
        return catalog.enumerated().map { idx, entry in
            let id = String(format: "%020lx", abs(q.hashValue % 1_000_000) * 10 + idx)
            return ["title": entry.0, "price": entry.1, "originalPrice": entry.2, "seller": entry.3, "storeName": entry.3,
                    "image": "", "url": "https://example.com/p/\(idx)", "rating": idx % 2 == 0 ? "4.6" : "",
                    "onSale": entry.4, "itemId": id, "href": "/details?item=\(id)", "buyOpen": true, "storeUrl": ""]
        }
    }
}
