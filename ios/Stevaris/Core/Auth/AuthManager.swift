import Combine
import Foundation

nonisolated public enum AuthState: Equatable, Sendable {
    case unknown          // startup, before the Keychain has been consulted
    case signedOut
    /// Tokens exist (register/login/apple/google already succeeded) but the
    /// account hasn't completed the mandatory email/mobile OTP check yet --
    /// see `IdentityVerificationView`. Applies uniformly regardless of how
    /// the account was created; there is no bypass for Apple/Google.
    case pendingIdentityVerification(email: String?)
    /// Tokens exist from tapping the password-reset email's deep link
    /// (`type=recovery`), but they must NOT be treated as a normal signed-in
    /// session -- the only thing this state permits is `resetPassword(_:)`.
    /// See `handleAuthCallback`/`ResetPasswordView`.
    case pendingPasswordReset
    case signedIn(MeResponse)
}

/// Owns the token lifecycle: login/register/refresh/logout, Keychain
/// persistence, and (via `AuthTokenProviding`) transparent refresh-on-401
/// for every other `APIClient` call. `@MainActor` because `authState` drives
/// SwiftUI navigation directly (see App/RootView.swift).
@MainActor
public final class AuthManager: ObservableObject, AuthTokenProviding {
    @Published public private(set) var state: AuthState = .unknown

    /// One-shot message for the NEXT screen to surface then clear (e.g.
    /// `WelcomeView` showing "Password updated" right after
    /// `resetPassword(_:)` bounces back to `.signedOut`) -- deliberately not
    /// part of `AuthState` itself since it's a transient banner, not a
    /// navigation destination.
    @Published public var notice: String?

    public let apiClient: APIClient
    private let keychain: KeychainStore
    private var accessToken: String?
    private var refreshToken: String?

    public init(apiClient: APIClient, keychain: KeychainStore = .shared) {
        self.apiClient = apiClient
        self.keychain = keychain
        apiClient.tokenProvider = self
    }

    /// Call once at app launch. Restores a persisted session optimistically
    /// (no blocking network round-trip) -- `/v1/mobile/auth/me` then confirms it in
    /// the background; an invalid/expired refresh token surfaces through the
    /// normal 401 -> refresh -> `handleSessionExpired` path on the next call.
    public func restoreSession() async {
        guard let stored = keychain.load(StoredSession.self) else {
            state = .signedOut
            return
        }
        accessToken = stored.accessToken
        refreshToken = stored.refreshToken
        do {
            let me = try await apiClient.me()
            if me.verificationRequired == true {
                state = .pendingIdentityVerification(email: me.email)
            } else {
                // Reconciled BEFORE flipping `state` (not after) -- `state`
                // driving `MainTabView`'s appearance means its `.onAppear`
                // read of `ActiveSessionStore` must never race a
                // still-in-flight reconcile call.
                await reconcileActiveSession()
                state = .signedIn(me)
            }
        } catch {
            state = .signedOut
        }
    }

    public func register(email: String, password: String, fullName: String? = nil) async throws {
        let response = try await apiClient.register(email: email, password: password, fullName: fullName)
        try await applyTokens(from: response)
    }

    public func login(email: String, password: String) async throws {
        let response = try await apiClient.login(email: email, password: password)
        try await applyTokens(from: response)
    }

    public func resendVerification(email: String) async throws {
        try await apiClient.resendVerification(email: email)
    }

    /// `fullName`, if provided, is Apple's one-time first-run consent-sheet
    /// value (see `ASAuthorizationAppleIDCredential.fullName` at the call
    /// site in OnboardingRootView). Apple having verified the identity_token
    /// does NOT satisfy our own mandatory OTP check -- a brand-new account
    /// still lands in `.pendingIdentityVerification` exactly like email/
    /// password signup (see `_finish_auth_response` server-side).
    public func signInWithApple(identityToken: String, fullName: String? = nil) async throws {
        let response = try await apiClient.appleSignIn(identityToken: identityToken, fullName: fullName)
        try await applyTokens(from: response)
    }

