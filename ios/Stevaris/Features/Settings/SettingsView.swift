import SwiftUI

/// Profile + security settings + sign out + account deletion (Stevaris-
/// exclusive `GET/PATCH /v1/mobile/profile`, `DELETE /v1/mobile/auth/account`
/// -- see app/services/account_service.py for the server-side detach-cards
/// -> anonymize -> delete-auth-user ordering). Change password/update email/
/// update mobile number live in their own views (`ChangePasswordView`,
/// `UpdateEmailView`, `UpdateMobileNumberView`), all in this directory.
struct SettingsView: View {
    @EnvironmentObject private var authManager: AuthManager
    @State private var profile: Profile?
    @State private var errorMessage: String?
    @State private var isDeletingAccount = false
    @State private var showDeleteConfirmation = false

    var body: some View {
        List {
            if let profile {
                Section("Account") {
                    LabeledContent("Email", value: profile.email ?? "")
                    if let name = profile.fullName {
                        LabeledContent("Name", value: name)
                    }
                    if let phone = profile.phone {
                        LabeledContent("Phone", value: phone)
                    }
                }

                Section("Security") {
                    NavigationLink {
                        ChangePasswordView()
                    } label: {
                        Label("Change password", systemImage: "lock.fill")
                    }
                    NavigationLink {
                        UpdateEmailView()
                    } label: {
                        Label("Update email", systemImage: "envelope.fill")
                    }
                    NavigationLink {
                        UpdateMobileNumberView(currentPhone: profile.phone)
                    } label: {
                        Label(profile.phone == nil ? "Add mobile number" : "Update mobile number",
                             systemImage: "phone.fill")
                    }
                }
                Section("Lifetime") {
                    LabeledContent("Sessions", value: "\(profile.stats.totalSessions)")
                    if profile.stats.sortedSpendByCurrency.isEmpty {
                        LabeledContent("Total spend", value: Money.format(0, currency: "EUR"))
                    } else {
                        // One line per currency the customer has actually spent
                        // in -- charging in more than one market/currency is a
                        // real scenario post global-expansion-pilot, and a
                        // single summed number would be meaningless across
                        // currencies (see ProfileStats.totalSpendByCurrency).
                        ForEach(profile.stats.sortedSpendByCurrency, id: \.currency) { entry in
                            LabeledContent(
                                profile.stats.sortedSpendByCurrency.count > 1
                                    ? "Total spend (\(entry.currency))" : "Total spend",
                                value: Money.format(entry.minorUnits, currency: entry.currency)
                            )
                        }
                    }
                }
            } else if let errorMessage {
                Text(errorMessage).foregroundStyle(AppTheme.Colors.danger)
            } else {
                ProgressView()
            }

            Section {
                NavigationLink {
                    VehiclesView(apiClient: authManager.apiClient)
                } label: {
                    Label("My vehicles", systemImage: "car.fill")
                }
            } footer: {
                Text("Optional -- helps flag connector mismatches before you plug in.")
            }

            Section {
                Button("Log out", role: .destructive) {
                    HapticManager.shared.tap()
                    Task { await authManager.logout() }
                }
            }

            Section {
                Button(role: .destructive) {
                    HapticManager.shared.warning()
                    showDeleteConfirmation = true
                } label: {
                    if isDeletingAccount {
                        ProgressView()
                    } else {
                        Text("Delete account")
                    }
                }
                .disabled(isDeletingAccount)
            } footer: {
                Text("Permanently deletes your account and saved cards. Past charging receipts are kept for tax/legal record-keeping but are no longer linked to your name or email.")
            }
        }
        .navigationTitle("Settings")
        .onAppear {
            // Not `.task` -- this must re-fire every time Settings becomes
            // visible again (not just on first appearance), so returning
            // from ChangePasswordView/UpdateEmailView/UpdateMobileNumberView
            // picks up whatever just changed (e.g. the new phone number).
            Task { await loadProfile() }
        }
        .confirmationDialog(
            "Delete your account? This cannot be undone.",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete account", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func loadProfile() async {
        do {
            profile = try await authManager.apiClient.profile()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteAccount() async {
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        do {
            try await authManager.deleteAccount()
            HapticManager.shared.success()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }
}
