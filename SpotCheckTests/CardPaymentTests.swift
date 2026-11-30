import XCTest
@testable import SpotCheck

/// Saving a card at Checkout and paying a declined charge again, without
/// Stripe: what `setup-intent`, `payment-intent` and `accept-filming-request`
/// answer, what each request's payment means in My requests, and how the flow
/// moves when Stripe's sheet closes. The sheet is a closure here, so each
/// outcome can be driven directly (the same approach as IdentityVerificationTests).
@MainActor
final class CardPaymentTests: XCTestCase {

    private let requestID = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
    private let paymentID = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!
    private let skaterID = UUID(uuidString: "66666666-6666-4666-8666-666666666666")!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - The functions' responses

    func testSetupIntentGivesThePaymentSheetEverythingItNeeds() throws {
        let sheet = try CardSetupSheet.decode(json(
            #"{"setup_intent_client_secret":"seti_1_secret_a","ephemeral_key_secret":"ek_test_1","customer_id":"cus_1"}"#
        ))
        XCTAssertEqual(sheet, CardSetupSheet(
            setupIntentClientSecret: "seti_1_secret_a", ephemeralKeySecret: "ek_test_1", customerID: "cus_1"))
    }

    func testPaymentIntentGivesTheRetrySheetTheAmountFromTheServer() throws {
        let sheet = try DeclinedChargeSheet.decode(json(
            #"{"payment_intent_client_secret":"pi_1_secret_b","ephemeral_key_secret":"ek_test_2","customer_id":"cus_1","amount_cents":13800,"currency":"usd"}"#
        ))
        XCTAssertEqual(sheet, DeclinedChargeSheet(
            paymentIntentClientSecret: "pi_1_secret_b", ephemeralKeySecret: "ek_test_2",
            customerID: "cus_1", amountCents: 13800, currency: "usd"))
    }