    /// `idToken` is `GIDGoogleUser.idToken.tokenString` from the native
    /// Google Sign-In SDK (see OnboardingRootView's Google button). Exactly
    /// mirrors `signInWithApple` -- both ultimately hit GoTrue's `id_token`
    /// grant server-side (payment-api's `/v1/mobile/auth/{apple,google}`).
    ///
    /// One-time setup this depends on (see AppConfig.googleClientID's doc
    /// comment for the full checklist): a Google Cloud Console "iOS" OAuth
    /// client for `AppConfig.bundleIdentifier`, that client id wired into
    /// `AppConfig.googleClientID` + Info.plist's `GIDClientID`/reversed-
    /// scheme `CFBundleURLTypes` entry, and added to this Supabase
    /// project's Google provider "Client IDs" field (comma-separated
    /// alongside the existing Web client id used for `signInWithOAuth`
    /// elsewhere in the platform).
    public func signInWithGoogle(idToken: String) async throws {
        let response = try await apiClient.googleSignIn(idToken: idToken)
        try await applyTokens(from: response)
    }

    public func forgotPassword(email: String) async throws {
        try await apiClient.forgotPassword(email: email)
    }

    /// Completes the forgot-password flow from `.pendingPasswordReset` (the
    /// recovery token saved by `handleAuthCallback` is already what
    /// `apiClient.resetPassword` authenticates with).
    ///
    /// Deliberately does NOT sign the driver straight into the app the way
    /// `verifyEmailOtp`/`verifyMobileOtp` do -- product requirement is that
    /// a password reset always bounces back to a fresh Sign In, never
    /// auto-activates a session off the one-time recovery token. Leaves
    /// `state` untouched (still `.pendingPasswordReset`) so the caller
    /// (`ResetPasswordView`) can show its own brief "Password updated"
    /// confirmation before calling `completePasswordReset()`.
    public func resetPassword(newPassword: String) async throws {
        try await apiClient.resetPassword(newPassword: newPassword)
    }

    /// Discards the recovery token and returns to `.signedOut` (Sign In),
    /// surfacing `notice` there. Call once `ResetPasswordView` has shown its
    /// own confirmation for `resetPassword(_:)`'s success.
    public func completePasswordReset() async {
        notice = "Password updated. Please sign in with your new password."
        await logout()
    }

    /// Completes sign-in from the account-verification email's magic-link
    /// redirect (`AppConfig.authCallbackURL`, e.g.
    /// "stevaris://auth-callback#access_token=...&refresh_token=...&..."),
    /// caught by `StevarisApp`'s `.onOpenURL` -> here. GoTrue puts the
    /// token pair in the URL FRAGMENT (implicit-grant style), not the
    /// query string, since fragments never leave the client (not even sent
    /// to a server) -- so this must parse `url.fragment`, not
    /// `URLComponents.queryItems`.
    ///
    /// Best-effort / silent on a malformed or foreign URL: `.onOpenURL`
    /// fires for ANY URL matching a registered scheme (including the
    /// Google Sign-In reversed-client-id one GIDSignIn also claims), so a
    /// URL this method doesn't recognise is simply not ours to handle --
    /// not an error worth surfacing to the driver.
    ///
    /// GoTrue includes `type` alongside the token pair in the fragment --
    /// `magiclink` for account-verification links (`_generate_verification_link`)
    /// and `recovery` for password-reset links (`_generate_recovery_link`).
    /// This is the ONLY signal distinguishing the two, so a `recovery` link
    /// must NOT fall through to `.signedIn` like every other case here --
    /// that would silently log the driver in without ever letting them pick
    /// a new password, defeating the whole point of "forgot password".
    public func handleAuthCallback(url: URL) async {
        guard url.scheme == "stevaris", let fragment = url.fragment else { return }
        let params = Dictionary(
            fragment.split(separator: "&").compactMap { pair -> (String, String)? in
                let parts = pair.split(separator: "=", maxSplits: 1)
                guard parts.count == 2, let value = parts[1].removingPercentEncoding else { return nil }
                return (String(parts[0]), value)
            },
            uniquingKeysWith: { first, _ in first }
        )
        guard let access = params["access_token"], let refresh = params["refresh_token"] else {
            return
        }
        accessToken = access
        refreshToken = refresh
        try? keychain.save(StoredSession(accessToken: access, refreshToken: refresh))

        if params["type"] == "recovery" {
            state = .pendingPasswordReset
            return
        }
        do {
            let me = try await apiClient.me()
            if me.verificationRequired == true {
                state = .pendingIdentityVerification(email: me.email)
            } else {
                await reconcileActiveSession()
                state = .signedIn(me)
            }
        } catch {
            // The token pair GoTrue just issued was invalid/expired by the
            // time we got here (e.g. a stale/reopened link) -- fall back to
            // signed-out rather than getting stuck showing a spinner. Just
            // clears locally: a token `/me` already rejected isn't worth a
            // server-side revoke round-trip.
            clearLocalSession()
        }
    }

