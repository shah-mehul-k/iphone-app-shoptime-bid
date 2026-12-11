import Foundation

// MARK: - Bid validation

public enum BidValidation: Equatable, Sendable {
    case valid(Decimal)
    case empty
    case notANumber
    case tooManyDecimals
    case notPositive
    case tooLow(minimum: Decimal)
    case tooHigh(maximum: Decimal)

    public var message: String? {
        switch self {
        case .valid: return nil
        case .empty: return "Enter your offer."
        case .notANumber: return "Enter a number, like 12.50."
        case .tooManyDecimals: return "Use at most two decimal places."
        case .notPositive: return "Your offer must be more than $0."
        case .tooLow(let min): return "Offer at least \(PriceParser.format(min))."
        case .tooHigh(let max): return "Offers are limited to \(PriceParser.format(max)) in the app."
        }
    }
}

public enum BidValidator {
    /// Safety cap for fat-finger protection.
    public static let maximumOffer: Decimal = 100_000
    public static let defaultIncrement: Decimal = 1

    /// The lowest acceptable next offer given the current leading amount.
    public static func minimumNextBid(leading: Decimal?, increment: Decimal = defaultIncrement) -> Decimal {
        guard let leading, leading > 0 else { return Decimal(string: "0.01")! }
        return PriceParser.roundToCents(leading + increment)
    }

    public static func validate(_ input: String, leading: Decimal?, increment: Decimal = defaultIncrement) -> BidValidation {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
        guard !trimmed.isEmpty else { return .empty }
        guard trimmed.allSatisfy({ $0.isNumber || $0 == "." }), trimmed.filter({ $0 == "." }).count <= 1,
              let value = Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX")) else { return .notANumber }
        if let dot = trimmed.firstIndex(of: "."), trimmed.distance(from: dot, to: trimmed.endIndex) - 1 > 2 { return .tooManyDecimals }
        guard value > 0 else { return .notPositive }
        guard value <= maximumOffer else { return .tooHigh(maximum: maximumOffer) }
        let minimum = minimumNextBid(leading: leading, increment: increment)
        if let leading, leading > 0, value < minimum { return .tooLow(minimum: minimum) }
        return .valid(value)
    }

    /// Quick-pick offers shown as chips: the minimum and two step-ups.
    public static func suggestions(leading: Decimal?, listPrice: Decimal?) -> [Decimal] {
        let base: Decimal
        if let leading, leading > 0 {
            base = minimumNextBid(leading: leading)
        } else if let listPrice, listPrice > 0 {
            // Opening offers at roughly 50%, 65% and 80% of the list price, rounded to whole dollars.
            return [0.5, 0.65, 0.8].map { roundDollar(listPrice * Decimal($0)) }.filter { $0 > 0 }.uniqued()
        } else {
            return [5, 10, 25]
        }
        let step: Decimal = base < 50 ? 1 : (base < 500 ? 5 : 25)
        return [base, PriceParser.roundToCents(base + step), PriceParser.roundToCents(base + step * 3)]
    }

    static func roundDollar(_ d: Decimal) -> Decimal {
        var input = d
        var result = Decimal()
        NSDecimalRound(&result, &input, 0, .plain)
        return max(result, 1)
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

// MARK: - Countdown

public enum CountdownFormatter {
    /// "2d 4h", "3h 05m", "4:07", "0:09"
    public static func string(for interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.down)))
        let days = total / 86_400
        let hours = (total % 86_400) / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return String(format: "%dh %02dm", hours, minutes) }
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// VoiceOver-friendly phrasing.
    public static func spoken(for interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.down)))
        let days = total / 86_400, hours = (total % 86_400) / 3600, minutes = (total % 3600) / 60, seconds = total % 60
        var parts: [String] = []
        func add(_ n: Int, _ unit: String) { if n > 0 { parts.append("\(n) \(unit)\(n == 1 ? "" : "s")") } }
        add(days, "day"); add(hours, "hour"); add(minutes, "minute")
        if days == 0 && hours == 0 { add(seconds, "second") }
        return parts.isEmpty ? "Ended" : parts.joined(separator: ", ") + " left"
    }

    /// True in the final minute, when the UI turns urgent.
    public static func isUrgent(_ interval: TimeInterval) -> Bool { interval > 0 && interval <= 60 }
}

// MARK: - Deep links

public enum DeepLink: Equatable, Sendable {
    case home
    case search(String)
    case item(String)
    case watchlist
    case account

    /// Parses https://shoptimebid.com/... links and shoptimebid:// links.
    public static func parse(_ url: URL) -> DeepLink? {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let scheme = comps.scheme?.lowercased()
        var path = comps.path
        if scheme == "shoptimebid" {
            // shoptimebid://item/abc or shoptimebid://search?q=x
            path = "/" + (comps.host ?? "") + comps.path
        } else if scheme == "https" || scheme == "http" {
            guard let host = comps.host?.lowercased(), host == "shoptimebid.com" || host == "www.shoptimebid.com" else { return nil }
        } else {
            return nil
        }
        let items = comps.queryItems ?? []
        func q(_ name: String) -> String? {
            items.first(where: { $0.name == name })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let segments = path.split(separator: "/").map(String.init)
        switch segments.first?.lowercased() {
        case nil, "": return .home
        case "search":
            if let term = q("q"), !term.isEmpty { return .search(term) }
            return .search("")
        case "details":
            if let id = q("item"), (try? APIClient.validated(id)) != nil { return .item(id) }
            return nil
        case "item":
            if segments.count > 1, (try? APIClient.validated(segments[1])) != nil { return .item(segments[1]) }
            return nil
        case "watchlist": return .watchlist
        case "account", "login", "register": return .account
        default: return nil
        }
    }
}

// MARK: - Watchlist

public struct WatchedItem: Codable, Equatable, Identifiable, Sendable {
    public var product: Product
    public var addedAt: Date
    public var endsAt: Date?
    public var reminderScheduled: Bool
    public var lastOffer: Decimal?

