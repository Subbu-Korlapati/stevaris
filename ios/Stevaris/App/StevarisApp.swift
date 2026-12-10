import SwiftUI
import GoogleSignIn

@main
struct StevarisApp: App {
    // Only needed for the two APNs registration callbacks (see
    // Core/Push/AppDelegate.swift) -- everything else about the app's
    // lifecycle stays pure SwiftUI.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var authManager: AuthManager
    @StateObject private var locationManager = LocationManager()

    init() {
        let client = APIClient()
        _authManager = StateObject(wrappedValue: AuthManager(apiClient: client))
        StripeService.shared.configure(publishableKey: AppConfig.stripePublishableKey)
        PushManager.shared.configure(apiClient: client)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(authManager)
                .environmentObject(locationManager)
                .task {
                    await authManager.restoreSession()
                }
                .onChangeCompat(of: authManager.state) { newState in
                    // Prompt for notification permission only once there is
                    // a customer to attach the device token to -- asking
                    // during onboarding, before the user has any session to
                    // be notified about, would just burn the one-shot OS
                    // permission prompt at the least motivating moment.
                    if case .signedIn = newState {
                        PushManager.shared.requestAuthorizationAndRegister()
                        Task { await PushManager.shared.reconcileStaleActivities(apiClient: authManager.apiClient) }
                    }
                }
                .onOpenURL { url in
                    // Three distinct URLs land here: the Google Sign-In SDK's
                    // reversed-client-id callback (claimed first, since it owns
                    // that exact scheme and nothing else does), a Live Activity
                    // tap (`stevaris://session?...`), and our own
                    // "stevaris://auth-callback" verification-email magic link
                    // (see AuthManager.handleAuthCallback).
                    if GIDSignIn.sharedInstance.handle(url) {
                        return
                    }
                    if PushManager.shared.openSession(url: url) {
                        return
                    }
                    Task { await authManager.handleAuthCallback(url: url) }
                }
        }
    }
}
