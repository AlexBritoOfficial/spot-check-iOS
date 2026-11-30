import SwiftUI

/// The canvas's `PaymentStatus` artboard: where a booked session's charge
/// stands, opened from My requests. The artboard's three status variants are
/// the three cases of `status`, and all three are previewed.
///
/// "Held" is the normal outcome, not "paid": Spot Check holds the money
/// between the filmer accepting and delivering the clip. A declined charge
/// doesn't undo the booking; "Update payment method" pays that same charge
/// with another card (`payment-intent`), and until then either side can
/// cancel for free.
struct PaymentStatusScreen: View {
    enum Status: Equatable {
        case processing, held, declined
    }

    /// What the screen says about the charge. Every value comes from the
    /// stored request and payment, never from the canvas's sample copy.
    struct Details {
        let paymentID: UUID
        let totalCents: Int
        /// "Visa •••• 4242", once Stripe has reported the card.
        let paymentMethodLabel: String?
        let sessionText: String
        let filmerName: String
    }

    private enum Route: Hashable {
        case receipt
    }

    let status: Status
    let details: Details
    /// Re-reads My requests once another card has been tried.
    var onPaidAgain: () -> Void = {}
    /// The declined variant's "Cancel request": My requests confirms it.
    var onCancelRequest: () -> Void = {}

    @Environment(\.dismiss) private var dismiss

    @State private var route: Route?
    @State private var retry = CardPaymentFlow()

    /// After paying again the charge is with the bank, so the screen says
    /// "processing" until the webhook moves the stored payment on.
    private var shownStatus: Status { retry.state == .paid ? .processing : status }
    private var total: String { Money.dollars(details.totalCents) }

    var body: some View {
        content
            .toolbar(.hidden)
            .navigationDestination(item: $route) { route in
                switch route {
                case .receipt: TransactionDetailScreen()
                }
            }
            .onChange(of: retry.state) { _, state in
                if state == .paid { onPaidAgain() }
            }
    }

    private var content: some View {
        VStack(spacing: 0) {
            closeRow

            switch shownStatus {
            case .processing:
                processing
            case .held:
                outcome(
                    tint: SCColor.success,
                    systemImage: "checkmark",
                    title: "Payment held",
                    body: "\(details.filmerName) accepted your request. We're holding \(total) and release it when they deliver your clip."
                ) {
                    SCDetailRow(label: "Amount held", value: total, isTotal: true)
                    if let card = details.paymentMethodLabel {
                        SCDetailRow(label: "Paid with", value: card)
                    }
                    SCDetailRow(label: "Session", value: details.sessionText)
                }

                SCFooterBar {
                    Button("View receipt") { route = .receipt }
                        .buttonStyle(.scPrimary(fontSize: 14.5))
                }
            case .declined:
                outcome(
                    tint: SCColor.danger,
                    systemImage: "xmark",
                    title: "Card declined",
                    body: "Your bank declined the \(total) charge, so the booking isn't paid for yet. Use another payment method to keep it."
                ) {
                    if let card = details.paymentMethodLabel {
                        SCDetailRow(label: "Tried", value: card)
                    }
                    SCDetailRow(label: "Session", value: details.sessionText)
                    SCNoteRow(text: "Nothing was charged.", systemImage: "info.circle")
                    if let message = retry.state.checkoutMessage {
                        Text(message)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(SCColor.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                SCFooterBar {
                    VStack(spacing: 10) {
                        Button(retry.state.isBusy ? "Opening…" : "Update payment method") {
                            Task {
                                await retry.payAgain(paymentID: details.paymentID, present: StripePaymentSheets.present)
                            }
                        }
                        .buttonStyle(.scPrimary(fontSize: 14.5))
                        .disabled(retry.state.isBusy)
                        Button("Cancel request") {
                            dismiss()
                            onCancelRequest()
                        }
                        .buttonStyle(.scSecondary(fontSize: 14.5))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SCColor.background)
    }

    private var closeRow: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(SCColor.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, SCMetric.headerTop(52))
    }

    private var processing: some View {
        VStack(spacing: 18) {
            SpinnerRing()
            Text("Processing payment")
                .font(SCFont.heading(24))
                .foregroundStyle(SCColor.textPrimary)
                .multilineTextAlignment(.center)
            Text(processingText)
                .font(.system(size: 15))
                .lineSpacing(4)
                .foregroundStyle(SCColor.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var processingText: String {
        let card = details.paymentMethodLabel ?? "your card"
        return "Charging \(card) for \(total). This usually takes a few seconds."
    }

    private func outcome<Rows: View>(
        tint: Color,
        systemImage: String,
        title: String,
        body: String,
        @ViewBuilder details rows: () -> Rows
    ) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 72, height: 72)
                    .background(tint.opacity(0.15))
                    .clipShape(Circle())

                Text(title)
                    .font(SCFont.heading(24))
                    .foregroundStyle(SCColor.textPrimary)
                    .multilineTextAlignment(.center)

                Text(body)
                    .font(.system(size: 15))
                    .lineSpacing(4)
                    .foregroundStyle(SCColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 24)

            VStack(alignment: .leading, spacing: 10) {
                rows()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .scCard(cornerRadius: SCRadius.cardSmall)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The canvas draws a static three-quarter ring; a live screen spins it.
private struct SpinnerRing: View {
    @State private var isSpinning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.25)
            .stroke(SCColor.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .background {
                Circle().stroke(SCColor.border, lineWidth: 5)
            }
            .frame(width: 72, height: 72)
            .rotationEffect(.degrees(isSpinning ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: isSpinning)
            .onAppear { isSpinning = true }
            .accessibilityLabel("Processing")
    }
}

extension PaymentStatusScreen.Status {
    /// The variant a My requests notice opens. A missing card isn't a charge
    /// at all, so it has none.
    init?(notice: RequestPaymentNotice) {
        switch notice {
        case .charging: self = .processing
        case .held: self = .held
        case .declined: self = .declined
        case .needsCard: return nil
        }
    }
}

private let previewDetails = PaymentStatusScreen.Details(
    paymentID: UUID(), totalCents: 13800, paymentMethodLabel: "Visa •••• 4242",
    sessionText: "Sat, Nov 28 · 5–7 PM", filmerName: "rider_okafor")

#Preview("Processing") {
    NavigationStack {
        PaymentStatusScreen(status: .processing, details: previewDetails)
    }
}

#Preview("Held") {
    NavigationStack {
        PaymentStatusScreen(status: .held, details: previewDetails)
    }
}

#Preview("Declined") {
    NavigationStack {
        PaymentStatusScreen(status: .declined, details: previewDetails)
    }
}