    func testAResponseWithoutAClientSecretIsAnError() {
        XCTAssertThrowsError(try CardSetupSheet.decode(json(#"{"ephemeral_key_secret":"ek","customer_id":"cus_1"}"#)))
        XCTAssertThrowsError(try DeclinedChargeSheet.decode(json(#"{"customer_id":"cus_1"}"#)))
    }

    func testAcceptReportsWhetherTheCardIsBeingChargedOrWasDeclined() throws {
        let charging = try AcceptOutcome.decode(json(#"{"payment_id":"\#(paymentID)","payment_state":"charging"}"#))
        XCTAssertEqual(charging, AcceptOutcome(paymentID: paymentID, charge: .charging))

        let declined = try AcceptOutcome.decode(json(#"{"payment_id":"\#(paymentID)","payment_state":"declined"}"#))
        XCTAssertEqual(declined.charge, .declined)
    }

    func testARetriedAcceptReportsThePaymentsStoredState() throws {
        // A second accept returns the payment's state instead of charging again.
        let held = try AcceptOutcome.decode(json(#"{"payment_id":"\#(paymentID)","payment_state":"held"}"#))
        XCTAssertEqual(held.charge, .charged)
        let pending = try AcceptOutcome.decode(json(#"{"payment_id":"\#(paymentID)","payment_state":"pending"}"#))
        XCTAssertEqual(pending.charge, .charging)
        let processing = try AcceptOutcome.decode(json(#"{"payment_id":"\#(paymentID)","payment_state":"processing"}"#))
        XCTAssertEqual(processing.charge, .charging)
    }

    func testOnlyADeclineIsWorthTellingTheFilmer() {
        XCTAssertNil(AcceptOutcome(paymentID: paymentID, charge: .charging).filmerNotice(skaterName: "rider_nguyen"))
        XCTAssertNil(AcceptOutcome(paymentID: paymentID, charge: .charged).filmerNotice(skaterName: "rider_nguyen"))
        XCTAssertEqual(
            AcceptOutcome(paymentID: paymentID, charge: .declined).filmerNotice(skaterName: "rider_nguyen"),
            "You're booked, but rider_nguyen's card was declined. They've been asked to pay with another card. Until they do, either of you can cancel for free."
        )
    }

    // MARK: - Rows

    func testPaymentStateRawValuesMatchPostgresLabels() {
        XCTAssertEqual(
            [PaymentState.pending, .processing, .held, .released, .refunded, .credited, .declined, .cancelled]
                .map(\.rawValue),
            ["pending", "processing", "held", "released", "refunded", "credited", "declined", "cancelled"]
        )
    }

    func testASessionPaymentDecodesFromPostgres() throws {
        let payment = try SupabaseDecoders.decoder.decode(SessionPayment.self, from: json(
            #"{"id":"\#(paymentID)","filming_request_id":"\#(requestID)","state":"declined","total_cents":13800,"payment_method_label":null}"#
        ))
        XCTAssertEqual(payment, SessionPayment(
            id: paymentID, filmingRequestID: requestID, state: .declined,
            totalCents: 13800, paymentMethodLabel: nil))
    }

    func testARequestCarriesWhenItsCardWasSavedAndWhoAccepted() throws {
        let row = try SupabaseDecoders.decoder.decode(FilmingRequest.self, from: json(#"""
            {"id":"\#(requestID)","skater_id":"\#(skaterID)","requested_filmer_id":null,
             "filmer_id":null,"package":"hourly_street","spot_id":null,"lat":42.35,"lng":-71.07,
             "location_label":"Copley","starts_at":"2027-01-15T17:00:00+00:00",
             "ends_at":"2027-01-15T19:00:00+00:00","lighting":"daylight","security_risk":"low",
             "notes":null,"rate_cents":null,"status":"requested","accepted_at":null,
             "cancelled_at":null,"cancelled_by":null,"cancellation_was_late":null,
             "created_at":"2027-01-10T12:00:00+00:00","card_saved_at":"2027-01-10T12:01:00+00:00",
             "skater":{"username":"rider_nguyen"},"filmer":null}
            """#))
        XCTAssertNotNil(row.cardSavedAt)
        XCTAssertNil(row.filmer)
        XCTAssertTrue(FilmingRequest.columns.contains("card_saved_at"))
        XCTAssertTrue(FilmingRequest.columns.contains("filmer:profiles!filmer_id(username)"))
    }

    // MARK: - What My requests says about each request's money

    func testAnOpenRequestWithNoCardNeedsOne() {
        // Filmers can't see it until a card is saved (the backend's RLS).
        let request = request(status: .requested, cardSaved: false)
        XCTAssertEqual(request.paymentNotice(payment: nil, now: now), .needsCard)
    }

    func testAnOpenRequestWithACardSavedSaysNothing() {
        XCTAssertNil(request(status: .requested, cardSaved: true).paymentNotice(payment: nil, now: now))
    }

    func testAnExpiredOrCancelledRequestNeverAsksForACard() {
        let expired = request(status: .requested, cardSaved: false, startsAt: now.addingTimeInterval(-60))
        XCTAssertNil(expired.paymentNotice(payment: nil, now: now))
        XCTAssertNil(request(status: .cancelled, cardSaved: false).paymentNotice(payment: nil, now: now))
    }

    func testAnAcceptedRequestSaysWhereItsChargeStands() {
        let accepted = request(status: .accepted, cardSaved: true)
        XCTAssertEqual(accepted.paymentNotice(payment: payment(.pending), now: now), .charging)
        XCTAssertEqual(accepted.paymentNotice(payment: payment(.processing), now: now), .charging)
        XCTAssertEqual(accepted.paymentNotice(payment: payment(.held), now: now), .held)
        XCTAssertEqual(accepted.paymentNotice(payment: payment(.declined), now: now), .declined)
        XCTAssertNil(accepted.paymentNotice(payment: payment(.released), now: now))
        XCTAssertNil(accepted.paymentNotice(payment: nil, now: now))
    }

    func testEachChargeNoticeOpensTheMatchingPaymentStatus() {
        XCTAssertEqual(PaymentStatusScreen.Status(notice: .charging), .processing)
        XCTAssertEqual(PaymentStatusScreen.Status(notice: .held), .held)
        XCTAssertEqual(PaymentStatusScreen.Status(notice: .declined), .declined)
        // A missing card is fixed from My requests itself, not on this screen.
        XCTAssertNil(PaymentStatusScreen.Status(notice: .needsCard))
    }

    // MARK: - Checkout: Confirm request -> save a card

    func testConfirmingCreatesTheRequestThenOpensTheCardSheet() async {
        let api = FakeCardPaymentAPI()
        let flow = CardPaymentFlow(api: api)
        var created = 0
        var shown: [CardSheet] = []

        await flow.saveCard(createRequest: { created += 1; return self.requestID }) { sheet in
            shown.append(sheet)
            return .completed
        }

        XCTAssertEqual(created, 1)
        XCTAssertEqual(api.setupRequests, [requestID])
        XCTAssertEqual(shown, [.saveCard(FakeCardPaymentAPI.setupSheet)])
        XCTAssertEqual(flow.state, .cardSaved)
    }

    func testAnUnverifiedSkaterIsSentToVerifyTheirIDAndSeesNoSheet() async {
        let api = FakeCardPaymentAPI()
        api.setupError = EdgeFunctionError(
            statusCode: 403, body: json(#"{"error":"identity_verification_required","requires":"identity"}"#))
        let flow = CardPaymentFlow(api: api)
        var shown = 0

        await flow.saveCard(createRequest: { self.requestID }) { _ in shown += 1; return .completed }

        XCTAssertEqual(flow.state, .needsIDVerification)
        XCTAssertEqual(shown, 0)
    }

    func testAnUnconfirmedAgeIsAlsoSentToVerifyTheirID() async {
        // identity_is_adult is false *or* unknown; IDVerifyScreen explains which.
        let api = FakeCardPaymentAPI()
        api.setupError = EdgeFunctionError(
            statusCode: 403, body: json(#"{"error":"adult_verification_required","requires":"adult"}"#))
        let flow = CardPaymentFlow(api: api)

        await flow.saveCard(createRequest: { self.requestID }) { _ in .completed }

        XCTAssertEqual(flow.state, .needsIDVerification)
    }

    func testClosingTheSheetLeavesTheRequestNeedingACard() async {
        let flow = CardPaymentFlow(api: FakeCardPaymentAPI())

        await flow.saveCard(createRequest: { self.requestID }) { _ in .canceled }

        XCTAssertEqual(flow.state, .needsCard)
        XCTAssertEqual(flow.requestID, requestID)
    }

    func testTryingAgainReusesTheRequestInsteadOfSendingASecondOne() async {
        let api = FakeCardPaymentAPI()
        let flow = CardPaymentFlow(api: api)
        var created = 0
        let create: () async throws -> UUID = { created += 1; return self.requestID }

        await flow.saveCard(createRequest: create) { _ in .canceled }
        await flow.saveCard(createRequest: create) { _ in .completed }

        XCTAssertEqual(created, 1)
        XCTAssertEqual(api.setupRequests, [requestID, requestID])
        XCTAssertEqual(flow.state, .cardSaved)
    }

    func testARequestThatAlreadyExistsIsNeverCreatedAgain() async {
        // My requests' "Add a card" opens the flow for a request it already has.
        let api = FakeCardPaymentAPI()
        let flow = CardPaymentFlow(api: api, requestID: requestID)
        var created = 0

        await flow.saveCard(createRequest: { created += 1; return UUID() }) { _ in .completed }

        XCTAssertEqual(created, 0)
        XCTAssertEqual(api.setupRequests, [requestID])
    }

    func testAFailedSheetShowsItsMessageAndKeepsTheRequest() async {
        let flow = CardPaymentFlow(api: FakeCardPaymentAPI())

        await flow.saveCard(createRequest: { self.requestID }) { _ in .failed(message: "Card payments couldn't open. Try again.") }

        XCTAssertEqual(flow.state, .failed(message: "Card payments couldn't open. Try again."))
        XCTAssertEqual(flow.requestID, requestID)
    }

    func testARequestThatCouldNotBeSentOpensNoSheet() async {
        let api = FakeCardPaymentAPI()
        let flow = CardPaymentFlow(api: api)
        var shown = 0

        await flow.saveCard(createRequest: { throw URLError(.notConnectedToInternet) }) { _ in shown += 1; return .completed }

        XCTAssertEqual(flow.state, .failed(message: EdgeFunctionError.unreachableMessage))
        XCTAssertNil(flow.requestID)
        XCTAssertTrue(api.setupRequests.isEmpty)
        XCTAssertEqual(shown, 0)
    }

    func testTheButtonSaysWhatTappingItWillDo() {
        XCTAssertEqual(CardPaymentFlow.State.ready.checkoutButtonTitle, "Confirm request")
        XCTAssertEqual(CardPaymentFlow.State.working.checkoutButtonTitle, "Sending…")
        XCTAssertEqual(CardPaymentFlow.State.inSheet.checkoutButtonTitle, "Saving your card…")
        XCTAssertEqual(CardPaymentFlow.State.needsCard.checkoutButtonTitle, "Add a card")
        XCTAssertEqual(CardPaymentFlow.State.failed(message: "x").checkoutButtonTitle, "Try again")
    }

    // MARK: - A declined charge, paid again with another card

    func testPayingAgainOpensTheSheetForTheSamePayment() async {
        let api = FakeCardPaymentAPI()
        let flow = CardPaymentFlow(api: api, requestID: requestID)
        var shown: [CardSheet] = []

        await flow.payAgain(paymentID: paymentID) { sheet in shown.append(sheet); return .completed }

        XCTAssertEqual(api.retriedPayments, [paymentID])
        XCTAssertEqual(shown, [.payAgain(FakeCardPaymentAPI.retrySheet)])
        XCTAssertEqual(flow.state, .paid)
    }

    func testClosingTheRetrySheetChangesNothing() async {
        let flow = CardPaymentFlow(api: FakeCardPaymentAPI(), requestID: requestID)

        await flow.payAgain(paymentID: paymentID) { _ in .canceled }

        XCTAssertEqual(flow.state, .ready)
    }

    func testAPaymentThatIsNoLongerOpenSaysWhy() async {
        let api = FakeCardPaymentAPI()
        api.retryError = EdgeFunctionError(statusCode: 409, body: json(#"{"error":"This payment is already held."}"#))
        let flow = CardPaymentFlow(api: api, requestID: requestID)

        await flow.payAgain(paymentID: paymentID) { _ in .completed }

        XCTAssertEqual(flow.state, .failed(message: "This payment is already held."))
    }

    // MARK: - The store

    func testMyRequestsLoadsEachAcceptedRequestsPayment() async {
        let accepted = FakeFilmingRequestsAPI.request(
            id: requestID, skaterID: skaterID, startsAt: now, status: .accepted, rateCents: 12000)
        let api = FakeFilmingRequestsAPI(requests: [accepted])
        api.payments = [SessionPayment(id: paymentID, filmingRequestID: requestID, state: .declined,
                                       totalCents: 13800, paymentMethodLabel: nil)]
        let store = FilmingRequestsStore(api: api)

        await store.loadMyRequests(userID: skaterID)

        XCTAssertEqual(store.payment(for: accepted)?.state, .declined)
    }

    func testAcceptingHandsBackWhatHappenedToTheCharge() async throws {
        let filmerID = UUID()
        let open = FakeFilmingRequestsAPI.request(id: requestID, skaterID: skaterID, startsAt: now)
        let api = FakeFilmingRequestsAPI(requests: [open])
        api.acceptingFilmerID = filmerID
        api.acceptOutcome = AcceptOutcome(paymentID: paymentID, charge: .declined)
        let store = FilmingRequestsStore(api: api)
        await store.loadFilmerInbox(userID: filmerID)

        let outcome = try await store.accept(open, quoteCents: nil, userID: filmerID)

        XCTAssertEqual(outcome.charge, .declined)
        XCTAssertTrue(store.discover.isEmpty)
    }

    // MARK: - The publishable key

    func testOnlyAPublishableKeyIsAccepted() {
        XCTAssertEqual(StripePublishableKey.validated("pk_test_51AbcdefGHIJ"), "pk_test_51AbcdefGHIJ")
        XCTAssertEqual(StripePublishableKey.validated("pk_live_51AbcdefGHIJ"), "pk_live_51AbcdefGHIJ")
        // The line was missing from the build's Secrets file.
        XCTAssertNil(StripePublishableKey.validated(nil))
        XCTAssertNil(StripePublishableKey.validated(""))
        XCTAssertNil(StripePublishableKey.validated("$(STRIPE_PUBLISHABLE_KEY)"))
        // A secret or restricted key must never be usable from the app.
        XCTAssertNil(StripePublishableKey.validated("sk_test_51AbcdefGHIJ"))
        XCTAssertNil(StripePublishableKey.validated("rk_test_51AbcdefGHIJ"))
        XCTAssertNil(StripePublishableKey.validated("pk_test_"))
    }

    func testSurroundingWhitespaceIsIgnored() {
        XCTAssertEqual(StripePublishableKey.validated(" pk_test_51AbcdefGHIJ\n"), "pk_test_51AbcdefGHIJ")
    }

    // MARK: - Helpers

    private func request(status: FilmingRequestStatus, cardSaved: Bool, startsAt: Date? = nil) -> FilmingRequest {
        FakeFilmingRequestsAPI.request(
            id: requestID, skaterID: skaterID, startsAt: startsAt ?? now.addingTimeInterval(86_400),
            status: status, cardSavedAt: cardSaved ? now : nil)
    }

    private func payment(_ state: PaymentState) -> SessionPayment {
        SessionPayment(id: paymentID, filmingRequestID: requestID, state: state,
                       totalCents: 13800, paymentMethodLabel: nil)
    }

    private func json(_ string: String) -> Data { Data(string.utf8) }
}

@MainActor
final class FakeCardPaymentAPI: CardPaymentAPI {
    static let setupSheet = CardSetupSheet(
        setupIntentClientSecret: "seti_1_secret_a", ephemeralKeySecret: "ek_test_1", customerID: "cus_1")
    static let retrySheet = DeclinedChargeSheet(
        paymentIntentClientSecret: "pi_1_secret_b", ephemeralKeySecret: "ek_test_2",
        customerID: "cus_1", amountCents: 13800, currency: "usd")

    var setupError: Error?
    var retryError: Error?
    private(set) var setupRequests: [UUID] = []
    private(set) var retriedPayments: [UUID] = []

    func cardSetupSheet(forRequest requestID: UUID) async throws -> CardSetupSheet {
        setupRequests.append(requestID)
        if let setupError { throw setupError }
        return Self.setupSheet
    }

    func declinedChargeSheet(forPayment paymentID: UUID) async throws -> DeclinedChargeSheet {
        retriedPayments.append(paymentID)
        if let retryError { throw retryError }
        return Self.retrySheet
    }
}
