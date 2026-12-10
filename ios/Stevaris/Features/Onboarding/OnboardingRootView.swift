import AuthenticationServices
import Foundation
import GoogleSignIn
import SwiftUI
import UIKit

/// Signed-out entry point. `WelcomeView` -> primary "Sign up" / secondary
/// "Log in" buttons, each opening its OWN sheet (`SignUpView` /
/// `LoginSheetView`) with a deliberately IDENTICAL layout (Apple button,
/// Google button, an "OR" divider, then the email/password fallback) --
/// only the copy and the network call at the bottom differ. The two sheets
/// never link to each other (no "Already have an account? Sign in" inside
/// `SignUpView`, no "New here? Sign up" inside `LoginSheetView`): every
/// entry point is `WelcomeView`'s two buttons, so it's always unambiguous
/// which flow a driver is in. Every path funnels into `AuthManager`, whose
/// `state` (and therefore `RootView`) decides what's shown next --
/// including, for a brand-new account, `IdentityVerificationView` before
/// the main app is reachable.
struct OnboardingRootView: View {
    var body: some View {
        NavigationStack {
            WelcomeView()
        }
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var authManager: AuthManager
    @State private var showSignUp = false
    @State private var showLogin = false

    var body: some View {
        VStack(spacing: AppTheme.Spacing.lg) {
            Spacer()
            VStack(spacing: AppTheme.Spacing.md) {
                Image(systemName: "bolt.car.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(AppTheme.Colors.brandPrimary)
                Text("Charge on\nyour terms.")
                    .font(AppTheme.Typography.largeTitle)
                    .multilineTextAlignment(.center)
                Text("Find a charger. Tap to pay. Drive on.")
                    .font(AppTheme.Typography.body)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            // Surfaces AuthManager.notice (e.g. "Password updated. Please
            // sign in with your new password." from completePasswordReset())
            // exactly once, then clears it -- this is the screen every
            // signed-out path (including a just-finished password reset)
            // always lands back on, so it's the one place a one-shot notice
            // is guaranteed to be visible.
            if let notice = authManager.notice {
                Text(notice)
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.success)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppTheme.Spacing.md)
                    .onAppear {
                        Task {
                            try? await Task.sleep(nanoseconds: 4_000_000_000)
                            if authManager.notice == notice { authManager.notice = nil }
                        }
                    }
            }
            Spacer()
            VStack(spacing: AppTheme.Spacing.sm) {
                Button("Sign up") { showSignUp = true }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Log in") { showLogin = true }
                    .buttonStyle(SecondaryButtonStyle())
            }
            Text("By continuing, you agree to Stevaris's Terms of Service and acknowledge you've read our Privacy Policy.")
                .font(AppTheme.Typography.caption)
                .foregroundStyle(AppTheme.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, AppTheme.Spacing.xs)
        }
        .padding(AppTheme.Spacing.lg)
        .background(AppTheme.Colors.background)
        .sheet(isPresented: $showSignUp) { SignUpView() }
        .sheet(isPresented: $showLogin) { LoginSheetView() }
    }
}

/// Shared visual chrome for the two auth sheets (`SignUpView`/
/// `LoginSheetView`) so a layout tweak to one is never accidentally applied
/// to only the other. Callers supply the "OR"-divided halves: social
/// buttons above, the email/password fallback + submit button below.
private struct AuthSheetScaffold<Social: View, EmailForm: View>: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder let social: () -> Social
    @ViewBuilder let emailForm: () -> EmailForm

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppTheme.Spacing.md) {
                    social()

                    HStack {
                        Rectangle().fill(Color.gray.opacity(0.25)).frame(height: 1)
                        Text("OR")
                            .font(AppTheme.Typography.caption)
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                        Rectangle().fill(Color.gray.opacity(0.25)).frame(height: 1)
                    }
                    .padding(.vertical, AppTheme.Spacing.xs)

                    emailForm()
                }
                .padding(AppTheme.Spacing.lg)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .foregroundStyle(AppTheme.Colors.textPrimary)
                    }
                }
            }
        }
    }
}

/// Text field styling shared by `SignUpView`/`LoginSheetView`'s email/
/// password fallback -- pulled out so the two forms stay pixel-identical.
private func authTextField<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    content()
        .padding()
        .background(AppTheme.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                .strokeBorder(Color.gray.opacity(0.25))
        )
}

