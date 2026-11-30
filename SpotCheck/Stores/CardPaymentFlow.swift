import Foundation
import Observation

/// Checkout's "Confirm request" and My requests' card actions, from the tap
/// through Stripe's PaymentSheet and back. Kept free of the Stripe SDK: the
/// sheet is handed in as a closure, so every outcome is testable without
/// presenting anything (the same shape as IdentityVerificationFlow).
///
/// The sheet finishing is not the end of the story. A saved card reaches the
/// request, and a payment reaches "held", only through Stripe's webhook --
/// so `.cardSaved` and `.paid` mean "Stripe has it", and My requests shows
/// the stored state when it next loads.
@MainActor
@Observable
final class CardPaymentFlow {
    enum State: Equatable {
        case ready
        /// Sending the request, or asking the backend for a sheet.
        case working
        /// Stripe's sheet is on screen.
        case inSheet
        case cardSaved
        /// A declined charge was paid with another card.
        case paid
        /// The request exists but the sheet was closed without saving a
        /// card, so no filmer can see it yet.
        case needsCard
        /// Money can't move until the skater's ID is verified as 18+.
        case needsIDVerification
        case failed(message: String)
    }

    private(set) var state: State = .ready
    /// The request a card is being saved for. Created once by the first
    /// Confirm and reused by every retry, so the skater never sends two.
    private(set) var requestID: UUID?

    private let api: CardPaymentAPI

    /// - Parameter requestID: an existing request, when the flow starts from
    ///   My requests rather than from Checkout.
    init(api: CardPaymentAPI = CardPaymentRepository(), requestID: UUID? = nil) {
        self.api = api
        self.requestID = requestID
    }

    /// Creates the request if it doesn't exist yet, then saves a card for it.
    func saveCard(
        createRequest: () async throws -> UUID,
        present: @MainActor (CardSheet) async -> CardSheetOutcome
    ) async {
        state = .working
        do {
            let requestID = try await existingOrNewRequestID(createRequest)
            let sheet = try await api.cardSetupSheet(forRequest: requestID)
            await show(.saveCard(sheet), present: present, onCompleted: .cardSaved, onCanceled: .needsCard)
        } catch {
            state = Self.state(after: error)
        }
    }

    /// Pays a declined session charge again, with whatever card the skater
    /// picks in the sheet.
    func payAgain(
        paymentID: UUID,
        present: @MainActor (CardSheet) async -> CardSheetOutcome
    ) async {
        state = .working
        do {
            let sheet = try await api.declinedChargeSheet(forPayment: paymentID)
            await show(.payAgain(sheet), present: present, onCompleted: .paid, onCanceled: .ready)
        } catch {
            state = Self.state(after: error)
        }
    }

    private func existingOrNewRequestID(_ createRequest: () async throws -> UUID) async throws -> UUID {
        if let requestID { return requestID }
        let created = try await createRequest()
        requestID = created
        return created
    }

    private func show(
        _ sheet: CardSheet,
        present: @MainActor (CardSheet) async -> CardSheetOutcome,
        onCompleted: State,
        onCanceled: State
    ) async {
        state = .inSheet
        switch await present(sheet) {
        case .completed: state = onCompleted
        case .canceled: state = onCanceled
        case .failed(let message): state = .failed(message: message)
        }
    }

    /// The backend's money-movement gate answers 403 with a machine code
    /// (`_shared/charging.ts`). Both codes go to IDVerifyScreen, which says
    /// whether the ID is missing, under 18, or had no readable birth date.
    private static func state(after error: Error) -> State {
        if let error = error as? EdgeFunctionError,
           error.statusCode == 403,
           ["identity_verification_required", "adult_verification_required"].contains(error.code) {
            return .needsIDVerification
        }
        return .failed(message: error.edgeFunctionUserMessage)
    }
}

extension CardPaymentFlow.State {
    /// Checkout's footer button.
    var checkoutButtonTitle: String {
        switch self {
        case .ready, .cardSaved, .paid: "Confirm request"
        case .working: "Sending…"
        case .inSheet: "Saving your card…"
        case .needsCard: "Add a card"
        case .needsIDVerification: "Verify your ID"
        case .failed: "Try again"
        }
    }

    var isBusy: Bool { self == .working || self == .inSheet }

    /// A line above the button, when there is something to explain.
    var checkoutMessage: String? {
        switch self {
        case .needsCard:
            "Your request is saved, but filmers can't see it until you add a card. Nothing is charged until one accepts."
        case .needsIDVerification:
            "Verify your ID before booking. Spot Check is 18+, and money only moves between verified members."
        case .failed(let message):
            message
        case .ready, .working, .inSheet, .cardSaved, .paid:
            nil
        }
    }
}
