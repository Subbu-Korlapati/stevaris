import Combine
import SwiftUI

/// Shown by `RootView` whenever `AuthManager.state == .pendingIdentityVerification`
/// -- i.e. after ANY sign-up path (email/password, Apple, or Google): a
/// brand-new account always lands here first, with the app itself
/// unreachable, until either channel below is confirmed. An email code was
/// already auto-sent server-side at signup (see `_finish_auth_response` in
/// `app/api/routes_auth.py`), so this opens straight on the email tab with
/// "Resend code" rather than an initial "Send code" action.
struct IdentityVerificationView: View {
    @EnvironmentObject private var authManager: AuthManager
    let email: String?

    private enum Channel: String, CaseIterable, Identifiable, Equatable {
        case email, mobile
        var id: String { rawValue }
        var label: String { self == .email ? "Email" : "Phone" }
    }

    @State private var channel: Channel = .email
    @State private var code = ""
    @State private var selectedCountry: CountryCode = .default
    @State private var nationalNumber = ""
    @State private var showCountryPicker = false
    /// Full E.164 number a code was actually sent to -- frozen at send time
    /// so a later `nationalNumber`/`selectedCountry` edit (before the user
    /// taps "Send code" again) can't desync what's displayed/verified from
    /// what the backend has on file for this OTP.
    @State private var sentPhone = ""
    @State private var mobileCodeSent = false
    @State private var isSubmitting = false
    @State private var isSendingCode = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var resendCooldownUntil: Date?
    @State private var now = Date()

