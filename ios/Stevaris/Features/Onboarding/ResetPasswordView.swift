import SwiftUI

/// Shown by `RootView` whenever `AuthManager.state == .pendingPasswordReset`
/// -- reached ONLY by tapping the "Reset my password" link in the Stevaris-
/// branded password-reset email (`auth_email_service.send_password_reset_email`),
/// which deep-links back in with `type=recovery` (see
/// `AuthManager.handleAuthCallback`). This screen's only job is collecting
/// the new password; the recovery token already proves control of the
/// account, so there's no "current password" field.
struct ResetPasswordView: View {
    @EnvironmentObject private var authManager: AuthManager

    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    /// Brief confirmation shown in-place before `completePasswordReset()`
    /// flips `AuthManager.state` to `.signedOut` and tears this view down --
    /// see `submit()`.
    @State private var didSucceed = false

    private var validationError: String? {
        if newPassword.count < 8 {
            return "Password must be at least 8 characters."
        }
        if newPassword != confirmPassword {
            return "Passwords don't match."
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: AppTheme.Spacing.lg) {
                if didSucceed {
                    successConfirmation
                } else {
                    VStack(spacing: AppTheme.Spacing.sm) {
                        Image(systemName: "lock.rotation")
                            .font(.system(size: 48))
                            .foregroundStyle(AppTheme.Colors.brandPrimary)
                        Text("Set a new password")
                            .font(AppTheme.Typography.title)
                        Text("Choose a new password for your Stevaris account.")
                            .font(AppTheme.Typography.body)
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, AppTheme.Spacing.xl)

                    VStack(spacing: AppTheme.Spacing.md) {
                        fieldBackground {
                            SecureField("New password", text: $newPassword)
                                .textContentType(.newPassword)
                        }
                        fieldBackground {
                            SecureField("Confirm new password", text: $confirmPassword)
                                .textContentType(.newPassword)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(AppTheme.Typography.caption)
                            .foregroundStyle(AppTheme.Colors.danger)
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView().tint(.white)
                        } else {
                            Text("Update password")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(newPassword.isEmpty || confirmPassword.isEmpty || isSubmitting)

                    Spacer()

                    Button("Cancel", role: .destructive) { Task { await authManager.logout() } }
                        .font(AppTheme.Typography.caption)
                }
            }
            .padding(AppTheme.Spacing.lg)
            .background(AppTheme.Colors.background)
        }
    }

    /// Shown in place of the form for a beat after a successful update --
    /// gives the driver visible confirmation before `submit()` calls
    /// `completePasswordReset()` and `RootView` swaps to Sign In underneath
    /// them, rather than the screen just vanishing with no feedback.
    private var successConfirmation: some View {
        VStack(spacing: AppTheme.Spacing.md) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(AppTheme.Colors.success)
            Text("Password updated")
                .font(AppTheme.Typography.title)
            Text("Taking you to sign in\u{2026}")
                .font(AppTheme.Typography.body)
                .foregroundStyle(AppTheme.Colors.textSecondary)
            Spacer()
        }
    }

    @ViewBuilder
    private func fieldBackground<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding()
            .background(AppTheme.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                    .strokeBorder(Color.gray.opacity(0.25))
            )
    }

    private func submit() async {
        if let validationError {
            errorMessage = validationError
            return
        }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await authManager.resetPassword(newPassword: newPassword)
            withAnimation { didSucceed = true }
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            await authManager.completePasswordReset()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