/// Registration: "Sign up with Apple" / "Sign up with Google" / "Sign up
/// with Email" (email + password, single screen -- no multi-step wizard),
/// deliberately laid out identically to `LoginSheetView` per the product
/// requirement that Sign Up and Sign In "follow the same layout and user
/// experience" -- only the copy and endpoint (`register` vs `login`/
/// `signInWith*`) differ. Full name isn't collected here (Sign In doesn't
/// have an equivalent extra field either, and Stevaris greets a driver fine
/// without one); Apple still supplies it on first consent, same as before.
struct SignUpView: View {
    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        AuthSheetScaffold(title: "Sign up") {
            VStack(spacing: AppTheme.Spacing.md) {
                SignInWithAppleButton(.signUp) { request in
                    request.requestedScopes = [.fullName, .email]
                } onCompletion: { result in
                    Task { await handleAppleSignUp(result) }
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 50)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control))

                Button {
                    Task { await handleGoogleSignUp() }
                } label: {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        Image(systemName: "g.circle.fill")
                        Text("Sign up with Google")
                    }
                }
                .buttonStyle(GoogleButtonStyle())
            }
        } emailForm: {
            VStack(spacing: AppTheme.Spacing.md) {
                authTextField {
                    TextField("Email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                authTextField {
                    SecureField("Password (at least 8 characters)", text: $password)
                        .textContentType(.newPassword)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.danger)
                }

                Button {
                    Task { await submitEmailSignUp() }
                } label: {
                    if isSubmitting {
                        ProgressView().tint(.white)
                    } else {
                        Text("Create account")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!isPlausibleEmail(email) || password.count < 8 || isSubmitting)
            }
        }
    }

    private func isPlausibleEmail(_ value: String) -> Bool {
        guard let atIndex = value.firstIndex(of: "@") else { return false }
        let domain = value[value.index(after: atIndex)...]
        return !value.hasPrefix("@") && domain.contains(".") && domain.count >= 3
    }

    private func submitEmailSignUp() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await authManager.register(email: email, password: password)
            // No further navigation needed here -- AuthManager.state now
            // drives RootView straight to IdentityVerificationView (the
            // mandatory OTP gate every sign-up method goes through, Apple/
            // Google included) or MainTabView, tearing this whole sheet
            // down on its own.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleAppleSignUp(_ result: Result<ASAuthorization, Error>) async {
        errorMessage = nil
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = error.localizedDescription
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let identityToken = String(data: tokenData, encoding: .utf8) else {
                errorMessage = "Could not read the Apple identity token."
                return
            }
            let fullName = credential.fullName.flatMap { components -> String? in
                let formatted = PersonNameComponentsFormatter().string(from: components)
                return formatted.isEmpty ? nil : formatted
            }
            do {
                try await authManager.signInWithApple(identityToken: identityToken, fullName: fullName)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Same GoTrue `id_token` grant as `LoginSheetView.handleGoogleSignIn`
    /// (Google gives no separate "sign up" credential type -- the account
    /// is auto-created server-side on first use either way); only the
    /// button copy above communicates "sign up" vs "sign in" intent.
    private func handleGoogleSignUp() async {
        errorMessage = nil
        guard let presenter = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?
            .windows.first(where: \.isKeyWindow)?.rootViewController
        else {
            errorMessage = "Could not present Google Sign-In."
            return
        }
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let idToken = result.user.idToken?.tokenString else {
                errorMessage = "Could not read the Google identity token."
                return
            }
            try await authManager.signInWithGoogle(idToken: idToken)
        } catch {
            let nsError = error as NSError
            if nsError.domain == "com.google.GIDSignIn", nsError.code == -5 {
                return
            }
            errorMessage = error.localizedDescription
        }
    }
}

/// Sign in: "Sign in with Apple" / "Sign in with Google" / "Sign in with
/// Email and Password", laid out identically to `SignUpView` via the shared
/// `AuthSheetScaffold` -- only the copy and endpoint (`login`/
/// `signInWith*`, never `register`) differ. Existing-user-only: unlike
/// `SignUpView` this never creates an account, so a brand-new Apple/Google
/// identity here still gets funneled into the same `.pendingIdentityVerification`
/// gate server-side (GoTrue's `id_token` grant auto-creates on first use
/// regardless of which sheet the tap came from).
struct LoginSheetView: View {
    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        AuthSheetScaffold(title: "Log in") {
            VStack(spacing: AppTheme.Spacing.md) {
                SignInWithAppleButton(.signIn) { request in
                    request.requestedScopes = [.fullName, .email]
                } onCompletion: { result in
                    Task { await handleAppleSignIn(result) }
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 50)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control))