    private let cooldownTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(spacing: AppTheme.Spacing.lg) {
                VStack(spacing: AppTheme.Spacing.sm) {
                    Image(systemName: "shield.checkerboard")
                        .font(.system(size: 48))
                        .foregroundStyle(AppTheme.Colors.brandPrimary)
                    Text("Verify your account")
                        .font(AppTheme.Typography.title)
                    Text("For your security, confirm it's really you before continuing.")
                        .font(AppTheme.Typography.body)
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, AppTheme.Spacing.xl)

                Picker("Verification method", selection: $channel) {
                    ForEach(Channel.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChangeCompat(of: channel) { _ in
                    errorMessage = nil
                    infoMessage = nil
                }

                if channel == .email {
                    emailVerification
                } else {
                    mobileVerification
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.danger)
                }
                if let infoMessage {
                    Text(infoMessage)
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.success)
                }

                Spacer()

                Button("Log out", role: .destructive) { Task { await authManager.logout() } }
                    .font(AppTheme.Typography.caption)
            }
            .padding(AppTheme.Spacing.lg)
            .background(AppTheme.Colors.background)
            .onReceive(cooldownTimer) { date in now = date }
        }
    }

    // MARK: - Email

    private var emailVerification: some View {
        VStack(spacing: AppTheme.Spacing.md) {
            if let email {
                Text("We sent a 6-digit code to \(email).")
                    .font(AppTheme.Typography.body)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            }
            codeField
            Button {
                Task { await verifyEmail() }
            } label: {
                if isSubmitting {
                    ProgressView().tint(.white)
                } else {
                    Text("Verify")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(code.count != 6 || isSubmitting)

            resendButton { await resendEmail() }
        }
    }

    // MARK: - Mobile

    private var mobileVerification: some View {
        VStack(spacing: AppTheme.Spacing.md) {
            if !mobileCodeSent {
                HStack(spacing: AppTheme.Spacing.sm) {
                    fieldBackground {
                        Button {
                            showCountryPicker = true
                        } label: {
                            HStack(spacing: 4) {
                                Text(selectedCountry.displayLabel)
                                Image(systemName: "chevron.down")
                                    .font(.caption2)
                            }
                            .foregroundStyle(AppTheme.Colors.textPrimary)
                        }
                    }
                    .fixedSize()

                    fieldBackground {
                        TextField("Phone number", text: $nationalNumber)
                            .textContentType(.telephoneNumber)
                            .keyboardType(.phonePad)
                    }
                }
                .sheet(isPresented: $showCountryPicker) {
                    CountryPickerSheet(selected: $selectedCountry)
                }
                Button {
                    Task { await sendMobileCode() }
                } label: {
                    if isSendingCode {
                        ProgressView().tint(.white)
                    } else {
                        Text("Send code")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!isPlausiblePhone(composedPhone) || isSendingCode)
            } else {
                Text("We sent a 6-digit code to \(sentPhone).")
                    .font(AppTheme.Typography.body)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                    .multilineTextAlignment(.center)
                codeField
                Button {
                    Task { await verifyMobile() }
                } label: {
                    if isSubmitting {
                        ProgressView().tint(.white)
                    } else {
                        Text("Verify")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(code.count != 6 || isSubmitting)

                resendButton { await sendMobileCode() }
            }
        }
    }

    // MARK: - Shared bits

    private var codeField: some View {
        fieldBackground {
            TextField("6-digit code", text: $code)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(AppTheme.Typography.monoNumeric)
                .onChangeCompat(of: code) { newValue in
                    code = String(newValue.filter(\.isNumber).prefix(6))
                }
        }
    }

    private func resendButton(_ action: @escaping () async -> Void) -> some View {
        let remaining = remainingCooldownSeconds
        return Button {
            Task { await action() }
        } label: {
            Text(remaining > 0 ? "Resend code (\(remaining)s)" : "Resend code")
                .font(AppTheme.Typography.caption)
        }
        .disabled(remaining > 0 || isSendingCode)
    }

    private var remainingCooldownSeconds: Int {
        guard let resendCooldownUntil else { return 0 }
        return max(0, Int(resendCooldownUntil.timeIntervalSince(now).rounded(.up)))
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

    private func isPlausiblePhone(_ value: String) -> Bool {
        value.hasPrefix("+") && value.dropFirst().count >= 7 && value.dropFirst().allSatisfy(\.isNumber)
    }

    /// Combines the picked country's dial code with the typed national
    /// number into the full E.164 string the backend requires (`^\+[1-9]
    /// \d{6,14}$` -- `app/api/schemas.py::MobileOtpSendRequest`). Drops a
    /// single leading trunk "0" if present (e.g. UK "07911 123456" ->
    /// "+447911123456") since that's how most national formats are written
    /// but must NOT appear in E.164.
    private var composedPhone: String {
        var digits = nationalNumber.filter(\.isNumber)
        if digits.hasPrefix("0") { digits.removeFirst() }
        return selectedCountry.dialCode + digits
    }

    // MARK: - Actions

    private func verifyEmail() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await authManager.verifyEmailOtp(code: code)
            // On success AuthManager flips straight to .signedIn -- RootView
            // tears this screen down, nothing further to do here.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func resendEmail() async {
        isSendingCode = true
        errorMessage = nil
        infoMessage = nil
        defer { isSendingCode = false }
        do {
            _ = try await authManager.sendEmailOtp()
            infoMessage = "A new code is on its way."
            resendCooldownUntil = Date().addingTimeInterval(60)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func sendMobileCode() async {
        // Before the first send, compose from the country picker + national
        // number field; on a later "Resend code" tap (once `mobileCodeSent`
        // is true and that input is hidden) keep targeting the exact number
        // the backend already has a pending code for.
        let target = mobileCodeSent ? sentPhone : composedPhone
        isSendingCode = true
        errorMessage = nil
        infoMessage = nil
        defer { isSendingCode = false }
        do {
            _ = try await authManager.sendMobileOtp(phone: target)
            sentPhone = target
            mobileCodeSent = true
            code = ""
            resendCooldownUntil = Date().addingTimeInterval(60)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func verifyMobile() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await authManager.verifyMobileOtp(phone: sentPhone, code: code)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Searchable country dial-code picker sheet, opened by tapping the flag +
/// dial code chip next to the phone number field above. Not `private` --
/// also reused by `Features/Settings/UpdateMobileNumberView.swift` for the
/// same country+number entry UI on an already-verified account.
struct CountryPickerSheet: View {
    @Binding var selected: CountryCode
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [CountryCode] {
        guard !query.isEmpty else { return CountryCode.all }
        return CountryCode.all.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.dialCode.contains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { country in
                Button {
                    selected = country
                    dismiss()
                } label: {
                    HStack {
                        Text(country.flag)
                        Text(country.name)
                            .foregroundStyle(AppTheme.Colors.textPrimary)
                        Spacer()
                        Text(country.dialCode)
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                        if country == selected {
                            Image(systemName: "checkmark")
                                .foregroundStyle(AppTheme.Colors.brandPrimary)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search country")
            .navigationTitle("Country code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
