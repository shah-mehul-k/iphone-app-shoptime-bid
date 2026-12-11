import Foundation

/// A live listing as returned by `GET /api/search?q=`.
///
/// Every field except `itemId` is decoded leniently: the public API returns
/// empty strings for missing values and may add or drop keys over time, so a
/// missing or mistyped field never fails the whole search.
public struct Product: Identifiable, Hashable, Codable, Sendable {
    public var itemId: String
    public var title: String
    public var price: String
    public var originalPrice: String
    public var seller: String
    public var storeName: String
    public var image: String
    public var url: String
    public var href: String
    public var storeUrl: String
    public var rating: String
    public var onSale: Bool
    public var buyOpen: Bool

    public var id: String { itemId }

    public init(
        itemId: String,
        title: String = "",
        price: String = "",
        originalPrice: String = "",
        seller: String = "",
        storeName: String = "",
        image: String = "",
        url: String = "",
        href: String = "",
        storeUrl: String = "",
        rating: String = "",
        onSale: Bool = false,
        buyOpen: Bool = false
    ) {
        self.itemId = itemId
        self.title = title
        self.price = price
        self.originalPrice = originalPrice
        self.seller = seller
        self.storeName = storeName
        self.image = image
        self.url = url
        self.href = href
        self.storeUrl = storeUrl
        self.rating = rating
        self.onSale = onSale
        self.buyOpen = buyOpen
    }

    enum CodingKeys: String, CodingKey {
        case itemId, title, price, originalPrice, seller, storeName, image, url, href, storeUrl, rating, onSale, buyOpen
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.lenientString(.itemId), !id.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .itemId, in: c, debugDescription: "Product is missing itemId")
        }
        itemId = id
        title = c.lenientString(.title) ?? ""
        price = c.lenientString(.price) ?? ""
        originalPrice = c.lenientString(.originalPrice) ?? ""
        seller = c.lenientString(.seller) ?? ""
        storeName = c.lenientString(.storeName) ?? ""
        image = c.lenientString(.image) ?? ""
        url = c.lenientString(.url) ?? ""
        href = c.lenientString(.href) ?? ""
        storeUrl = c.lenientString(.storeUrl) ?? ""
        rating = c.lenientString(.rating) ?? ""
        onSale = c.lenientBool(.onSale) ?? false
        buyOpen = c.lenientBool(.buyOpen) ?? false
    }

    // MARK: Derived values used by the UI

    /// Title without the trailing ellipsis the source sometimes adds.
    public var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "Untitled item" }
        return t
    }

    /// The merchant name, preferring `storeName` and falling back to `seller`.
    public var merchant: String {
        let s = storeName.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? seller.trimmingCharacters(in: .whitespaces) : s
    }

    public var priceValue: Decimal? { PriceParser.parse(price) }
    public var originalPriceValue: Decimal? { PriceParser.parse(originalPrice) }

    /// Whole-number markdown percentage when an original price is higher than the current one.
    public var discountPercent: Int? {
        guard let now = priceValue, let was = originalPriceValue, was > 0, was > now else { return nil }
        let pct = ((was - now) / was) * 100
        let rounded = NSDecimalNumber(decimal: pct).doubleValue.rounded()
        return rounded >= 1 ? Int(rounded) : nil
    }

    public var ratingValue: Double? {
        let cleaned = rating.trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty else { return nil }
        // Accept "4.8", "4.8/5", "4.8 out of 5".
        let numeric = cleaned.prefix { "0123456789.".contains($0) }
        guard let v = Double(numeric), v >= 0, v <= 5 else { return nil }
        return v
    }

    public var imageURL: URL? { URL.httpURL(image) }

    /// The item's ShopTimeBid details page.
    public func detailsURL(base: URL = ShopTimeBidAPI.defaultBaseURL) -> URL? {
        if !href.isEmpty, let u = URL(string: href, relativeTo: base)?.absoluteURL, u.scheme?.hasPrefix("http") == true {
            return u
        }
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        comps?.path = "/details"
        comps?.queryItems = [URLQueryItem(name: "item", value: itemId)]
        return comps?.url
    }

    /// Where the shopper completes the purchase after winning.
    public var merchantURL: URL? {
        URL.httpURL(storeUrl) ?? URL.httpURL(url)
    }
}

public struct SearchResponse: Codable, Sendable {
    public var query: String
    public var products: [Product]
    public var error: String?
    public var cached: Bool

    enum CodingKeys: String, CodingKey { case query, products, error, cached }

    public init(query: String, products: [Product], error: String? = nil, cached: Bool = false) {
        self.query = query
        self.products = products
        self.error = error
        self.cached = cached
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        query = c.lenientString(.query) ?? ""
        error = c.lenientString(.error).flatMap { $0.isEmpty ? nil : $0 }
        cached = c.lenientBool(.cached) ?? false
        // Decode products one by one so a single malformed item is skipped instead of failing the list.
        var items: [Product] = []
        if var arr = try? c.nestedUnkeyedContainer(forKey: .products) {
            while !arr.isAtEnd {
                if let p = try? arr.decode(Product.self) {
                    items.append(p)
                } else {
                    _ = try? arr.decode(AnyDecodable.self)
                }
            }
        }
        // De-duplicate by itemId while keeping order.
        var seen = Set<String>()
        products = items.filter { seen.insert($0.itemId).inserted }
    }
}

struct AnyDecodable: Decodable {}

extension KeyedDecodingContainer {
    func lenientString(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let d = try? decodeIfPresent(Double.self, forKey: key) {
            return d == d.rounded() ? String(Int(d)) : String(d)
        }
        if let b = try? decodeIfPresent(Bool.self, forKey: key) { return String(b) }
        return nil
    }

    func lenientBool(_ key: Key) -> Bool? {
        if let b = try? decodeIfPresent(Bool.self, forKey: key) { return b }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i != 0 }
        if let s = try? decodeIfPresent(String.self, forKey: key) {
            switch s.lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0", "": return false
            default: return nil
            }
        }
        return nil
    }
}

extension URL {
    /// Builds a URL only for http(s) strings; upgrades http to https.
    static func httpURL(_ string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var comps = URLComponents(string: trimmed) else { return nil }
        guard let scheme = comps.scheme?.lowercased(), scheme == "http" || scheme == "https", comps.host != nil else { return nil }
        comps.scheme = "https"
        return comps.url
    }
}