    /// Deletes the signed-in user's account server-side and, only once that
    /// has actually succeeded, clears local session state. On failure the
    /// caller stays signed in so the error message it shows remains visible
    /// (and "delete" is simply retryable) instead of racing a sign-out
    /// transition that would tear the confirming view down mid-error.
    /// The account is already gone server-side once `deleteAccount()`
    /// succeeds -- unlike `logout()`, there's no session left worth
    /// revoking, so this clears local state directly rather than also
    /// firing a (pointless, possibly-erroring) server-side logout call.
    public func deleteAccount() async throws {
        try await apiClient.deleteAccount()
        clearLocalSession()
    }

    /// Change password / update email (`Features/Settings/*`) -- both
    /// require an already-signed-in session, unlike `resetPassword` which
    /// trusts a recovery-link token instead.
    public func changePassword(currentPassword: String, newPassword: String) async throws {
        try await apiClient.changePassword(currentPassword: currentPassword, newPassword: newPassword)
    }

    /// On success, re-checks `/me` so `state`'s cached `MeResponse.email`
    /// (surfaced e.g. via `.pendingIdentityVerification(email:)`) never
    /// drifts from the account's real login identifier.
    public func updateEmail(currentPassword: String, newEmail: String) async throws {
        try await apiClient.updateEmail(currentPassword: currentPassword, newEmail: newEmail)
        if case .signedIn = state {
            let me = try await apiClient.me()
            state = .signedIn(me)
        }
    }

    /// Revokes the session server-side (best-effort -- see
    /// `apiClient.logout()`'s doc comment) and THEN clears local state,
    /// in that order: once `clearLocalSession()` runs there's no token left
    /// to authenticate the revoke call with. Best-effort by design: even if
    /// the server round-trip fails or times out, the driver must still end
    /// up signed out locally -- a flaky network must never strand someone
    /// on a "Log out" tap.
    public func logout() async {
        try? await apiClient.logout()
        clearLocalSession()
    }

    private func clearLocalSession() {
        accessToken = nil
        refreshToken = nil
        keychain.clear()
        // `ActiveSessionStore` is a plain `UserDefaults` pointer, NOT scoped
        // per-account (see its doc comment) -- it exists purely to resume
        // the CURRENT session across an app kill, not to survive an
        // intentional sign-out. Without this, a non-terminal session left
        // over from a previous account/login (e.g. an abandoned test charge
        // that was never stopped) would resurface as "Active session" for
        // whoever logs in next on this device, even though it isn't theirs
        // and there's no real charger involved. The actual charging session
        // itself (if genuinely still open) is unaffected server-side -- this
        // only clears the local UI hint for auto-resuming it.
        ActiveSessionStore.shared.clear()
        PushManager.shared.sessionOpenRequest = nil
        state = .signedOut
    }

