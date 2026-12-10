import SwiftUI

/// Top-level navigation switch, driven entirely by `AuthManager.state` --
/// every screen below is reached from exactly one of these three branches,
/// so there is a single place that decides "is the driver logged in".
struct RootView: View {
    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch authManager.state {
            case .unknown:
                SplashView()
            case .signedOut:
                OnboardingRootView()
            case .pendingIdentityVerification(let email):
                IdentityVerificationView(email: email)
            case .pendingPasswordReset:
                ResetPasswordView()
            case .signedIn:
                MainTabView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: authManager.state)
        .onChangeCompat(of: scenePhase) { newPhase in
            // Belt-and-suspenders alongside `StevarisApp`'s sign-in-time
            // reconciliation: a session can also finish while THIS process
            // stayed alive but its `SessionViewModel`/poll loop was torn
            // down (view dismissed, app merely backgrounded) -- re-checking
            // on every return to foreground catches that case too, not just
            // "app was fully killed and relaunched". Cheap/no-op the vast
            // majority of the time (zero Live Activities to check).
            if newPhase == .active, case .signedIn = authManager.state {
                Task { await PushManager.shared.reconcileStaleActivities(apiClient: authManager.apiClient) }
            }
        }
    }
}

private struct SplashView: View {
    var body: some View {
        VStack(spacing: AppTheme.Spacing.md) {
            Image(systemName: "bolt.car.fill")
                .font(.system(size: 56))
                .foregroundStyle(AppTheme.Colors.brandPrimary)
            Text("Stevaris")
                .font(AppTheme.Typography.largeTitle)
        }
    }
}
