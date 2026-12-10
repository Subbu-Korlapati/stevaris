import SwiftUI

/// Change the account's login email (`Settings -> Update email`). Applies
/// immediately server-side; a fraud-signal notice is sent to the OLD
/// address (see `app/services/auth_email_service.py::send_email_changed_email`).
/// Requires `currentPassword` for the same reason as `ChangePasswordView` --
/// email is the account's recovery/login identifier, as security-sensitive
/// as the password itself.
struct UpdateEmailView: View {
    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.dismiss) private var dismiss

    @State private var currentPassword = ""
    @State private var newEmail = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var didSucceed = false

    private var isPlausibleEmail: Bool {
        newEmail.contains("@") && newEmail.contains(".") && !newEmail.contains(" ")
    }

    var body: some View {
        List {
            Section {
                TextField("New email address", text: $newEmail)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .autocapitalization(.none)
                    .autocorrectionDisabled()
            }
            Section {
                SecureField("Current password", text: $currentPassword)
                    .textContentType(.password)
            } footer: {
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(AppTheme.Colors.danger)
                } else if didSucceed {
                    Text("Your login email has been updated. We've sent a security notice to your old address.")
                        .foregroundStyle(AppTheme.Colors.success)
                } else {
                    Text("For your security, confirm your password to change your login email.")
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                }
            }
            Section {
                Button {
                    Task { await submit() }
                } label: {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Text("Update email")
                    }
                }
                .disabled(!isPlausibleEmail || currentPassword.isEmpty || isSubmitting)
            }
        }
        .navigationTitle("Update email")
    }

    private func submit() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await authManager.updateEmail(currentPassword: currentPassword, newEmail: newEmail)
            didSucceed = true
            HapticManager.shared.success()
            currentPassword = ""
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }
}
