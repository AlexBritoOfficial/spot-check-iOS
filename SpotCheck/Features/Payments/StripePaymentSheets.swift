@preconcurrency import StripePaymentSheet
import SwiftUI
import UIKit

/// The one place StripePaymentSheet is touched: presents Stripe's sheet for a
/// CardSheet and reports how it closed in CardPaymentFlow's terms.
///
/// Unlike Identity's sheet, PaymentSheet needs the publishable key, and it
/// must come from the same Stripe account as the secret key the functions
/// use -- otherwise Stripe can't find the intent and the sheet fails to load.
@MainActor
enum StripePaymentSheets {
    static func present(_ sheet: CardSheet) async -> CardSheetOutcome {
        guard let publishableKey = AppEnvironment.stripePublishableKey else {
            return .failed(message: "Card payments aren't set up in this build yet.")
        }
        guard let presenter = UIApplication.shared.topmostViewController else {
            return .failed(message: unavailableMessage)
        }
        StripeAPI.defaultPublishableKey = publishableKey

        let paymentSheet: PaymentSheet
        switch sheet {
        case .saveCard(let setup):
            paymentSheet = PaymentSheet(
                setupIntentClientSecret: setup.setupIntentClientSecret,
                configuration: configuration(customerID: setup.customerID, ephemeralKeySecret: setup.ephemeralKeySecret)
            )
        case .payAgain(let charge):
            paymentSheet = PaymentSheet(
                paymentIntentClientSecret: charge.paymentIntentClientSecret,
                configuration: configuration(customerID: charge.customerID, ephemeralKeySecret: charge.ephemeralKeySecret)
            )
        }

        // The sheet keeps itself alive until its completion runs.
        return await withCheckedContinuation { continuation in
            paymentSheet.present(from: presenter) { result in
                switch result {
                case .completed:
                    continuation.resume(returning: .completed)
                case .canceled:
                    continuation.resume(returning: .canceled)
                case .failed:
                    // Stripe's errors are written for developers; a declined
                    // card is shown inside the sheet before it ever gets here.
                    continuation.resume(returning: .failed(message: unavailableMessage))
                }
            }
        }
    }

    private static func configuration(customerID: String, ephemeralKeySecret: String) -> PaymentSheet.Configuration {
        var configuration = PaymentSheet.Configuration()
        configuration.merchantDisplayName = "Spot Check"
        configuration.customer = .init(id: customerID, ephemeralKeySecret: ephemeralKeySecret)
        if let scheme = AppEnvironment.urlScheme {
            configuration.returnURL = "\(scheme)://stripe-redirect"
        }
        return configuration
    }

    private static let unavailableMessage = "Card payments couldn't open. Try again."
}

extension View {
    /// Hands Stripe the URL it sends the user back to after a bank's own page
    /// (3D Secure and similar), so PaymentSheet can finish. Other URLs pass by.
    func handlesStripeRedirects() -> some View {
        onOpenURL { url in
            StripeAPI.handleURLCallback(with: url)
        }
    }
}
