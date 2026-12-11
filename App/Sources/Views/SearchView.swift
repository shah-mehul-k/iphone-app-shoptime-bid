import SwiftUI
import ShopTimeBidKit

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var submitted = ""
    @State private var state: LoadState<[Product]> = .idle
    @State private var sort: SortOrder = .relevance
    @State private var onSaleOnly = false

    enum SortOrder: String, CaseIterable, Identifiable {
        case relevance = "Relevance", priceLow = "Price: low to high", priceHigh = "Price: high to low", discount = "Biggest markdown"
        var id: String { rawValue }
    }

    var body: some View {
        content
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Search")
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Sweaters, headphones, skillets…")
            .searchSuggestions { suggestions }
            .onSubmit(of: .search) { run(text) }
            .toolbar { if case .loaded = state { filterMenu } }
            .onAppear(perform: consumePendingSearch)
            .onChange(of: model.pendingSearch) { consumePendingSearch() }
            .onChange(of: text) {
                // Clearing the search field goes back to recent and popular searches.
                if text.isEmpty { state = .idle }
            }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .idle:
            idleView
        case .loading:
            ProgressView("Searching live listings…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ErrorStateView(message: message) { run(submitted) }
        case .loaded(let products):
            let shown = arrange(products)
            if shown.isEmpty {
                ContentUnavailableView.search(text: submitted)
            } else {
                ScrollView {
                    Text("\(shown.count) live listing\(shown.count == 1 ? "" : "s") for “\(submitted)”")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                    ProductGrid(products: shown).padding(.horizontal)
                }
                .refreshable { await load(submitted, force: true) }
            }
        }
    }

    private var idleView: some View {
        List {
            if !model.recentSearches.isEmpty {
                Section {
                    ForEach(model.recentSearches, id: \.self) { term in
                        Button { run(term) } label: { Label(term, systemImage: "clock.arrow.circlepath") }
                    }
                    .onDelete { idx in idx.map { model.recentSearches[$0] }.forEach(model.removeRecent) }
                } header: {
                    HStack { Text("Recent"); Spacer(); Button("Clear") { model.clearRecents() }.font(.caption) }
                }
            }
            Section("Popular") {
                ForEach(Catalog.quickSearches, id: \.self) { term in
                    Button { run(term) } label: { Label(term, systemImage: "flame") }
                }
            }
        }
    }

    @ViewBuilder private var suggestions: some View {
        ForEach(suggestionTerms(), id: \.self) { s in
            Label(s.capitalized, systemImage: "magnifyingglass").searchCompletion(s)
        }
    }

    private func suggestionTerms() -> [String] {
        let typed = text.trimmingCharacters(in: .whitespaces).lowercased()
        let pool = model.recentSearches + Catalog.quickSearches + Catalog.shelves.map(\.query)
        var seen = Set<String>()
        return pool.map { $0.lowercased() }
            .filter { typed.isEmpty || $0.contains(typed) }
            .filter { seen.insert($0).inserted }
            .prefix(6)
            .map { $0 }
    }

    private var filterMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Sort", selection: $sort) {
                    ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Markdowns only", isOn: $onSaleOnly)
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle")
            }
            .accessibilityLabel("Sort and filter")
        }
    }

    private func arrange(_ products: [Product]) -> [Product] {
        var list = onSaleOnly ? products.filter { $0.onSale || $0.discountPercent != nil } : products
        switch sort {
        case .relevance: break
        case .priceLow: list.sort { ($0.priceValue ?? .greatestFiniteMagnitude) < ($1.priceValue ?? .greatestFiniteMagnitude) }
        case .priceHigh: list.sort { ($0.priceValue ?? -1) > ($1.priceValue ?? -1) }
        case .discount: list.sort { ($0.discountPercent ?? 0) > ($1.discountPercent ?? 0) }
        }
        return list
    }

    private func consumePendingSearch() {
        guard let term = model.pendingSearch else { return }
        model.pendingSearch = nil
        if term.isEmpty { return }
        text = term
        run(term)
    }

    private func run(_ term: String) {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        Task { await load(t, force: false) }
    }

    private func load(_ term: String, force: Bool) async {
        submitted = term
        if !force { state = .loading }
        model.recordSearch(term)
        do { state = .loaded(try await model.search(term, useCache: !force)) }
        catch is CancellationError {}
        catch { state = .failed(errorMessage(error)) }
    }
}
