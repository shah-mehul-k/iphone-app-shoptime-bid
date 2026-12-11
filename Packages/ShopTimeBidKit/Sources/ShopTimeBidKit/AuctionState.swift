import Foundation

/// The state of a timed offer, from `GET /api/item/{itemId}/auction`.
///
/// The public docs describe this response as "a clock, the leading amount, and
/// winner fields" without fixing key names, so the parser looks for the common
/// spellings (and one level of nesting, e.g. `{ "auction": { ... } }`). Anything
/// it can't read stays `nil` and the UI shows a "view on web" fallback.
public struct AuctionState: Equatable, Sendable {
    public enum Status: String, Equatable, Sendable {
        case notStarted, live, ended, unknown
    }

    public var endsAt: Date?
    public var secondsRemaining: TimeInterval?
    public var leadingAmount: Decimal?
    public var leaderName: String?
    public var winnerName: String?
    public var bidCount: Int?
    public var isLeaderCurrentUser: Bool?
    public var serverStatus: String?
    public var fetchedAt: Date

    public init(
        endsAt: Date? = nil,
        secondsRemaining: TimeInterval? = nil,
        leadingAmount: Decimal? = nil,
        leaderName: String? = nil,
        winnerName: String? = nil,
        bidCount: Int? = nil,
        isLeaderCurrentUser: Bool? = nil,
        serverStatus: String? = nil,
        fetchedAt: Date = Date()
    ) {
        self.endsAt = endsAt
        self.secondsRemaining = secondsRemaining
        self.leadingAmount = leadingAmount
        self.leaderName = leaderName
        self.winnerName = winnerName
        self.bidCount = bidCount
        self.isLeaderCurrentUser = isLeaderCurrentUser
        self.serverStatus = serverStatus
        self.fetchedAt = fetchedAt
    }

    /// Best estimate of when the clock runs out.
    public var effectiveEndDate: Date? {
        if let endsAt { return endsAt }
        if let secondsRemaining { return fetchedAt.addingTimeInterval(secondsRemaining) }
        return nil
    }

    public func remaining(at now: Date = Date()) -> TimeInterval? {
        guard let end = effectiveEndDate else { return nil }
        return max(0, end.timeIntervalSince(now))
    }

    public func status(at now: Date = Date()) -> Status {
        if let s = serverStatus?.lowercased() {
            if ["ended", "closed", "finished", "complete", "completed", "won", "sold", "expired"].contains(s) { return .ended }
            if ["live", "open", "active", "running", "started", "bidding"].contains(s) { return remaining(at: now) == 0 ? .ended : .live }
            if ["pending", "idle", "notstarted", "not_started", "waiting", "new"].contains(s) { return .notStarted }
        }
        if winnerName != nil, let r = remaining(at: now), r == 0 { return .ended }
        if let r = remaining(at: now) { return r > 0 ? .live : .ended }
        if leadingAmount == nil && (bidCount ?? 0) == 0 { return .notStarted }
        return .unknown
    }

    /// True when the parser found nothing useful at all.
    public var isEmpty: Bool {
        endsAt == nil && secondsRemaining == nil && leadingAmount == nil && leaderName == nil
            && winnerName == nil && bidCount == nil && serverStatus == nil
    }

    // MARK: Parsing

    public static func parse(data: Data, now: Date = Date()) throws -> AuctionState {
        let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        guard let dict = object as? [String: Any] else {
            throw APIError.decoding("Auction response was not an object")
        }
        return parse(dict, now: now)
    }

    public static func parse(_ root: [String: Any], now: Date = Date()) -> AuctionState {
        // Merge the root with common wrapper objects so nested shapes work too.
        var merged = root
        for wrapper in ["auction", "state", "data", "result", "item", "clock"] {
            if let inner = root[wrapper] as? [String: Any] {
                for (k, v) in inner where merged[k] == nil || k == wrapper { merged[k] = v }
                if wrapper == "clock" { merged["clock"] = inner }
            }
        }
        let lookup = KeyLookup(merged)

        var state = AuctionState(fetchedAt: now)

        state.endsAt = lookup.date(["endsAt", "endAt", "ends_at", "end_at", "endTime", "end_time", "deadline", "closesAt", "closes_at", "expiresAt", "expires_at", "clockEndsAt", "clockEnd"])
            ?? (merged["clock"] as? [String: Any]).flatMap { KeyLookup($0).date(["endsAt", "endAt", "end", "deadline", "expiresAt"]) }

        state.secondsRemaining = lookup.seconds(["secondsRemaining", "secondsLeft", "remainingSeconds", "seconds_remaining", "remaining", "timeLeft", "time_left", "timeRemaining", "remainingMs", "msRemaining", "msLeft", "remaining_ms"])
            ?? (merged["clock"] as? [String: Any]).flatMap { KeyLookup($0).seconds(["secondsRemaining", "remaining", "secondsLeft", "remainingMs", "msLeft", "seconds"]) }
            ?? lookup.seconds(["clock"])

        state.leadingAmount = lookup.amount(["leadingAmount", "leading", "leadingBid", "leading_amount", "highBid", "highestBid", "high_bid", "currentBid", "current_bid", "currentAmount", "amount", "topBid", "bestOffer"])

        state.leaderName = lookup.name(["leader", "leadingBidder", "leadingUser", "leaderName", "leader_name", "highBidder", "topBidder"])
        state.winnerName = lookup.name(["winner", "winnerName", "winner_name", "winningBidder", "wonBy"])
        state.bidCount = lookup.int(["bidCount", "bids", "bid_count", "numBids", "totalBids", "offers", "offerCount"])
        state.isLeaderCurrentUser = lookup.bool(["youAreLeading", "isLeader", "isLeading", "leading_is_you", "youLead", "isWinner", "youWon"])
        state.serverStatus = lookup.string(["status", "state", "phase"])
        if state.serverStatus == nil, let open = lookup.bool(["open", "isOpen", "live", "isLive", "active"]) {
            state.serverStatus = open ? "live" : "ended"
        } else if state.serverStatus == nil, let ended = lookup.bool(["ended", "closed", "isClosed", "isEnded", "finished"]) {
            state.serverStatus = ended ? "ended" : "live"
        }
        return state
    }
}

