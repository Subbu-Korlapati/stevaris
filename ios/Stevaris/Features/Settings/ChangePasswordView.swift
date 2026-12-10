import SwiftUI

/// Change password from within a normal signed-in session (`Settings ->
/// Change password`). Unlike `ResetPasswordView` (reached only via the
/// forgot-password email's recovery link, no current password needed),
/// this requires `currentPassword` -- see
/// `app/api/routes_mobile_auth.py::change_password`'s doc comment for why.
struct ChangePasswordView: View {
    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.dismiss) private var dismiss

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var didSucceed = false

    private var validationError: String? {
        if currentPassword.isEmpty {
            return "Enter your current password."
        }
        if newPassword.count < 8 {
            return "New password must be at least 8 characters."
        }
        if newPassword != confirmPassword {
            return "New passwords don't match."
        }
        return nil
    }

    var body: some View {
        List {
            Section {
                SecureField("Current password", text: $currentPassword)
                    .textContentType(.password)
            }
            Section {
                SecureField("New password", text: $newPassword)
                    .textContentType(.newPassword)
                SecureField("Confirm new password", text: $confirmPassword)
                    .textContentType(.newPassword)
            } footer: {
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(AppTheme.Colors.danger)
                } else if didSucceed {
                    Text("Your password has been changed. We've sent you a confirmation email.")
                        .foregroundStyle(AppTheme.Colors.success)
                }
            }
            Section {
                Button {
                    Task { await submit() }
                } label: {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Text("Update password")
                    }
                }
                .disabled(currentPassword.isEmpty || newPassword.isEmpty || confirmPassword.isEmpty || isSubmitting)
            }
        }
        .navigationTitle("Change password")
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
            try await authManager.changePassword(currentPassword: currentPassword, newPassword: newPassword)
            didSucceed = true
            HapticManager.shared.success()
            currentPassword = ""
            newPassword = ""
            confirmPassword = ""
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }
}