                Button {
                    Task { await handleGoogleSignIn() }
                } label: {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        Image(systemName: "g.circle.fill")
                        Text("Sign in with Google")
                    }
                }
                .buttonStyle(GoogleButtonStyle())
            }
        } emailForm: {
            VStack(spacing: AppTheme.Spacing.md) {
                authTextField {
                    TextField("Email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                authTextField {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.danger)
                }

                Button {
                    Task { await submitLogin() }
                } label: {
                    if isSubmitting {
                        ProgressView().tint(.white)
                    } else {
                        Text("Log in")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(email.isEmpty || password.isEmpty || isSubmitting)

                NavigationLink("Forgotten your password?") { ForgotPasswordView(prefillEmail: email) }
                    .font(AppTheme.Typography.caption)
                    .padding(.top, AppTheme.Spacing.xs)
            }
        }
    }

    private func submitLogin() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await authManager.login(email: email, password: password)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        errorMessage = nil
        switch result {
        case .failure(let error):
            // A user-cancelled sheet is not an error worth surfacing.
            if (error as? ASAuthorizationError)?.code != .canceled {
                errorMessage = error.localizedDescription
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let identityToken = String(data: tokenData, encoding: .utf8) else {
                errorMessage = "Could not read the Apple identity token."
                return
            }
            let fullName = credential.fullName.flatMap { components -> String? in
                let formatted = PersonNameComponentsFormatter().string(from: components)
                return formatted.isEmpty ? nil : formatted
            }
            do {
                try await authManager.signInWithApple(identityToken: identityToken, fullName: fullName)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Presents Google's own sign-in sheet, then hands the resulting ID
    /// token to `AuthManager.signInWithGoogle` (payment-api's `/v1/mobile/
    /// auth/google`, mirroring Apple above). Requires a presenting
    /// `UIViewController` -- there is no SwiftUI-native equivalent of
    /// `SignInWithAppleButton` for Google, so this reaches into UIKit for
    /// just that one call.
    private func handleGoogleSignIn() async {
        errorMessage = nil
        guard let presenter = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?
            .windows.first(where: \.isKeyWindow)?.rootViewController
        else {
            errorMessage = "Could not present Google Sign-In."
            return
        }
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let idToken = result.user.idToken?.tokenString else {
                errorMessage = "Could not read the Google identity token."
                return
            }
            try await authManager.signInWithGoogle(idToken: idToken)
            dismiss()
        } catch {
            let nsError = error as NSError
            // kGIDSignInErrorCodeCanceled -- the user dismissed the sheet;
            // not worth surfacing, same treatment as Apple's `.canceled` above.
            if nsError.domain == "com.google.GIDSignIn", nsError.code == -5 {
                return
            }
            errorMessage = error.localizedDescription
        }
    }
}

/// `POST /v1/mobile/auth/forgot-password` -- always returns 202 regardless of
/// whether the address exists (see the backend route's doc comment), so the
/// confirmation message here is intentionally the same either way.
struct ForgotPasswordView: View {
    @EnvironmentObject private var authManager: AuthManager
    @State private var email: String
    @State private var isSubmitting = false
    @State private var sent = false

    init(prefillEmail: String = "") {
        _email = State(initialValue: prefillEmail)
    }

    var body: some View {
        Form {
            Section {
                TextField("Email", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
            } footer: {
                Text("We'll send a password reset link if an account exists for this email.")
            }
            if sent {
                Text("Check your email for a reset link.")
                    .foregroundStyle(AppTheme.Colors.success)
            }
            Button {
                Task {
                    isSubmitting = true
                    defer { isSubmitting = false }
                    try? await authManager.forgotPassword(email: email)
                    sent = true
                }
            } label: {
                if isSubmitting {
                    ProgressView()
                } else {
                    Text("Send reset link")
                }
            }
            .disabled(email.isEmpty || isSubmitting)
        }
        .navigationTitle("Reset password")
    }
}
