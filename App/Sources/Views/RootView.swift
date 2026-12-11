import SwiftUI
import ShopTimeBidKit

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            NavigationStack(path: $model.homePath) {
                HomeView()
                    .navigationDestination(for: ItemRoute.self) { ProductDetailView(route: $0) }
                    .navigationDestination(for: Shelf.self) { ResultsView(query: $0.query, title: $0.title) }
            }
            .tabItem { Label("Discover", systemImage: "sparkles") }
            .tag(AppTab.home)

            NavigationStack(path: $model.searchPath) {
                SearchView()
                    .navigationDestination(for: ItemRoute.self) { ProductDetailView(route: $0) }
            }
            .tabItem { Label("Search", systemImage: "magnifyingglass") }
            .tag(AppTab.search)

            NavigationStack(path: $model.watchlistPath) {
                WatchlistView()
                    .navigationDestination(for: ItemRoute.self) { ProductDetailView(route: $0) }
            }
            .tabItem { Label("Watchlist", systemImage: "heart") }
            .badge(model.watched.count)
            .tag(AppTab.watchlist)

            NavigationStack {
                AccountView()
            }
            .tabItem { Label("Account", systemImage: "person.crop.circle") }
            .tag(AppTab.account)
        }
    }
}
