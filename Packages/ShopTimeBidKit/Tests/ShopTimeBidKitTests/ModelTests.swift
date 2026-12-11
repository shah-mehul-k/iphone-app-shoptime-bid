import XCTest
@testable import ShopTimeBidKit

final class ProductDecodingTests: XCTestCase {
    /// Mirrors the real `/api/search?q=sweater` shape observed on 2026-12-11.
    static let sampleSearchJSON = """
    {
      "query": "sweater",
      "sourceUrl": "https://www.bing.com/shop?q=sweater",
      "products": [
        {
          "title": "Zegna Oasi Cashmere Crewneck S…",
          "price": "$1,790.00",
          "originalPrice": "",
          "seller": "Bloomingdale's",
          "image": "https://th.bing.com/th/id/OPHS.dAF3dmnQy7bqVw474C474?w=474&h=474&c=17&o=5&pid=21.1&qlt=100",
          "url": "https://www.bing.com/shop/entitydetails?q=sweater&filters=x",
          "rating": "",
          "onSale": false,
          "itemId": "83136d54e97e44c344e8",
          "href": "/details?item=83136d54e97e44c344e8&src=aHR0cHM6Ly9leGFtcGxlLmNvbQ",
          "buyOpen": false,
          "storeUrl": "",
          "storeName": "Bloomingdale's"
        },
        {
          "title": "Aubin Prestwick Shetland Crew Nec…",
          "price": "$119.25",
          "originalPrice": "$159.00",
          "seller": "Bloomingdale's",
          "image": "http://th.bing.com/th/id/abc",
          "url": "https://www.bing.com/shop/x",
          "rating": "4.8",
          "onSale": true,
          "itemId": "aa11bb22cc33dd44ee55",
          "href": "/details?item=aa11bb22cc33dd44ee55",
          "buyOpen": true,
          "storeUrl": "https://www.bloomingdales.com/shop/product/123",
          "storeName": ""
        },
        { "title": "No id, should be skipped", "price": "$1.00" },
        { "title": "Duplicate", "itemId": "83136d54e97e44c344e8" },
        "garbage"
      ],
      "error": null,
      "cached": false
    }
    """

    func decodeSample() throws -> SearchResponse {
        try JSONDecoder().decode(SearchResponse.self, from: Data(Self.sampleSearchJSON.utf8))
    }

    func testDecodesRealShapeAndSkipsBadItems() throws {
        let r = try decodeSample()
        XCTAssertEqual(r.query, "sweater")
        XCTAssertNil(r.error)
        XCTAssertFalse(r.cached)
        XCTAssertEqual(r.products.map(\.itemId), ["83136d54e97e44c344e8", "aa11bb22cc33dd44ee55"])
    }

    func testDerivedFields() throws {
        let r = try decodeSample()
        let a = r.products[0], b = r.products[1]
        XCTAssertEqual(a.priceValue, Decimal(string: "1790"))
        XCTAssertNil(a.originalPriceValue)
        XCTAssertNil(a.discountPercent)
        XCTAssertNil(a.ratingValue)
        XCTAssertEqual(a.merchant, "Bloomingdale's")
        XCTAssertEqual(b.merchant, "Bloomingdale's", "falls back to seller when storeName empty")
        XCTAssertEqual(b.discountPercent, 25)
        XCTAssertEqual(b.ratingValue, 4.8)
        XCTAssertTrue(b.onSale)
        XCTAssertEqual(b.imageURL?.scheme, "https", "http images are upgraded for ATS")
        XCTAssertEqual(b.merchantURL?.host, "www.bloomingdales.com", "storeUrl preferred")
        XCTAssertEqual(a.merchantURL?.host, "www.bing.com", "falls back to url")
    }

