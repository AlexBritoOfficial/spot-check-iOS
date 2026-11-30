import Foundation

/// Reads Supabase project config from Info.plist, which in turn pulls the
/// real values from Config/Secrets.xcconfig via Xcode's $(VAR) substitution.
/// Never hardcode a URL/key here — see Config/Secrets.example.xcconfig.
enum AppEnvironment {
    static let supabaseURL: URL = {
        guard
            let scheme = infoString("SUPABASE_SCHEME"),
            let host = infoString("SUPABASE_HOST"),
            !host.isEmpty, !host.hasPrefix("$("),
            let url = URL(string: "\(scheme)://\(host)")
        else {
            fatalError(
                "Missing/invalid SUPABASE_SCHEME or SUPABASE_HOST in Info.plist. "
                    + "Copy Config/Secrets.example.xcconfig to Config/Secrets.xcconfig and fill it in."
            )
        }
        return url
    }()

    static let supabaseAnonKey: String = {
        guard
            let key = infoString("SUPABASE_ANON_KEY"),
            !key.isEmpty, !key.hasPrefix("$(")
        else {
            fatalError(
                "Missing SUPABASE_ANON_KEY in Info.plist. "
                    + "Copy Config/Secrets.example.xcconfig to Config/Secrets.xcconfig and fill it in."
            )
        }
        return key
    }()

    /// Stripe's publishable key, for PaymentSheet. Nil when this build's
    /// Secrets file has no valid one -- deliberately not a fatalError like
    /// Supabase's: the app is usable without card payments, and QA/Release
    /// builds don't carry a key yet. The card sheet says so instead.
    static let stripePublishableKey: String? =
        StripePublishableKey.validated(infoString("STRIPE_PUBLISHABLE_KEY"))

    /// This build's own URL scheme (spotcheck, spotcheck-qa, …), where
    /// Stripe sends the user back after a bank's own page, e.g. 3D Secure.
    static let urlScheme: String? = infoString("APP_URL_SCHEME").flatMap {
        $0.isEmpty || $0.hasPrefix("$(") ? nil : $0
    }

    /// `$(VAR)` left unsubstituted shows up literally as "$(VAR)" when the
    /// build setting is missing entirely, not as an empty string — checked
    /// for above so that failure mode fails loudly instead of silently.
    private static func infoString(_ key: String) -> String? {
        Bundle.main.object(forInfoDictionaryKey: key) as? String
    }
}

/// The only Stripe key allowed in the app. A secret (`sk_`) or restricted
/// (`rk_`) key could create charges if it shipped, so anything that isn't a
/// publishable key is treated as missing.
enum StripePublishableKey {
    static func validated(_ raw: String?) -> String? {
        guard let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let isPublishable = key.hasPrefix("pk_test_") || key.hasPrefix("pk_live_")
        return isPublishable && key.count > "pk_test_".count ? key : nil
    }
}
