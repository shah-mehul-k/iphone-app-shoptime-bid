import SwiftUI
import SafariServices
import ShopTimeBidKit

/// Product image with a neutral placeholder; images come from the merchant listing.
struct ProductImage: View {
    let url: URL?
    var cornerRadius: CGFloat = 12

    var body: some View {
        ZStack {
            Rectangle().fill(Color(.tertiarySystemFill))
            if let url {
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFit().padding(6)
                    case .failure: placeholder
                    default: ProgressView()
                    }
                }
            } else {
                placeholder
            }
        }
        .background(Color.white.opacity(0.001))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Image(systemName: "tag")
            .font(.title)
            .foregroundStyle(.secondary)
    }
}

struct PriceView: View {
    let product: Product
    var large = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(product.price.isEmpty ? "See price" : product.price)
                .font(large ? .title2.bold() : .headline)
                .foregroundStyle(.primary)
            if !product.originalPrice.isEmpty, product.originalPrice != product.price {
                Text(product.originalPrice)
                    .font(large ? .body : .caption)
                    .strikethrough()
                    .foregroundStyle(.secondary)
            }
            if let pct = product.discountPercent {
                Text("−\(pct)%")
                    .font(.caption.bold())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Theme.accent.opacity(0.15), in: Capsule())
                    .foregroundStyle(Theme.accent)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var s = "Price \(product.price.isEmpty ? "not listed" : product.price)"
        if !product.originalPrice.isEmpty { s += ", was \(product.originalPrice)" }
        if let pct = product.discountPercent { s += ", \(pct) percent off" }
        return s
    }
}

/// Grid card used on Discover and in results.
struct ProductCard: View {
    @Environment(AppModel.self) private var model
    let product: Product

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProductImage(url: product.imageURL)
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .topTrailing) { watchButton }
            Text(product.displayTitle)
                .font(.subheadline.weight(.medium))
                .lineLimit(2, reservesSpace: true)
                .foregroundStyle(.primary)
            PriceView(product: product)
            HStack(spacing: 4) {
                Image(systemName: "storefront").imageScale(.small)
                Text(product.merchant.isEmpty ? "Merchant" : product.merchant).lineLimit(1)
                Spacer(minLength: 0)
                if let r = product.ratingValue {
                    Image(systemName: "star.fill").imageScale(.small).foregroundStyle(.yellow)
                    Text(String(format: "%.1f", r))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("productCard")
        .contextMenu {
            Button(model.isWatched(product.itemId) ? "Remove from Watchlist" : "Add to Watchlist",
                   systemImage: model.isWatched(product.itemId) ? "heart.slash" : "heart") { model.toggleWatch(product) }
            if let url = product.detailsURL() { ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") } }
        }
    }

    private var watchButton: some View {
        let watched = model.isWatched(product.itemId)
        return Button {
            model.toggleWatch(product)
        } label: {
            Image(systemName: watched ? "heart.fill" : "heart")
                .font(.body.weight(.semibold))
                .foregroundStyle(watched ? Theme.accent : .primary)
                .padding(8)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .padding(6)
        .sensoryFeedback(.selection, trigger: watched)
        .accessibilityLabel(watched ? "Remove from Watchlist" : "Add to Watchlist")
    }
}

struct ProductGrid: View {
    let products: [Product]

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(products) { product in
                NavigationLink(value: ItemRoute(itemId: product.itemId, product: product)) {
                    ProductCard(product: product)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Loading / error / empty wrapper for async lists.
enum LoadState<Value> {
    case idle, loading, loaded(Value), failed(String)
}

struct ErrorStateView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Couldn't load", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again", action: retry).buttonStyle(.borderedProminent)
        }
    }
}

/// In-app Safari for merchant checkout and website pages (keeps the user in the app).
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.preferredControlTintColor = UIColor(named: "AccentColor")
        vc.dismissButtonStyle = .close
        return vc
    }

    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}

struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

extension View {
    func safariSheet(_ url: Binding<IdentifiableURL?>) -> some View {
        sheet(item: url) { item in
            SafariView(url: item.url).ignoresSafeArea()
        }
    }
}

func errorMessage(_ error: Error) -> String {
    (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
}
