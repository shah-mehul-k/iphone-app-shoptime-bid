import Foundation
import Observation
import SwiftUI
import WebKit
import ShopTimeBidKit

enum AppTab: Hashable { case home, search, watchlist, account }

/// App-wide state: API client, sign-in, watchlist, recent searches and navigation.
@MainActor
@Observable
final class AppModel {
    let api: APIClient
    let reminders: ReminderScheduler
    private let watchlistStore: Watchlist
    private let recentStore: RecentSearches

    // Navigation
    var selectedTab: AppTab = .home
    var homePath = NavigationPath()
    var searchPath = NavigationPath()
    var watchlistPath = NavigationPath()
    var pendingSearch: String?

    // Session
    var user: User?
    /// Observed mirror of `api.credential != nil` so views refresh on sign-in/out.
    private(set) var isSignedIn = false

    private func setCredential(_ credential: Credential?, persist: Bool = true) {
        api.credential = credential
        isSignedIn = credential != nil
        if persist { KeychainStore.save(credential) }
    }

    // Mirrors of the stores so SwiftUI observes changes.
    private(set) var watched: [WatchedItem] = []
    private(set) var recentSearches: [String] = []

    /// Short-lived cache so returning to a screen doesn't refetch immediately.
    private var searchCache: [String: (date: Date, products: [Product])] = [:]

    init(api: APIClient, keyValueStore: KeyValueStore, reminders: ReminderScheduler) {
        self.api = api
        self.reminders = reminders
        self.watchlistStore = Watchlist(store: keyValueStore)
        self.recentStore = RecentSearches(store: keyValueStore)
        self.watched = watchlistStore.items
        self.recentSearches = recentStore.terms
        self.isSignedIn = api.credential != nil
    }

    static func makeDefault() -> AppModel {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        if AppConfig.isUITesting {
            let defaults = UserDefaults(suiteName: "uitest")!
            defaults.removePersistentDomain(forName: "uitest")
            return AppModel(api: APIClient(transport: MockAPITransport(), userAgent: "ShopTimeBid-iOS/\(version) (UITest)"),
                            keyValueStore: UserDefaultsKeyValueStore(defaults),
                            reminders: ReminderScheduler(enabled: false))
        }
        let api = APIClient(transport: URLSessionTransport(session: .shared), credential: KeychainStore.load(), userAgent: "ShopTimeBid-iOS/\(version)")
        return AppModel(api: api, keyValueStore: UserDefaultsKeyValueStore(), reminders: ReminderScheduler(enabled: true))
    }

    // MARK: Search

    func search(_ term: String, useCache: Bool = true) async throws -> [Product] {
        let key = term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if useCache, let hit = searchCache[key], Date().timeIntervalSince(hit.date) < 120 { return hit.products }
        let result = try await api.search(term)
        searchCache[key] = (Date(), result.products)
        return result.products
    }

    func recordSearch(_ term: String) {
        recentStore.record(term)
        recentSearches = recentStore.terms
    }

    func removeRecent(_ term: String) {
        recentStore.remove(term)
        recentSearches = recentStore.terms
    }

    func clearRecents() {
        recentStore.clear()
        recentSearches = []
    }

    // MARK: Watchlist

    func isWatched(_ id: String) -> Bool { watchlistStore.contains(id) }

    func toggleWatch(_ product: Product) {
        let added = watchlistStore.toggle(product)
        if !added { reminders.cancel(itemId: product.itemId) }
        watched = watchlistStore.items
    }

    func watch(_ product: Product, endsAt: Date?) {
        watchlistStore.add(product, endsAt: endsAt)
        watched = watchlistStore.items
    }

    func removeWatched(_ id: String) {
        watchlistStore.remove(id)
        reminders.cancel(itemId: id)
        watched = watchlistStore.items
    }

    func updateWatched(_ id: String, _ change: (inout WatchedItem) -> Void) {
        watchlistStore.update(id, change)
        watched = watchlistStore.items
    }

    // MARK: Session

    func restoreSession() async {
        guard api.credential != nil else { return }
        do {
            user = try await api.me()
        } catch APIError.unauthorized {
            await signOut()
        } catch {
            // Offline: keep the stored credential and try again later.
        }
    }

    func signIn(email: String, password: String) async throws {
        let result = try await api.login(email: email, password: password)
        try await completeSignIn(result)
    }

    func completeSignIn(_ result: AuthResult) async throws {
        if let key = result.apiKey, !key.isEmpty {
            setCredential(.apiKey(key))
        } else {
            // The server set a session cookie on URLSession.shared.
            setCredential(.session)
        }
        do {
            user = try await api.me()
        } catch {
            user = result.user
            if user == nil {
                setCredential(nil)
                throw error
            }
        }
    }

    /// Called after the user signs in or registers on the website inside the app.
    func adoptWebSession() async -> Bool {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        for cookie in cookies where cookie.domain.contains("shoptimebid.com") {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
        setCredential(.session, persist: false)
        do {
            user = try await api.me()
            KeychainStore.save(.session)
            return true
        } catch {
            setCredential(nil, persist: false)
            return false
        }
    }

    func signOut() async {
        setCredential(nil)
        user = nil
        for cookie in HTTPCookieStorage.shared.cookies ?? [] where cookie.domain.contains("shoptimebid.com") {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
        let store = WKWebsiteDataStore.default()
        let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                               for: records.filter { $0.displayName.contains("shoptimebid") })
    }

    // MARK: Deep links

    func handle(url: URL) {
        guard let link = DeepLink.parse(url) else { return }
        switch link {
        case .home:
            selectedTab = .home
        case .search(let term):
            selectedTab = .search
            pendingSearch = term
        case .item(let id):
            selectedTab = .home
            homePath.append(ItemRoute(itemId: id, product: watchlistStore.item(id)?.product))
        case .watchlist:
            selectedTab = .watchlist
        case .account:
            selectedTab = .account
        }
    }
}

/// Navigation value for the item screen. `product` is nil when opened from a link.
struct ItemRoute: Hashable {
    let itemId: String
    let product: Product?
}
