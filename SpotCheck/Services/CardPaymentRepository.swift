import Foundation
import Supabase

/// What saving and re-trying a card needs from the backend. A protocol so the
/// flow can be tested against a fake (CardPaymentTests).
protocol CardPaymentAPI: Sendable {
    /// Starts (or re-opens) the SetupIntent that saves a card for one request.
    func cardSetupSheet(forRequest requestID: UUID) async throws -> CardSetupSheet
    /// Re-opens a declined session charge so it can be paid with another card.
    func declinedChargeSheet(forPayment paymentID: UUID) async throws -> DeclinedChargeSheet
}

/// Both calls are Edge Functions, which hold the Stripe secret key. Neither
/// records anything the app could fake: a saved card reaches the request, and
/// a payment reaches "held", only through Stripe's webhook.
struct CardPaymentRepository: CardPaymentAPI {
    var client: SupabaseClient = SupabaseClientProvider.shared

    func cardSetupSheet(forRequest requestID: UUID) async throws -> CardSetupSheet {
        try await client.functions.call(
            "setup-intent",
            body: SetupIntentBody(filmingRequestID: requestID),
            decode: CardSetupSheet.decode
        )
    }

    func declinedChargeSheet(forPayment paymentID: UUID) async throws -> DeclinedChargeSheet {
        try await client.functions.call(
            "payment-intent",
            body: PaymentIntentBody(paymentID: paymentID),
            decode: DeclinedChargeSheet.decode
        )
    }
}

private struct SetupIntentBody: Encodable, Sendable {
    let filmingRequestID: UUID

    enum CodingKeys: String, CodingKey {
        case filmingRequestID = "filming_request_id"
    }
}

private struct PaymentIntentBody: Encodable, Sendable {
    let paymentID: UUID

    enum CodingKeys: String, CodingKey {
        case paymentID = "payment_id"
    }
}