    /// Repopulates (or clears) `ActiveSessionStore` from SERVER truth via
    /// `GET /v1/sessions/active`. Called by every path that lands in
    /// `.signedIn` (`restoreSession`, `handleAuthCallback`, `applyTokens`,
    /// both OTP verifications) -- and deliberately awaited BEFORE `state`
    /// itself flips to `.signedIn` in each of those, not after: `state`
    /// drives `MainTabView` appearing, whose own `.onAppear` reads
    /// `ActiveSessionStore` synchronously, so that read must never race a
    /// still-in-flight reconcile call.
    ///
    /// Fixes a real bug: `ActiveSessionStore` is a local, `UserDefaults`-
    /// only pointer that `clearLocalSession()` deliberately wipes on
    /// logout (so a DIFFERENT account signing in next on this device can't
    /// inherit it -- see that method's comment). That's correct for the
    /// next account, but it also means the ORIGINAL account's own pointer
    /// is gone the moment they log back in, even though their session is
    /// still very much alive server-side -- the charger then just shows
    /// "in use" with no way back into it, and no local pointer to key a
    /// receipt lookup off of either. This closes that gap by asking the
    /// server "does THIS authenticated customer currently own a
    /// non-terminal session" on every sign-in and using that as truth,
    /// rather than depending solely on whatever survived on-device.
    ///
    /// Best-effort: a failure here (offline, transient 5xx, etc.) must
    /// never block sign-in itself -- the driver simply doesn't get an
    /// automatic resume prompt THIS time, and whatever was already in
    /// `ActiveSessionStore` (if anything) is left untouched rather than
    /// risk wiping a still-valid local pointer just because this one
    /// round-trip didn't succeed.
    private func reconcileActiveSession() async {
        do {
            let response = try await apiClient.activeSession()
            if response.active, let session = response.session,
               let chargePointIdentifier = session.chargePointIdentifier {
                ActiveSessionStore.shared.save(ActiveSessionRef(
                    intentId: session.id,
                    chargePointIdentifier: chargePointIdentifier,
                    connectorId: session.connectorId
                ))
            } else {
                ActiveSessionStore.shared.clear()
            }
        } catch {
            // Offline/transient -- see doc comment above.
        }
    }

    /// Persists the token pair regardless of verification status -- the OTP
    /// endpoints below require a bearer token, so they must already work
    /// before verification completes -- then branches on
    /// `verificationRequired` to decide whether the app is actually
    /// reachable yet.
    private func applyTokens(from response: AuthTokenResponse) async throws {
        guard let access = response.accessToken, let refresh = response.refreshToken else {
            throw APIError.invalidResponse
        }
        accessToken = access
        refreshToken = refresh
        try? keychain.save(StoredSession(accessToken: access, refreshToken: refresh))
        if response.verificationRequired == true {
            state = .pendingIdentityVerification(email: response.user?.email)
            return
        }
        let me = try await apiClient.me()
        await reconcileActiveSession()
        state = .signedIn(me)
    }

    // MARK: - Mandatory identity verification (OTP)

    /// (Re)sends the email verification code. Safe to call repeatedly --
    /// payment-api enforces its own resend cooldown and surfaces it as a
    /// thrown `APIError` the caller should show inline rather than retry.
    public func sendEmailOtp() async throws -> OtpSendResponse {
        try await apiClient.sendEmailOtp()
    }

    /// On success, re-checks `/v1/mobile/auth/me` and flips straight to
    /// `.signedIn` -- the caller doesn't need to do anything else to land
    /// in the main app.
    public func verifyEmailOtp(code: String) async throws {
        _ = try await apiClient.verifyEmailOtp(code: code)
        let me = try await apiClient.me()
        await reconcileActiveSession()
        state = .signedIn(me)
    }

    public func sendMobileOtp(phone: String) async throws -> OtpSendResponse {
        try await apiClient.sendMobileOtp(phone: phone)
    }

    public func verifyMobileOtp(phone: String, code: String) async throws {
        _ = try await apiClient.verifyMobileOtp(phone: phone, code: code)
        let me = try await apiClient.me()
        await reconcileActiveSession()
        state = .signedIn(me)
    }

    // MARK: - AuthTokenProviding

    public func currentAccessToken() async -> String? {
        accessToken
    }

    public func refreshAccessToken() async -> String? {
        guard let refreshToken else { return nil }
        do {
            let response = try await apiClient.refresh(refreshToken: refreshToken)
            guard let access = response.accessToken, let newRefresh = response.refreshToken else {
                return nil
            }
            accessToken = access
            self.refreshToken = newRefresh
            try? keychain.save(StoredSession(accessToken: access, refreshToken: newRefresh))
            return access
        } catch {
            return nil
        }
    }

    /// Called by `APIClient` after a refresh attempt has ALREADY failed --
    /// the token is definitively dead, so this clears locally only. It must
    /// NOT call the full `logout()` (which itself makes an authenticated
    /// server call): that call would hit the very same dead token, fail the
    /// same way, and re-enter this method -- unbounded recursion. Whatever
    /// server-side session this token belonged to is either already
    /// expired or will be cleaned up by GoTrue's own TTL regardless.
    public func handleSessionExpired() async {
        clearLocalSession()
    }
}
