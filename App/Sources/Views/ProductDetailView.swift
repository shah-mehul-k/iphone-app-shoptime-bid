import SwiftUI
import ShopTimeBidKit

struct ProductDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let route: ItemRoute

    @State private var auction: LoadState<AuctionState> = .idle
    @State private var showBidSheet = false
    @State private var safariURL: IdentifiableURL?
    @State private var reminderMessage: String?
    @State private var showSignIn = false

    private var product: Product {
        route.product ?? model.watched.first(where: { $0.id == route.itemId })?.product ?? Product(itemId: route.itemId, title: "Live listing")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ProductImage(url: product.imageURL, cornerRadius: 20)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxHeight: 360)

                VStack(alignment: .leading, spacing: 8) {
                    Text(product.displayTitle)
                        .font(.title3.bold())
                        .accessibilityAddTraits(.isHeader)
                    PriceView(product: product, large: true)
                    HStack(spacing: 12) {
                        if !product.merchant.isEmpty {
                            Label(product.merchant, systemImage: "storefront")
                        }
                        if let r = product.ratingValue {
                            Label(String(format: "%.1f", r), systemImage: "star.fill")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }

                AuctionCard(state: auction, product: product, onBid: startBid, onRetry: { Task { await refresh() } })

                actions

                Text("Bidding on ShopTimeBid is free. If your offer wins, you complete the purchase on \(product.merchant.isEmpty ? "the merchant's" : product.merchant + "'s") site; ShopTimeBid adds no service charge.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Item")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let url = product.detailsURL() {
                    ShareLink(item: url, subject: Text(product.displayTitle), message: Text("Make an offer on ShopTimeBid")) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share")
                }
                Button {
                    model.toggleWatch(product)
                } label: {
                    Image(systemName: model.isWatched(product.itemId) ? "heart.fill" : "heart")
                }
                .accessibilityLabel(model.isWatched(product.itemId) ? "Remove from Watchlist" : "Add to Watchlist")
                .accessibilityIdentifier("detailWatchButton")
                .sensoryFeedback(.selection, trigger: model.isWatched(product.itemId))
            }
        }
        .sheet(isPresented: $showBidSheet) {
            BidSheet(product: product, auction: currentAuction) { newState in
                if let newState { auction = .loaded(newState) }
                Task { await refresh() }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showSignIn, onDismiss: {
            // Continue straight to the offer once signed in.
            if model.isSignedIn { showBidSheet = true }
        }) {
            NavigationStack { SignInView(onDone: { showSignIn = false }) }
        }
        .safariSheet($safariURL)
        .alert("Reminder", isPresented: Binding(get: { reminderMessage != nil }, set: { if !$0 { reminderMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(reminderMessage ?? "")
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await pollAuction()
        }
    }

    private var currentAuction: AuctionState? {
        if case .loaded(let s) = auction { return s }
        return nil
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if let url = product.merchantURL {
                Button {
                    safariURL = IdentifiableURL(url: url)
                } label: {
                    Label("Purchase from \(product.merchant.isEmpty ? "merchant" : product.merchant)", systemImage: "cart")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            Button {
                Task { await scheduleReminder() }
            } label: {
                Label("Remind me before it ends", systemImage: "bell.badge")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("remindButton")
            if let url = product.detailsURL() {
                Button {
                    safariURL = IdentifiableURL(url: url)
                } label: {
                    Label("View on shoptimebid.com", systemImage: "safari")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func startBid() {
        if model.isSignedIn { showBidSheet = true } else { showSignIn = true }
    }

    /// Refreshes the auction every 10 seconds while visible (5 in the final minute).
    private func pollAuction() async {
        while !Task.isCancelled {
            await refresh()
            let remaining = currentAuction?.remaining() ?? 999
            let interval: UInt64 = remaining <= 60 ? 5 : 10
            try? await Task.sleep(nanoseconds: interval * 1_000_000_000)
        }
    }

    private func refresh() async {
        if case .loaded = auction {} else { auction = .loading }
        do {
            let state = try await model.api.auction(itemId: route.itemId)
            auction = .loaded(state)
            if model.isWatched(product.itemId), let end = state.effectiveEndDate {
                model.updateWatched(product.itemId) { $0.endsAt = end }
            }
        } catch is CancellationError {
        } catch {
            if case .loaded = auction { return } // keep last good state on transient errors
            auction = .failed(errorMessage(error))
        }
    }

    private func scheduleReminder() async {
        let end = currentAuction?.effectiveEndDate
        if !model.isWatched(product.itemId) { model.watch(product, endsAt: end) }
        switch await model.reminders.schedule(product: product, endsAt: end) {
        case .scheduled(let date):
            model.updateWatched(product.itemId) { $0.reminderScheduled = true }
            reminderMessage = "We'll remind you \(date.formatted(.relative(presentation: .named))). It's also on your Watchlist."
        case .denied:
            reminderMessage = "Notifications are off for ShopTimeBid. Turn them on in Settings to get reminders."
        case .tooLate:
            reminderMessage = "This clock ends in under 5 minutes. Make your offer now."
        }
    }
}

/// Shows the live offer clock and leading amount.
struct AuctionCard: View {
    let state: LoadState<AuctionState>
    let product: Product
    let onBid: () -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Timed offer", systemImage: "timer")
                    .font(.headline)
                Spacer()
                statusBadge
            }
            switch state {
            case .idle, .loading:
                HStack { ProgressView(); Text("Checking the clock…").foregroundStyle(.secondary) }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 8) {
                    Text(message).font(.subheadline).foregroundStyle(.secondary)
                    Button("Retry", action: onRetry)
                }
            case .loaded(let s):
                loaded(s)
            }
            Button(action: onBid) {
                Text(bidTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isEnded)
            .accessibilityIdentifier("makeOfferButton")
        }
        .padding()
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }

    private var isEnded: Bool {
        if case .loaded(let s) = state { return s.status() == .ended }
        return false
    }

    private var bidTitle: String {
        if isEnded { return "Offer closed" }
        if case .loaded(let s) = state, s.isLeaderCurrentUser == true { return "You're leading · Raise offer" }
        return "Make an offer"
    }

    @ViewBuilder private func loaded(_ s: AuctionState) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = s.remaining(at: context.date)
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Time left").font(.caption).foregroundStyle(.secondary)
                    if let remaining {
                        Text(CountdownFormatter.string(for: remaining))
                            .font(.system(.title, design: .rounded).monospacedDigit().bold())
                            .foregroundStyle(CountdownFormatter.isUrgent(remaining) ? Theme.urgent : .primary)
                            .contentTransition(.numericText())
                            .accessibilityLabel(CountdownFormatter.spoken(for: remaining))
                    } else {
                        Text(s.status(at: context.date) == .notStarted ? "Starts with first offer" : "—")
                            .font(.headline)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Leading offer").font(.caption).foregroundStyle(.secondary)
                    Text(s.leadingAmount.map { PriceParser.format($0) } ?? "No offers yet")
                        .font(.title3.bold())
                        .accessibilityIdentifier("leadingAmount")
                }
            }
        }
        HStack(spacing: 12) {
            if let n = s.bidCount { Label("\(n) offer\(n == 1 ? "" : "s")", systemImage: "person.2") }
            if let w = s.winnerName, s.status() == .ended { Label("Won by \(w)", systemImage: "trophy") }
            else if let l = s.leaderName { Label("Leader: \(l)", systemImage: "crown") }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder private var statusBadge: some View {
        if case .loaded(let s) = state {
            let status = s.status()
            let (text, color): (String, Color) = switch status {
            case .live: ("LIVE", Theme.success)
            case .ended: ("ENDED", .secondary)
            case .notStarted: ("OPEN", Theme.accent)
            case .unknown: ("LIVE LISTING", Theme.accent)
            }
            Text(text)
                .font(.caption2.bold())
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(color.opacity(0.15), in: Capsule())
                .foregroundStyle(color)
        }
    }
}