    func testDetailsURL() throws {
        let r = try decodeSample()
        XCTAssertEqual(r.products[0].detailsURL()?.absoluteString,
                       "https://shoptimebid.com/details?item=83136d54e97e44c344e8&src=aHR0cHM6Ly9leGFtcGxlLmNvbQ")
        let bare = Product(itemId: "abc123")
        XCTAssertEqual(bare.detailsURL()?.absoluteString, "https://shoptimebid.com/details?item=abc123")
    }

    func testLenientTypes() throws {
        let json = #"{"itemId": 12345, "title": "X", "price": 19.5, "onSale": "true", "buyOpen": 1, "rating": 4}"#
        let p = try JSONDecoder().decode(Product.self, from: Data(json.utf8))
        XCTAssertEqual(p.itemId, "12345")
        XCTAssertEqual(p.price, "19.5")
        XCTAssertTrue(p.onSale)
        XCTAssertTrue(p.buyOpen)
        XCTAssertEqual(p.ratingValue, 4)
    }

    func testEmptyTitleAndRejectsNonHTTPImage() {
        let p = Product(itemId: "a", title: "  ", image: "javascript:alert(1)")
        XCTAssertEqual(p.displayTitle, "Untitled item")
        XCTAssertNil(p.imageURL)
    }

    func testProductRoundTripsThroughCodable() throws {
        let r = try decodeSample()
        let data = try JSONEncoder().encode(r.products[1])
        XCTAssertEqual(try JSONDecoder().decode(Product.self, from: data), r.products[1])
    }

