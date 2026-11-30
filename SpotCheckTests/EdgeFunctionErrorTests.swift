import Functions
import XCTest
@testable import SpotCheck

/// Every client-facing Edge Function fails with `{ "error": ... }` and
/// sometimes a `message` (`_shared/http.ts`). These pin what the app shows
/// for each shape, so a machine code never reaches the screen.
final class EdgeFunctionErrorTests: XCTestCase {

    func testASentenceInErrorIsShownAsIs() {
        let error = EdgeFunctionError(
            statusCode: 403,
            body: json(#"{"error":"Only verified filmers and pros can set up payouts."}"#)
        )

        XCTAssertEqual(error.code, "Only verified filmers and pros can set up payouts.")
        XCTAssertEqual(error.userMessage, "Only verified filmers and pros can set up payouts.")
    }

    func testMessageWinsOverAMachineCode() {
        let error = EdgeFunctionError(
            statusCode: 409,
            body: json(#"{"error":"payouts_not_ready","message":"Finish setting up payouts before delivering, so this can be paid out."}"#)
        )

        XCTAssertEqual(error.code, "payouts_not_ready")
        XCTAssertEqual(error.userMessage, "Finish setting up payouts before delivering, so this can be paid out.")
    }

    func testABareMachineCodeIsNeverShown() {
        let error = EdgeFunctionError(
            statusCode: 403,
            body: json(#"{"error":"identity_verification_required","requires":"identity"}"#)
        )

        XCTAssertEqual(error.code, "identity_verification_required")
        XCTAssertEqual(error.userMessage, EdgeFunctionError.genericMessage)
    }

    func testABodyThatIsNotJSONFallsBackToTheGenericMessage() {
        let error = EdgeFunctionError(statusCode: 500, body: Data("<html>Internal error</html>".utf8))

        XCTAssertNil(error.code)
        XCTAssertEqual(error.userMessage, EdgeFunctionError.genericMessage)
    }

    /// The gateway in front of the functions answers in its own shape when a
    /// function isn't reachable -- seen for real against a local stack with no
    /// edge runtime: 503 `{"message":"name resolution failed"}`. That text is
    /// for operators, so the user is told Spot Check can't be reached instead.
    func testTheGatewaysOwnMessageIsNeverShown() {
        let error = EdgeFunctionError(statusCode: 503, body: json(#"{"message":"name resolution failed"}"#))

        XCTAssertNil(error.code)
        XCTAssertTrue(error.isGatewayFailure)
        XCTAssertEqual(error.userMessage, EdgeFunctionError.unreachableMessage)
    }

    func testABadGatewayPageMeansSpotCheckCantBeReached() {
        let error = EdgeFunctionError(statusCode: 502, body: Data("<html>Bad gateway</html>".utf8))

        XCTAssertEqual(error.userMessage, EdgeFunctionError.unreachableMessage)
    }

    func testAGatewayTimeoutMeansSpotCheckCantBeReached() {
        let error = EdgeFunctionError(statusCode: 504, body: Data())

        XCTAssertEqual(error.userMessage, EdgeFunctionError.unreachableMessage)
    }

    /// The edge runtime's own boot failure has `code`, not `error`: the
    /// function never ran, so it is the same outage to the user.
    func testAFunctionThatFailedToBootMeansSpotCheckCantBeReached() {
        let error = EdgeFunctionError(
            statusCode: 503,
            body: json(#"{"code":"BOOT_ERROR","message":"Worker failed to boot (please check logs)"}"#)
        )

        XCTAssertEqual(error.userMessage, EdgeFunctionError.unreachableMessage)
    }

    /// A function that ran and chose a 503 explains itself with `error`;
    /// that explanation still wins.
    func testAFunctionsOwn503KeepsItsOwnSentence() {
        let error = EdgeFunctionError(statusCode: 503, body: json(#"{"error":"Payments are paused for maintenance."}"#))

        XCTAssertFalse(error.isGatewayFailure)
        XCTAssertEqual(error.userMessage, "Payments are paused for maintenance.")
    }

    func testNoConnectionMeansSpotCheckCantBeReached() {
        for code: URLError.Code in [
            .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost,
            .dnsLookupFailed, .timedOut, .networkConnectionLost,
        ] {
            XCTAssertEqual(
                URLError(code).edgeFunctionUserMessage,
                EdgeFunctionError.unreachableMessage,
                "URLError \(code.rawValue)"
            )
        }
    }

    func testAFailedRelayMeansSpotCheckCantBeReached() {
        XCTAssertEqual(FunctionsError.relayError.edgeFunctionUserMessage, EdgeFunctionError.unreachableMessage)
    }

    func testAnUnrelatedURLErrorStaysGeneric() {
        XCTAssertEqual(URLError(.badServerResponse).edgeFunctionUserMessage, EdgeFunctionError.genericMessage)
    }

    /// End to end through the real client: nothing listens on port 1, so the
    /// connection is refused the way it is when the functions host is down.
    func testARealCallToAHostThatIsDownSaysSpotCheckCantBeReached() async {
        let client = FunctionsClient(url: URL(string: "http://127.0.0.1:1/functions/v1")!, headers: [:])

        do {
            _ = try await client.call("identity-session") { $0 }
            XCTFail("Expected the call to fail")
        } catch {
            XCTAssertEqual(error.edgeFunctionUserMessage, EdgeFunctionError.unreachableMessage)
        }
    }

    func testA401AsksTheUserToSignInAgain() {
        let error = EdgeFunctionError(statusCode: 401, body: json(#"{"error":"Not signed in."}"#))

        XCTAssertTrue(error.isNotSignedIn)
        XCTAssertEqual(error.userMessage, "Your session has expired. Sign in again to continue.")
    }

    private func json(_ string: String) -> Data { Data(string.utf8) }
}
