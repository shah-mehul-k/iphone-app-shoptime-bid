import SwiftUI
import ShopTimeBidKit

struct HomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero
                quickSearches
                ForEach(Catalog.shelves) { shelf in
                    ShelfSection(shelf: shelf)
                }
                howItWorks
            }
            .padding(.vertical)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("ShopTimeBid")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.selectedTab = .search
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel("Search")
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Spot the item. Start the clock. Make an offer.")
                .font(.title2.bold())
                .foregroundStyle(.white)
            Text("Free timed offers on live listings. Win, then buy on the merchant's site with no service charge.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))
            Button {
                model.selectedTab = .search
            } label: {
                Label("Find merchandise", systemImage: "magnifyingglass")
                    .font(.headline)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.white, in: Capsule())
                    .foregroundStyle(Theme.ink)
            }
            .padding(.top, 4)
            .accessibilityIdentifier("heroSearchButton")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Theme.ink, Theme.accent], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .padding(.horizontal)
    }

    private var quickSearches: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(Catalog.quickSearches, id: \.self) { term in
                    Button(term) {
                        model.pendingSearch = term
                        model.selectedTab = .search
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                }
            }
            .padding(.horizontal)
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How it works").font(.title3.bold())
            step("magnifyingglass", "Spot the item", "Browse live listings from merchants you know.")
            step("timer", "Start the clock", "Each listing runs a timed offer. Watch it and get a reminder before it ends.")
            step("hand.raised", "Make an offer", "Bidding is free. If you win, complete the purchase on the merchant's site.")
        }
        .padding()
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .padding(.horizontal)
    }

    private func step(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Theme.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A horizontally scrolling shelf that loads its own listings.
struct ShelfSection: View {
    @Environment(AppModel.self) private var model
    let shelf: Shelf
    @State private var state: LoadState<[Product]> = .idle

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: shelf) {
                HStack {
                    Image(systemName: shelf.symbol).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading) {
                        Text(shelf.title).font(.title3.bold())
                        Text(shelf.subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("See all").font(.subheadline)
                    Image(systemName: "chevron.right").font(.caption)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    switch state {
                    case .loaded(let products) where !products.isEmpty:
                        ForEach(products.prefix(10)) { p in
                            NavigationLink(value: ItemRoute(itemId: p.itemId, product: p)) {
                                ProductCard(product: p).frame(width: 170)
                            }
                            .buttonStyle(.plain)
                        }
                    case .failed:
                        Button("Couldn't load. Tap to retry.") { Task { await load() } }
                            .font(.subheadline)
                            .frame(height: 120)
                    case .loaded:
                        Text("Nothing live right now.").foregroundStyle(.secondary).frame(height: 120)
                    default:
                        ForEach(0..<3, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: Theme.corner).fill(Color(.tertiarySystemFill))
                                .frame(width: 170, height: 250)
                        }
                        .redacted(reason: .placeholder)
                    }
                }
                .padding(.horizontal)
            }
        }
        .task { if case .idle = state { await load() } }
    }

    private func load() async {
        state = .loading
        do { state = .loaded(try await model.search(shelf.query)) }
        catch is CancellationError { state = .idle }
        catch { state = .failed(errorMessage(error)) }
    }
}

/// Full results for a shelf.
struct ResultsView: View {
    @Environment(AppModel.self) private var model
    let query: String
    let title: String
    @State private var state: LoadState<[Product]> = .idle

    var body: some View {
        Group {
            switch state {
            case .loaded(let products) where products.isEmpty:
                ContentUnavailableView.search(text: query)
            case .loaded(let products):
                ScrollView { ProductGrid(products: products).padding() }
                    .refreshable { await load(force: true) }
            case .failed(let message):
                ErrorStateView(message: message) { Task { await load(force: true) } }
            default:
                ProgressView("Loading live listings…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(title)
        .task { if case .idle = state { await load(force: false) } }
    }

    private func load(force: Bool) async {
        if case .loaded = state {} else { state = .loading }
        do { state = .loaded(try await model.search(query, useCache: !force)) }
        catch is CancellationError {}
        catch { state = .failed(errorMessage(error)) }
    }
}
