import Foundation

/// Per-build-configuration API base URL. Xcode scheme selection (Debug /
/// Staging / Release) picks the active configuration; wire each scheme's
/// "Active Compilation Conditions" (see project.yml) to define exactly one
/// of `DEBUG` / `STAGING` / (neither, for Release) so this resolves without
/// any runtime plist lookup.
///
/// `nonisolated` -- plain static config constants referenced as default
/// parameter values from other nonisolated types (`APIClient`,
/// `KeychainStore`, `LiveSessionSocket`, ...); see `KeychainStore`'s doc
/// comment for why nothing here can be allowed to inherit MainActor
/// isolation from a project's default-actor-isolation setting.
nonisolated public enum AppConfig {
    /// Placeholder payment-API host. Point each scheme at your own API
    /// before shipping a build.
    public static let apiBaseURL: URL = {
        #if STAGING
        return URL(string: "https://api.example.com")!
        #elseif DEBUG
        // Reachable directly from the Simulator or a physical device over
        // the internet -- no SSH tunnel / same-LAN requirement needed.
        return URL(string: "https://api.example.com")!
        #else
        return URL(string: "https://api.example.com")!
        #endif
    }()

    /// Matches `app/config.py`'s `apns_topic` default and the bundle id in
    /// project.yml -- keep the three in sync.
    public static let bundleIdentifier = "com.stevaris.app"

    /// Stripe publishable key (`pk_...`, never a secret key). This copy
    /// ships a placeholder so the project builds without a merchant account.
    /// A key that starts with `pk_live_` selects live mode.
    public static let stripePublishableKey = "pk_test_REPLACE_ME"

    /// Sign in with Google's OAuth client id (NOT a secret -- this identifies
    /// the app to Google, same posture as `stripePublishableKey` above). This
    /// is the "iOS" application-type OAuth client created in Google Cloud
    /// Console for `bundleIdentifier` (has no client secret -- only "Web
    /// application" type clients do). Kept in sync with Info.plist's
    /// `GIDClientID` key + reversed-scheme `CFBundleURLTypes` entry (see that
    /// file's doc comment) and with Supabase's Google provider "Client IDs"
    /// allow-list, which must also include this value (comma-separated
    /// alongside the separate Web client id used server-side) or GoTrue's
    /// `id_token` grant rejects the sign-in with an audience mismatch --
    /// same shape as the Apple "Client IDs" fix in AuthManager.signInWithApple.
    public static let googleClientID = "YOUR_IOS_CLIENT_ID.apps.googleusercontent.com"

    /// Custom URL scheme this app registers to catch the account-
    /// verification email's magic-link redirect -- MUST match
    /// payment-api's `STEVARIS_AUTH_REDIRECT_URL` setting (default below)
    /// and Info.plist's `CFBundleURLTypes`. See AuthManager.handleAuthCallback.
    public static let authCallbackURL = "stevaris://auth-callback"

    /// Matches `app/config.py`'s `APNS_USE_SANDBOX` (default `True`) --
    /// Apple runs entirely separate sandbox/production APNs environments
    /// keyed off which provisioning profile signed the build, not the app's
    /// own build configuration per se, but in practice a Debug build is
    /// always development-signed (sandbox) and Staging/Release are always
    /// distribution-signed (TestFlight/App Store -> production), so this
    /// mirrors `apiBaseURL`'s `#if` shape rather than needing a runtime
    /// provisioning-profile inspection.
    public static let apnsEnvironment: String = {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }()
}