/// Case- and separator-insensitive key lookup over a JSON dictionary.
struct KeyLookup {
    private var table: [String: Any] = [:]

    init(_ dict: [String: Any]) {
        for (k, v) in dict { table[Self.normalize(k)] = v }
    }

    static func normalize(_ key: String) -> String {
        key.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    func raw(_ keys: [String]) -> (key: String, value: Any)? {
        for k in keys {
            if let v = table[Self.normalize(k)], !(v is NSNull) { return (k, v) }
        }
        return nil
    }

    func string(_ keys: [String]) -> String? {
        guard let (_, v) = raw(keys) else { return nil }
        if let s = v as? String { return s.isEmpty ? nil : s }
        return nil
    }

    func int(_ keys: [String]) -> Int? {
        guard let (_, v) = raw(keys) else { return nil }
        if let n = jsonNumber(v) { return n.intValue }
        if let s = v as? String { return Int(s) }
        if let arr = v as? [Any] { return arr.count }
        return nil
    }

    func bool(_ keys: [String]) -> Bool? {
        guard let (_, v) = raw(keys) else { return nil }
        if isJSONBool(v), let b = (v as? Bool) ?? (v as? NSNumber)?.boolValue { return b }
        if let s = v as? String { return ["true", "yes", "1"].contains(s.lowercased()) ? true : (["false", "no", "0"].contains(s.lowercased()) ? false : nil) }
        return nil
    }

    func amount(_ keys: [String]) -> Decimal? {
        guard let (_, v) = raw(keys) else { return nil }
        return Self.amount(from: v)
    }

    static func amount(from v: Any) -> Decimal? {
        if let n = jsonNumber(v) {
            return Decimal(string: n.stringValue, locale: Locale(identifier: "en_US_POSIX"))
        }
        if let s = v as? String { return PriceParser.parse(s) }
        if let d = v as? [String: Any] {
            let inner = KeyLookup(d)
            return inner.amount(["amount", "value", "price", "bid"])
        }
        return nil
    }

    func name(_ keys: [String]) -> String? {
        guard let (_, v) = raw(keys) else { return nil }
        if let s = v as? String { return s.isEmpty ? nil : s }
        if let d = v as? [String: Any] {
            let inner = KeyLookup(d)
            return inner.string(["displayName", "display_name", "name", "username", "handle", "email", "id"])
        }
        return nil
    }

    /// Seconds from a key; values ending in "ms" (key) or that look like milliseconds are converted.
    func seconds(_ keys: [String]) -> TimeInterval? {
        guard let (key, v) = raw(keys) else { return nil }
        var value: Double?
        if let n = jsonNumber(v) { value = n.doubleValue }
        else if let s = v as? String { value = Double(s) ?? Self.parseClockString(s) }
        guard var seconds = value, seconds.isFinite, seconds >= 0 else { return nil }
        if key.lowercased().contains("ms") { seconds /= 1000 }
        return seconds
    }

    /// "01:02:03" or "02:03" → seconds.
    static func parseClockString(_ s: String) -> Double? {
        let parts = s.split(separator: ":").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard !parts.isEmpty, parts.count <= 3, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }

    func date(_ keys: [String]) -> Date? {
        guard let (_, v) = raw(keys) else { return nil }
        return Self.date(from: v)
    }

    static func date(from v: Any) -> Date? {
        if let n = jsonNumber(v) {
            let d = n.doubleValue
            guard d > 0 else { return nil }
            // Epoch milliseconds vs seconds.
            return Date(timeIntervalSince1970: d > 100_000_000_000 ? d / 1000 : d)
        }
        if let s = v as? String {
            if let d = Double(s) { return date(from: NSNumber(value: d)) }
            return ISO8601.parse(s)
        }
        return nil
    }
}

enum ISO8601 {
    static func parse(_ s: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFraction.date(from: s) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: s) { return d }
        // "2026-12-11 18:35:21" (assume UTC)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSS"] {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}

/// Whether a JSON value is a boolean (as opposed to a number, which NSNumber also represents).
func isJSONBool(_ v: Any) -> Bool {
    #if canImport(Darwin)
    if let n = v as? NSNumber { return CFGetTypeID(n) == CFBooleanGetTypeID() }
    return v is Bool
    #else
    if type(of: v) == Bool.self { return true }
    if let n = v as? NSNumber {
        let t = String(cString: n.objCType)
        return t == "c" || t == "B"
    }
    return false
    #endif
}

/// A JSON number that is not a boolean.
func jsonNumber(_ v: Any) -> NSNumber? {
    if isJSONBool(v) { return nil }
    if let n = v as? NSNumber { return n }
    if let d = v as? Double { return NSNumber(value: d) }
    if let i = v as? Int { return NSNumber(value: i) }
    return nil
}
