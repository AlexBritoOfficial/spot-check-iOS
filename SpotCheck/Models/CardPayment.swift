import Foundation

// What spot-check-backend's card functions answer, and the payment rows My
// requests reads. Nothing here touches Stripe: the sheets are presented by
// StripePaymentSheets, which is the only file that imports the SDK.

/// `setup-intent`'s answer: what PaymentSheet needs, in setup mode, to save
/// the skater's card for one request. Nothing is charged until a filmer accepts.
struct CardSetupSheet: Equatable, Sendable {
    let setupIntentClientSecret: String
    let ephemeralKeySecret: String
    let customerID: String

    static func decode(_ data: Data) throws -> CardSetupSheet {
        let body = try JSONDecoder().decode(Body.self, from: data)
        return CardSetupSheet(
            setupIntentClientSecret: body.setupIntentClientSecret,
            ephemeralKeySecret: body.ephemeralKeySecret,
            customerID: body.customerID)
    }

    private struct Body: Decodable {
        let setupIntentClientSecret: String
        let ephemeralKeySecret: String
        let customerID: String

        enum CodingKeys: String, CodingKey {
            case setupIntentClientSecret = "setup_intent_client_secret"
            case ephemeralKeySecret = "ephemeral_key_secret"
            case customerID = "customer_id"
        }
    }
}

/// `payment-intent`'s answer for a declined session charge: the same intent
/// the off-session charge left behind, to be paid on-session with another
/// card. The amount comes from the payments row, never from the app.
struct DeclinedChargeSheet: Equatable, Sendable {
    let paymentIntentClientSecret: String
    let ephemeralKeySecret: String
    let customerID: String
    let amountCents: Int
    let currency: String

    static func decode(_ data: Data) throws -> DeclinedChargeSheet {
        let body = try JSONDecoder().decode(Body.self, from: data)
        return DeclinedChargeSheet(
            paymentIntentClientSecret: body.paymentIntentClientSecret,
            ephemeralKeySecret: body.ephemeralKeySecret,
            customerID: body.customerID,
            amountCents: body.amountCents,
            currency: body.currency)
    }

    private struct Body: Decodable {
        let paymentIntentClientSecret: String
        let ephemeralKeySecret: String
        let customerID: String
        let amountCents: Int
        let currency: String

        enum CodingKeys: String, CodingKey {
            case paymentIntentClientSecret = "payment_intent_client_secret"
            case ephemeralKeySecret = "ephemeral_key_secret"
            case customerID = "customer_id"
            case amountCents = "amount_cents"
            case currency
        }
    }
}

/// The two jobs Stripe's PaymentSheet does in the app.
enum CardSheet: Equatable, Sendable {
    /// Checkout's "Confirm request", or My requests' "Add a card".
    case saveCard(CardSetupSheet)
    /// "Update payment method" after the bank declined the session charge.
    case payAgain(DeclinedChargeSheet)
}

/// How Stripe's PaymentSheet closed, in the app's own terms.
enum CardSheetOutcome: Equatable, Sendable {
    case completed
    case canceled
    case failed(message: String)
}

/// `accept-filming-request`'s answer: the filmer is booked either way, and
/// this says what happened to the skater's card.
struct AcceptOutcome: Equatable, Sendable {
    enum Charge: Equatable, Sendable {
        /// Sent to the bank; the webhook moves the payment to held.
        case charging
        /// The bank said no. The booking stands; the skater retries.
        case declined
        /// A repeated accept, after the charge already went through.
        case charged
    }

    let paymentID: UUID
    let charge: Charge

    static func decode(_ data: Data) throws -> AcceptOutcome {
        let body = try JSONDecoder().decode(Body.self, from: data)
        return AcceptOutcome(paymentID: body.paymentID, charge: Charge(reported: body.paymentState))
    }

    /// Discover's line after accepting. A charge that went through needs no
    /// comment; a decline does, because the session isn't paid for yet.
    func filmerNotice(skaterName: String) -> String? {
        guard charge == .declined else { return nil }
        return "You're booked, but \(skaterName)'s card was declined. They've been asked to pay with another card. Until they do, either of you can cancel for free."
    }

    private struct Body: Decodable {
        let paymentID: UUID
        let paymentState: String

        enum CodingKeys: String, CodingKey {
            case paymentID = "payment_id"
            case paymentState = "payment_state"
        }
    }
}

private extension AcceptOutcome.Charge {
    /// The function answers "charging" or "declined" on a first accept, and
    /// the payment's stored state (a Postgres label) on a repeated one. An
    /// unknown word is read as "charging": the accept itself succeeded, and
    /// failing it here would tell the filmer it hadn't.
    init(reported: String) {
        switch reported {
        case PaymentState.declined.rawValue: self = .declined
        case PaymentState.held.rawValue, PaymentState.released.rawValue: self = .charged
        default: self = .charging
        }
    }
}

/// Mirrors public.payment_state. Raw values match the Postgres labels exactly.
enum PaymentState: String, Codable, Sendable {
    case pending
    case processing
    case held
    case released
    case refunded
    case credited
    case declined
    case cancelled
}

/// A request's `filming_session` payment, written by the database when a
/// filmer accepts. Read through RLS ("parties read their payments").
struct SessionPayment: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let filmingRequestID: UUID
    let state: PaymentState
    /// What the skater is charged: the rate plus Spot Check's 15%.
    let totalCents: Int
    /// "Visa •••• 4242" once Stripe has reported the card. Display only.
    let paymentMethodLabel: String?

    enum CodingKeys: String, CodingKey {
        case id
        case filmingRequestID = "filming_request_id"
        case state
        case totalCents = "total_cents"
        case paymentMethodLabel = "payment_method_label"
    }

    static let columns = "id,filming_request_id,state,total_cents,payment_method_label"
}

/// Where a request's money stands, as My requests tells the skater.
enum RequestPaymentNotice: Equatable, Sendable {
    /// No card saved, so no filmer can see the request yet.
    case needsCard
    case charging
    case held
    /// The bank declined the charge; "Update payment method" keeps the booking.
    case declined
}

extension FilmingRequest {
    /// Nil when there is nothing about money worth saying.
    func paymentNotice(payment: SessionPayment?, now: Date) -> RequestPaymentNotice? {
        switch status {
        case .cancelled:
            return nil
        case .requested:
            // Filmers only see requests with a saved card (the backend's
            // "bookable filmers read open requests" policy).
            return cardSavedAt == nil && startsAt > now ? .needsCard : nil
        case .accepted:
            switch payment?.state {
            case .pending?, .processing?: return .charging
            case .held?: return .held
            case .declined?: return .declined
            default: return nil
            }
        }
    }
}