    func testMissingProductsKey() throws {
        let r = try JSONDecoder().decode(SearchResponse.self, from: Data(#"{"query":"x","error":"Upstream blocked"}"#.utf8))
        XCTAssertTrue(r.products.isEmpty)
        XCTAssertEqual(r.error, "Upstream blocked")
    }
}

final class PriceParserTests: XCTestCase {
    func testParsesCommonFormats() {
        XCTAssertEqual(PriceParser.parse("$1,790.00"), Decimal(string: "1790"))
        XCTAssertEqual(PriceParser.parse("$119.25"), Decimal(string: "119.25"))
        XCTAssertEqual(PriceParser.parse("US $12"), 12)
        XCTAssertEqual(PriceParser.parse("1.234,50 €"), Decimal(string: "1234.5"))
        XCTAssertEqual(PriceParser.parse("12,50"), Decimal(string: "12.5"))
        XCTAssertEqual(PriceParser.parse("1,234"), 1234)
        XCTAssertEqual(PriceParser.parse("$10.00 - $20.00"), 10)
        XCTAssertEqual(PriceParser.parse("$1,234,567.89"), Decimal(string: "1234567.89"))
    }

    func testRejectsNonPrices() {
        XCTAssertNil(PriceParser.parse(""))
        XCTAssertNil(PriceParser.parse("Free shipping"))
        XCTAssertNil(PriceParser.parse("$"))
    }

    func testFormatAndRound() {
        XCTAssertEqual(PriceParser.format(Decimal(string: "12.5")!), "$12.50")
        XCTAssertEqual(PriceParser.format(1790), "$1,790.00")
        XCTAssertEqual(PriceParser.roundToCents(Decimal(string: "12.345")!), Decimal(string: "12.35"))
    }
}

final class BidValidatorTests: XCTestCase {
    func testValidation() {
        XCTAssertEqual(BidValidator.validate("", leading: nil), .empty)
        XCTAssertEqual(BidValidator.validate("abc", leading: nil), .notANumber)
        XCTAssertEqual(BidValidator.validate("1.2.3", leading: nil), .notANumber)
        XCTAssertEqual(BidValidator.validate("-5", leading: nil), .notANumber)
        XCTAssertEqual(BidValidator.validate("0", leading: nil), .notPositive)
        XCTAssertEqual(BidValidator.validate("12.345", leading: nil), .tooManyDecimals)
        XCTAssertEqual(BidValidator.validate("$12.50", leading: nil), .valid(Decimal(string: "12.5")!))
        XCTAssertEqual(BidValidator.validate("1,250", leading: nil), .valid(1250))
        XCTAssertEqual(BidValidator.validate("200000", leading: nil), .tooHigh(maximum: 100_000))
    }

    func testMustBeatLeadingByIncrement() {
        XCTAssertEqual(BidValidator.validate("10.50", leading: 10), .tooLow(minimum: 11))
        XCTAssertEqual(BidValidator.validate("11", leading: 10), .valid(11))
        XCTAssertEqual(BidValidator.minimumNextBid(leading: nil), Decimal(string: "0.01"))
        XCTAssertNotNil(BidValidation.tooLow(minimum: 11).message)
        XCTAssertNil(BidValidation.valid(1).message)
    }

    func testSuggestions() {
        XCTAssertEqual(BidValidator.suggestions(leading: 10, listPrice: nil), [11, 12, 14])
        XCTAssertEqual(BidValidator.suggestions(leading: 100, listPrice: nil), [101, 106, 116])
        XCTAssertEqual(BidValidator.suggestions(leading: nil, listPrice: 100), [50, 65, 80])
        XCTAssertEqual(BidValidator.suggestions(leading: nil, listPrice: nil), [5, 10, 25])
        XCTAssertEqual(BidValidator.suggestions(leading: nil, listPrice: Decimal(string: "0.5")), [1])
    }
}

final class CountdownTests: XCTestCase {
    func testFormatting() {
        XCTAssertEqual(CountdownFormatter.string(for: 0), "0:00")
        XCTAssertEqual(CountdownFormatter.string(for: -5), "0:00")
        XCTAssertEqual(CountdownFormatter.string(for: 9.9), "0:09")
        XCTAssertEqual(CountdownFormatter.string(for: 247), "4:07")
        XCTAssertEqual(CountdownFormatter.string(for: 3 * 3600 + 5 * 60), "3h 05m")
        XCTAssertEqual(CountdownFormatter.string(for: 2 * 86_400 + 4 * 3600 + 30), "2d 4h")
    }

    func testSpokenAndUrgency() {
        XCTAssertEqual(CountdownFormatter.spoken(for: 61), "1 minute, 1 second left")
        XCTAssertEqual(CountdownFormatter.spoken(for: 2 * 3600 + 60), "2 hours, 1 minute left")
        XCTAssertEqual(CountdownFormatter.spoken(for: 0), "Ended")
        XCTAssertTrue(CountdownFormatter.isUrgent(30))
        XCTAssertFalse(CountdownFormatter.isUrgent(0))
        XCTAssertFalse(CountdownFormatter.isUrgent(61))
    }
}

final class DeepLinkTests: XCTestCase {
    func url(_ s: String) -> URL { URL(string: s)! }

    func testWebLinks() {
        XCTAssertEqual(DeepLink.parse(url("https://shoptimebid.com/")), .home)
        XCTAssertEqual(DeepLink.parse(url("https://shoptimebid.com")), .home)
        XCTAssertEqual(DeepLink.parse(url("https://www.shoptimebid.com/search?q=Desk%20lamp")), .search("Desk lamp"))
        XCTAssertEqual(DeepLink.parse(url("https://shoptimebid.com/details?item=83136d54e97e44c344e8&src=abc")), .item("83136d54e97e44c344e8"))
        XCTAssertEqual(DeepLink.parse(url("https://shoptimebid.com/login?next=%2F")), .account)
    }

    func testCustomScheme() {
        XCTAssertEqual(DeepLink.parse(url("shoptimebid://item/abc123")), .item("abc123"))
        XCTAssertEqual(DeepLink.parse(url("shoptimebid://search?q=gloves")), .search("gloves"))
        XCTAssertEqual(DeepLink.parse(url("shoptimebid://watchlist")), .watchlist)
    }

    func testRejectsForeignAndMalformed() {
        XCTAssertNil(DeepLink.parse(url("https://evil.example.com/details?item=abc")))
        XCTAssertNil(DeepLink.parse(url("https://shoptimebid.com/details")))
        XCTAssertNil(DeepLink.parse(url("https://shoptimebid.com/details?item=../../etc")))
        XCTAssertNil(DeepLink.parse(url("ftp://shoptimebid.com/")))
        XCTAssertNil(DeepLink.parse(url("https://shoptimebid.com/blog")))
    }
}

final class StoreTests: XCTestCase {
    func testWatchlistPersistsAndToggles() {
        let kv = InMemoryKeyValueStore()
        let w = Watchlist(store: kv)
        let p = Product(itemId: "a1", title: "Lamp")
        XCTAssertTrue(w.toggle(p))
        XCTAssertTrue(w.contains("a1"))
        w.add(Product(itemId: "b2", title: "Mug"), endsAt: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(w.items.map(\.id), ["b2", "a1"], "newest first")

        let reloaded = Watchlist(store: kv)
        XCTAssertEqual(reloaded.items.map(\.id), ["b2", "a1"])
        XCTAssertEqual(reloaded.item("b2")?.endsAt, Date(timeIntervalSince1970: 100))

        reloaded.update("a1") { $0.reminderScheduled = true; $0.lastOffer = 12 }
        XCTAssertEqual(Watchlist(store: kv).item("a1")?.lastOffer, 12)

        XCTAssertFalse(reloaded.toggle(p))
        XCTAssertFalse(Watchlist(store: kv).contains("a1"))
        reloaded.removeAll()
        XCTAssertTrue(Watchlist(store: kv).items.isEmpty)
    }

    func testWatchlistAddUpdatesExistingWithoutDuplicating() {
        let w = Watchlist(store: InMemoryKeyValueStore())
        w.add(Product(itemId: "a", title: "Old"))
        w.add(Product(itemId: "a", title: "New"))
        XCTAssertEqual(w.items.count, 1)
        XCTAssertEqual(w.items[0].product.title, "New")
    }

    func testWatchlistCap() {
        let w = Watchlist(store: InMemoryKeyValueStore())
        for i in 0..<(Watchlist.maxItems + 5) { w.add(Product(itemId: "i\(i)")) }
        XCTAssertEqual(w.items.count, Watchlist.maxItems)
        XCTAssertEqual(w.items.first?.id, "i\(Watchlist.maxItems + 4)")
    }

    func testCorruptStorageStartsEmpty() {
        let kv = InMemoryKeyValueStore()
        kv.set(Data("not json".utf8), forKey: Watchlist.storageKey)
        XCTAssertTrue(Watchlist(store: kv).items.isEmpty)
    }

    func testRecentSearches() {
        let kv = InMemoryKeyValueStore()
        let r = RecentSearches(store: kv)
        r.record("Sweater"); r.record("  "); r.record("lamp"); r.record("sweater")
        XCTAssertEqual(r.terms, ["sweater", "lamp"])
        for i in 0..<20 { r.record("t\(i)") }
        XCTAssertEqual(r.terms.count, RecentSearches.limit)
        XCTAssertEqual(RecentSearches(store: kv).terms.first, "t19")
        r.remove("t19")
        XCTAssertEqual(r.terms.first, "t18")
        r.clear()
        XCTAssertTrue(RecentSearches(store: kv).terms.isEmpty)
    }

    func testEmailValidator() {
        XCTAssertTrue(EmailValidator.isValid("a@b.co"))
        XCTAssertFalse(EmailValidator.isValid("a@b"))
        XCTAssertFalse(EmailValidator.isValid("a b@c.com"))
        XCTAssertFalse(EmailValidator.isValid("@c.com"))
        XCTAssertFalse(EmailValidator.isValid("a@.com"))
    }

    func testCatalog() {
        XCTAssertEqual(Catalog.quickSearches.count, 5)
        XCTAssertEqual(Set(Catalog.shelves.map(\.id)).count, Catalog.shelves.count)
    }
}
