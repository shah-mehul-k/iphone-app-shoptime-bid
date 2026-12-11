import SwiftUI
import ShopTimeBidKit

struct WatchlistView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.watched.isEmpty {
                ContentUnavailableView {
                    Label("Nothing watched yet", systemImage: "heart")
                } description: {
                    Text("Tap the heart on any listing to follow its offer clock and get a reminder before it ends.")
                } actions: {
                    Button("Find merchandise") { model.selectedTab = .search }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    ForEach(model.watched) { item in
                        NavigationLink(value: ItemRoute(itemId: item.id, product: item.product)) {
                            WatchRow(item: item)
                        }
                    }
                    .onDelete { offsets in
                        offsets.map { model.watched[$0].id }.forEach(model.removeWatched)
                    }
                }
            }
        }
        .navigationTitle("Watchlist")
        .toolbar { if !model.watched.isEmpty { EditButton() } }
    }
}

private struct WatchRow: View {
    let item: WatchedItem

    var body: some View {
        HStack(spacing: 12) {
            ProductImage(url: item.product.imageURL, cornerRadius: 10).frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.product.displayTitle).font(.subheadline.weight(.medium)).lineLimit(2)
                PriceView(product: item.product)
                HStack(spacing: 8) {
                    if let end = item.endsAt {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            let r = max(0, end.timeIntervalSince(ctx.date))
                            Label(r > 0 ? CountdownFormatter.string(for: r) : "Ended", systemImage: "timer")
                                .foregroundStyle(CountdownFormatter.isUrgent(r) ? Theme.urgent : .secondary)
                        }
                    }
                    if let offer = item.lastOffer {
                        Label("You offered \(PriceParser.format(offer))", systemImage: "hand.raised")
                    }
                    if item.reminderScheduled {
                        Image(systemName: "bell.fill").accessibilityLabel("Reminder set")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