    public var id: String { product.itemId }

    public init(product: Product, addedAt: Date = Date(), endsAt: Date? = nil, reminderScheduled: Bool = false, lastOffer: Decimal? = nil) {
        self.product = product
        self.addedAt = addedAt
        self.endsAt = endsAt
        self.reminderScheduled = reminderScheduled
        self.lastOffer = lastOffer
    }
}

/// Simple key-value persistence so stores can be tested without UserDefaults.
public protocol KeyValueStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
}

public final class InMemoryKeyValueStore: KeyValueStore {
    private var storage: [String: Data] = [:]
    public init() {}
    public func data(forKey key: String) -> Data? { storage[key] }
    public func set(_ data: Data?, forKey key: String) { storage[key] = data }
}

public final class UserDefaultsKeyValueStore: KeyValueStore {
    private let defaults: UserDefaults
    public init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func data(forKey key: String) -> Data? { defaults.data(forKey: key) }
    public func set(_ data: Data?, forKey key: String) { defaults.set(data, forKey: key) }
}

/// Items the shopper is following, newest first, persisted locally on the device only.
public final class Watchlist {
    public static let storageKey = "watchlist.v1"
    public static let maxItems = 200
    private let store: KeyValueStore
    public private(set) var items: [WatchedItem]

    public init(store: KeyValueStore) {
        self.store = store
        if let data = store.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([WatchedItem].self, from: data) {
            items = decoded
        } else {
            items = []
        }
    }

    public func contains(_ itemId: String) -> Bool { items.contains { $0.id == itemId } }

    public func item(_ itemId: String) -> WatchedItem? { items.first { $0.id == itemId } }

    @discardableResult
    public func toggle(_ product: Product) -> Bool {
        if contains(product.itemId) {
            remove(product.itemId)
            return false
        }
        add(product)
        return true
    }

    public func add(_ product: Product, endsAt: Date? = nil) {
        if let idx = items.firstIndex(where: { $0.id == product.itemId }) {
            items[idx].product = product
            if let endsAt { items[idx].endsAt = endsAt }
        } else {
            items.insert(WatchedItem(product: product, endsAt: endsAt), at: 0)
            if items.count > Self.maxItems { items.removeLast(items.count - Self.maxItems) }
        }
        save()
    }

    public func remove(_ itemId: String) {
        items.removeAll { $0.id == itemId }
        save()
    }

    public func update(_ itemId: String, _ change: (inout WatchedItem) -> Void) {
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        change(&items[idx])
        save()
    }

    public func removeAll() {
        items = []
        save()
    }

    private func save() {
        store.set(try? JSONEncoder().encode(items), forKey: Self.storageKey)
    }
}

/// Recent search terms, most recent first, de-duplicated case-insensitively.
public final class RecentSearches {
    public static let storageKey = "recentSearches.v1"
    public static let limit = 10
    private let store: KeyValueStore
    public private(set) var terms: [String]

    public init(store: KeyValueStore) {
        self.store = store
        if let data = store.data(forKey: Self.storageKey), let t = try? JSONDecoder().decode([String].self, from: data) {
            terms = t
        } else {
            terms = []
        }
    }

    public func record(_ term: String) {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        terms.removeAll { $0.caseInsensitiveCompare(t) == .orderedSame }
        terms.insert(t, at: 0)
        if terms.count > Self.limit { terms = Array(terms.prefix(Self.limit)) }
        store.set(try? JSONEncoder().encode(terms), forKey: Self.storageKey)
    }

    public func remove(_ term: String) {
        terms.removeAll { $0 == term }
        store.set(try? JSONEncoder().encode(terms), forKey: Self.storageKey)
    }

    public func clear() {
        terms = []
        store.set(nil, forKey: Self.storageKey)
    }
}

// MARK: - Home catalog

/// Curated shelves mirroring the topics featured on shoptimebid.com's front page.
public struct Shelf: Identifiable, Hashable, Sendable {
    public var id: String { query }
    public let title: String
    public let subtitle: String
    public let query: String
    public let symbol: String

    public init(title: String, subtitle: String, query: String, symbol: String) {
        self.title = title
        self.subtitle = subtitle
        self.query = query
        self.symbol = symbol
    }
}

public enum Catalog {
    public static let quickSearches = ["Sweater", "Running shoes", "Cast iron skillet", "Noise cancelling headphones", "Desk lamp"]

    public static let shelves: [Shelf] = [
        Shelf(title: "Headphones", subtitle: "Open or closed, find your sound", query: "headphones", symbol: "headphones"),
        Shelf(title: "Bluetooth trackers", subtitle: "Smarter ways to find things", query: "bluetooth tracker", symbol: "location.circle"),
        Shelf(title: "Travel mugs", subtitle: "Less spill stress", query: "travel mug", symbol: "cup.and.saucer"),
        Shelf(title: "Winter gloves", subtitle: "Built for cold, wet and motion", query: "winter gloves", symbol: "hand.raised"),
        Shelf(title: "Turntables", subtitle: "Portability or setup flexibility", query: "turntable", symbol: "opticaldisc")
    ]
}
