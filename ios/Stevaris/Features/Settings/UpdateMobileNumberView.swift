import Combine
import SwiftUI

/// Add/change the mobile number on an already-verified account (`Settings
/// -> Update mobile number`). Reuses the exact same `sendMobileOtp`/
/// `verifyMobileOtp` pair `IdentityVerificationView` uses during onboarding
/// -- the backend endpoints are identical either way (any signed-in caller
/// can call them, verified or not) -- this is just a second entry point
/// into the same flow, for a driver who is already verified and wants to
/// change the number on file rather than complete first-time verification.
struct UpdateMobileNumberView: View {
    @EnvironmentObject private var authManager: AuthManager
    @Environment(\.dismiss) private var dismiss
    /// Current phone on file, if any -- shown as a starting point / context.
    let currentPhone: String?

    @State private var code = ""
    @State private var selectedCountry: CountryCode = .default
    @State private var nationalNumber = ""
    @State private var showCountryPicker = false
    @State private var sentPhone = ""
    @State private var codeSent = false
    @State private var isSubmitting = false
    @State private var isSendingCode = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var didSucceed = false
    @State private var resendCooldownUntil: Date?
    @State private var now = Date()

    private let cooldownTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        List {
            if let currentPhone, !codeSent {
                Section {
                    LabeledContent("Current number", value: currentPhone)
                }
            }

            if !codeSent {
                Section {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        Button {
                            showCountryPicker = true
                        } label: {
                            HStack(spacing: 4) {
                                Text(selectedCountry.displayLabel)
                                Image(systemName: "chevron.down").font(.caption2)
                            }
                        }
                        TextField("New phone number", text: $nationalNumber)
                            .textContentType(.telephoneNumber)
                            .keyboardType(.phonePad)
                    }
                } footer: {
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(AppTheme.Colors.danger)
                    }
                }
                Section {
                    Button {
                        Task { await sendCode() }
                    } label: {
                        if isSendingCode {
                            ProgressView()
                        } else {
                            Text("Send code")
                        }
                    }
                    .disabled(!isPlausiblePhone(composedPhone) || isSendingCode)
                }
            } else {
                Section {
                    Text("We sent a 6-digit code to \(sentPhone).")
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                    TextField("6-digit code", text: $code)
                        .keyboardType(.numberPad)
                        .onChangeCompat(of: code) { newValue in
                            code = String(newValue.filter(\.isNumber).prefix(6))
                        }
                } footer: {
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(AppTheme.Colors.danger)
                    } else if let infoMessage {
                        Text(infoMessage).foregroundStyle(AppTheme.Colors.success)
                    } else if didSucceed {
                        Text("Your mobile number has been updated.")
                            .foregroundStyle(AppTheme.Colors.success)
                    }
                }
                Section {
                    Button {
                        Task { await verify() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Verify")
                        }
                    }
                    .disabled(code.count != 6 || isSubmitting)

                    resendButton
                }
            }
        }
        .navigationTitle(currentPhone == nil ? "Add mobile number" : "Update mobile number")
        .sheet(isPresented: $showCountryPicker) {
            CountryPickerSheet(selected: $selectedCountry)
        }
        .onReceive(cooldownTimer) { date in now = date }
    }

    private var resendButton: some View {
        let remaining = remainingCooldownSeconds
        return Button {
            Task { await sendCode() }
        } label: {
            Text(remaining > 0 ? "Resend code (\(remaining)s)" : "Resend code")
        }
        .disabled(remaining > 0 || isSendingCode)
    }

    private var remainingCooldownSeconds: Int {
        guard let resendCooldownUntil else { return 0 }
        return max(0, Int(resendCooldownUntil.timeIntervalSince(now).rounded(.up)))
    }

    private func isPlausiblePhone(_ value: String) -> Bool {
        value.hasPrefix("+") && value.dropFirst().count >= 7 && value.dropFirst().allSatisfy(\.isNumber)
    }

    /// See `IdentityVerificationView.composedPhone`'s identical doc comment
    /// -- combines the picked country's dial code with the typed national
    /// number into a full E.164 string.
    private var composedPhone: String {
        var digits = nationalNumber.filter(\.isNumber)
        if digits.hasPrefix("0") { digits.removeFirst() }
        return selectedCountry.dialCode + digits
    }

    private func sendCode() async {
        let isResend = codeSent
        let target = isResend ? sentPhone : composedPhone
        isSendingCode = true
        errorMessage = nil
        infoMessage = nil
        defer { isSendingCode = false }
        do {
            _ = try await authManager.sendMobileOtp(phone: target)
            sentPhone = target
            codeSent = true
            code = ""
            if isResend { infoMessage = "A new code is on its way." }
            resendCooldownUntil = Date().addingTimeInterval(60)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func verify() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await authManager.verifyMobileOtp(phone: sentPhone, code: code)
            didSucceed = true
            HapticManager.shared.success()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }
}
