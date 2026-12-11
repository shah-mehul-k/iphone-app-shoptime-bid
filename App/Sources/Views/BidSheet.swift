import SwiftUI
import ShopTimeBidKit

struct BidSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let product: Product
    let auction: AuctionState?
    let onComplete: (AuctionState?) -> Void

    @State private var amountText = ""
    @State private var confirming = false
    @State private var submitting = false
    @State private var errorText: String?
    @State private var successAmount: Decimal?
    @FocusState private var focused: Bool

    private var validation: BidValidation {
        BidValidator.validate(amountText, leading: auction?.leadingAmount)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        ProductImage(url: product.imageURL).frame(width: 56, height: 56)
                        VStack(alignment: .leading) {
                            Text(product.displayTitle).font(.subheadline.weight(.medium)).lineLimit(2)
                            Text("List price \(product.price.isEmpty ? "n/a" : product.price)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    HStack {
                        Text("$").font(.title2.bold()).foregroundStyle(.secondary)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.title2.bold())
                            .focused($focused)
                            .accessibilityIdentifier("bidAmountField")
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(BidValidator.suggestions(leading: auction?.leadingAmount, listPrice: product.priceValue), id: \.self) { s in
                                Button(PriceParser.format(s)) { amountText = NSDecimalNumber(decimal: s).stringValue }
                                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                            }
                        }
                    }
                } header: {
                    Text("Your offer")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let leading = auction?.leadingAmount {
                            Text("Leading offer is \(PriceParser.format(leading)). Offer at least \(PriceParser.format(BidValidator.minimumNextBid(leading: leading))).")
                        }
                        if !amountText.isEmpty, let msg = validation.message { Text(msg).foregroundStyle(Theme.urgent) }
                        if let errorText { Text(errorText).foregroundStyle(Theme.urgent).accessibilityIdentifier("bidError") }
                    }
                }
                Section {
                    Button {
                        focused = false
                        confirming = true
                    } label: {
                        HStack {
                            Spacer()
                            if submitting { ProgressView() } else { Text("Review offer").font(.headline) }
                            Spacer()
                        }
                    }
                    .disabled(submitting || !isValid)
                    .accessibilityIdentifier("reviewOfferButton")
                }
            }
            .navigationTitle("Make an offer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .confirmationDialog("Confirm your offer", isPresented: $confirming, titleVisibility: .visible) {
                if case .valid(let amount) = validation {
                    Button("Offer \(PriceParser.format(amount))") { Task { await submit(amount) } }
                        .accessibilityIdentifier("confirmOfferButton")
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("If your offer wins when the clock ends, you'll complete the purchase on \(product.merchant.isEmpty ? "the merchant's" : product.merchant + "'s") site.")
            }
            .overlay {
                if let successAmount { successOverlay(successAmount) }
            }
            .sensoryFeedback(.success, trigger: successAmount)
            .sensoryFeedback(.error, trigger: errorText)
            .onAppear { focused = true }
        }
    }

    private var isValid: Bool {
        if case .valid = validation { return true }
        return false
    }

    private func submit(_ amount: Decimal) async {
        submitting = true
        errorText = nil
        defer { submitting = false }
        do {
            let result = try await model.api.placeBid(itemId: product.itemId, amount: amount)
            guard result.accepted else {
                errorText = result.message ?? "Your offer wasn't accepted."
                return
            }
            if !model.isWatched(product.itemId) { model.watch(product, endsAt: result.state?.effectiveEndDate ?? auction?.effectiveEndDate) }
            model.updateWatched(product.itemId) { $0.lastOffer = amount }
            withAnimation(.spring) { successAmount = amount }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            onComplete(result.state)
            dismiss()
        } catch APIError.unauthorized(let message) {
            errorText = message ?? "Your session expired. Please sign in again."
            await model.signOut()
        } catch {
            errorText = errorMessage(error)
        }
    }

    private func successOverlay(_ amount: Decimal) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 56)).foregroundStyle(Theme.success)
            Text("Offer placed").font(.title2.bold())
            Text(PriceParser.format(amount)).font(.headline)
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("offerPlaced")
    }
}
