# Discovery: the Stevaris iOS app (reference implementation)

Phase 1 deliverable for the Android build-out. Everything below was read
directly from `ios/` (64 Swift files, ~8.3k lines excluding
generated models/tests) plus the platform docs it links to
(`docs/API_CONTRACTS.md`, the `stevaris_ios_payment_app` plan). Nothing here
is guessed — every claim cites the iOS source file it came from so it can be
re-verified as the iOS app evolves.

This is the "read this before building anything" doc for Android, mirroring
the iOS plan's own §0.

---

## 1. What Stevaris is

A native "discover → pay → charge → receipt" EV charging app talking
**only** to `payment-api` (never OCPP/Bridge/Kafka/CPO tables directly — see
the workspace's payment-architecture rule). It is a *new* consumer app, not
a separate product from a home-charger owner control app. Launch
scope is Ireland, EUR, AC-only (Type 1/2, 7.2 kW / 22 kW three-phase) — no
DC/CCS/CHAdeMO, no battery-SOC UI, no "stop at 80%" (the AC OCPP 1.6 fleet
cannot report SOC).

## 2. Architecture (iOS)

- **Pattern:** SwiftUI + MVVM, `async/await` throughout, no Combine beyond
  what SwiftUI's `@Published` requires.
- **DI:** no framework — `@EnvironmentObject` for the two app-wide
  singletons (`AuthManager`, `LocationManager`) injected at the `App` root,
  plus constructor injection of a shared `APIClient` into every
  `*ViewModel`/`View` that needs it (each `View`'s `init` accepts an
  optional `APIClient?` and falls back to `APIClient()` — every real call
  site instead threads through `authManager.apiClient` so all screens share
  one authenticated client).
- **State management:** one `ObservableObject` view model per screen/feature
  (`@MainActor final class ... ObservableObject`), `@Published` properties,
  screens are a `switch` over an enum "phase"/"state" rather than several
  independent booleans (`SessionPhase`, `ChargerResolveViewModel.State`,
  `ReceiptViewModel.State`).
- **Navigation:** `NavigationStack` + `NavigationLink`/`.sheet`/
  `.navigationDestination`, one root `switch` on auth state
  (`RootView`) deciding between Splash / Onboarding / Identity verification
  / Password reset / `MainTabView` (4-tab `TabView`: Discover, Activity,
  Wallet, Settings).
- **Singletons:** `AuthManager.shared`-style singletons for
  cross-cutting, non-view-scoped state: `KeychainStore.shared`,
  `PushManager.shared`, `HapticManager.shared`, `PaymentPreferenceStore.shared`,
  `ActiveSessionStore.shared`, `StripeService.shared`.

## 3. Project / folder structure (iOS)

```
ios/
  project.yml                 XcodeGen spec (no committed .xcodeproj)
  Stevaris/
    App/                      Entry point, root auth-state router, tab bar, Theme/
    Core/
      Networking/             APIClient (JWT+refresh+idempotency), PaymentAPI (typed calls), LiveSessionSocket (WS), APIError
      Auth/                   AuthManager (state machine), KeychainStore
      Payments/               StripeService (PaymentSheet wrapper), PaymentPreferenceStore
      Location/               LocationManager (CoreLocation + geofencing)
      Scanning/                QRScannerView (AVFoundation)
      Push/                   PushManager (APNs + Live Activity), AppDelegate
      Haptics/                HapticManager
      Models/                 Generated (OpenAPI) + hand-authored DTOs
    Features/                 One folder per product area (see §5)
    Shared/                   Cross-feature value types: AppConfig, Money, ChargerIdentity, ConnectorCompatibility, CountryCode, StationAvailability, StationStartCTA, LiveActivityAttributes
    Resources/                Assets.xcassets, entitlements
  StevarisWidgets/            WidgetKit extension (Lock Screen / Dynamic Island Live Activity)
  StevarisTests/              XCTest unit tests (10 files, model decoding, money formatting, state machine, etc.)
```

Every feature folder is `View` + a colocated `@MainActor ... ObservableObject`
view model in the same or an adjacent file — never a separate
Interactor/Presenter/Router layer. There's no repository abstraction between
the view model and `APIClient`; `PaymentAPI.swift` (an `extension APIClient`)
*is* the data layer.

## 4. Screens and navigation flow

```mermaid
flowchart TD
    Splash --> Onboarding
    Splash --> Verify[Identity verification]
    Splash --> Reset[Password reset]
    Splash --> Main[Main tabs]
    Onboarding -->|Sign up / Sign in| Verify
    Onboarding -->|already verified| Main
    Verify --> Main
    Main --> Discover
    Main --> Activity[History]
    Main --> Wallet
    Main --> Settings
    Discover --> Scan[QR / manual scan]
    Discover --> StationDetail
    Scan --> StationDetail
    StationDetail --> Arrival[Arrival Mode]
    StationDetail --> Estimate
    StationDetail --> Resume[Resume active session]
    Estimate --> PaymentConfirm[Stripe PaymentSheet]
    Estimate --> ActiveSession
    PaymentConfirm --> ActiveSession
    ActiveSession --> Receipt
    ActiveSession --> Proof[Session proof]
    Activity --> Receipt
    Activity --> Proof
    Settings --> ChangePassword
    Settings --> UpdateEmail
    Settings --> UpdateMobile
    Settings --> Vehicles
    Vehicles --> VehicleForm
```

Root routing is a single `switch` on one `AuthState` enum
(`unknown | signedOut | pendingIdentityVerification | pendingPasswordReset | signedIn`)
— **this is the one thing to get exactly right on Android**, since almost
every other screen is reachable in only one place from it.

## 5. Feature-by-feature notes

### Onboarding / auth (`Features/Onboarding/`)
- One `WelcomeView` → two sheets, `SignUpView`/`LoginSheetView`, laid out
  **identically** (Apple button, Google button, "OR" divider, email+password
  fallback) — only copy and endpoint differ. There is no cross-link between
  the two sheets.
- Sign in with Apple (`AuthenticationServices`) and Sign in with Google
  (native `GoogleSignIn` SDK, not a web redirect) both exchange an identity
  token with GoTrue via `payment-api`'s `/v1/mobile/auth/{apple,google}` —
  **Android equivalents:** Credential Manager / Sign in with Google for
  Android, no Apple option obviously.
- **Every** sign-up path (email, Apple, Google) lands in a mandatory
  `pendingIdentityVerification` gate (`IdentityVerificationView`) with two
  channels — email OTP (auto-sent at signup) and mobile OTP (opt-in, E.164
  composed from a searchable `CountryCode` picker) — before the main app is
  reachable. A resend cooldown (60s) is client-tracked against a
  `Timer.publish`.
- `ResetPasswordView` is reached only via the password-reset email's deep
  link (`stevaris://auth-callback#access_token=...&type=recovery`), parsed
  from the URL **fragment** (GoTrue's implicit-grant convention — never sent
  to a server) — Android's equivalent is an App Link / custom scheme +
  `Intent` data, same fragment-parsing requirement.
- Forgot-password always shows the same success copy regardless of whether
  the address exists (anti-enumeration, matches the backend's always-202).

### Discovery (`Features/Discovery/`)
- `DiscoverMapView`: MapKit `Map` + horizontal-scrolling "nearby" chip list
  overlaid at the bottom, both fed by one `GET /v1/stations?lat&lng&radius_km`
  call. A QR toolbar button jumps to Scan.
- `StationDetailView` is the single most complex screen: connector picker
  (only shown for >1 connector), per-connector live-status resolution with a
  charge-point-level fallback, a **`StationStartCTA` decision engine**
  (`Shared/StationStartCTA.swift`) that inspects the app's own
  `ActiveSessionStore` pointer to decide between "Start charging" / "View
  active session" / "Start another session" / a blocked state — mirroring a
  backend allowance (`authorization_service._ensure_charger_available`) for
  stale "Finishing" reports (>10 min old) and the same customer's still-fresh
  one. **This CTA-resolution logic must be ported byte-for-byte in intent**,
  not re-derived, since it fixes a real production bug (a stuck "Finishing"
  status permanently blocking new sessions).
- A "Navigate" tap opens a confirmation dialog (shows live availability
  first) before handing off to Apple Maps or Google Maps (if installed) —
  and is the trigger point for arming a `CLCircularRegion` geofence
  (Arrival Mode), not merely viewing the station.
- `ArrivalModeView`: photo carousel, amenities (fixed tag vocabulary →
  icon/label), opening hours (per-day schedule or 24/7), access notes, and a
  system-computed "Confidence Score" badge (color-coded, sample-size aware).
  Pure presentation of fields already fetched by `StationDetailView` — no
  extra network call.

### Scan (`Features/Scan/`)
- Hand-rolled `AVCaptureMetadataOutput` QR scanner (not VisionKit, to avoid
  per-device availability checks) + manual code entry, sharing one
  `ChargerResolveViewModel` state machine (`idle/resolving/resolved/
  invalidFormat/notFound`). Format-checked client-side first
  (`ChargerIdentity.looksValid`, regex `^[A-Z][A-Z0-9]*_.+[PFC]$`) before ever
  calling the API — cheap "that doesn't look right" feedback. An unresolved
  code offers a `mailto:` "Report this code" fallback (no support-ticketing
  backend exists yet).

### Session flow (`Features/Session/`) — the most important state machine
- **Two independent truths** must be merged into one UI state: money
  (`payment_intents.status` via `GET /v1/sessions/{id}`, REST-polled every
  3s) and energy (OCPP state via `WS /v1/sessions/{id}/live`, ~2s cadence).
  `SessionStateMachine.resolve(intentStatus:transactionId:liveState:stopRequested:)`
  is a **pure function** (no SwiftUI/UIKit import) mapping these to one of
  11 `SessionUIState` cases, each with dedicated copy + a specific next
  action (`SessionStateMachine.copy(for:)`). **Port this pure function
  first, unit-test it before wiring any UI to it** — it's the single
  highest-value, highest-risk piece of business logic in the whole app.
- `SessionViewModel` owns a `SessionPhase` (estimating → reviewing →
  authorizing → requiresPaymentConfirmation → active/stopping/finished →
  failed) that's coarser than `SessionUIState` — `SessionUIState` only
  applies *within* the active/stopping/finished phases.
- Payment: `POST /v1/sessions/authorize` either completes directly (server
  charges the caller's default saved card) or returns
  `requires_action + client_secret`, which is when a *hosted* Stripe
  PaymentSheet is shown (`PaymentConfirmationView`) — this is also
  deliberately forced when the driver has chosen "Apple Pay" as their
  preferred method (`WalletView`'s `preferWallet`/`PaymentPreferenceStore`),
  even though a saved card exists. **This "sometimes skip the payment sheet
  entirely" branching is easy to get wrong** — the Android
  Wallet/CheckoutRepository needs the exact same three-way branch (silent
  charge / hosted sheet because guest-or-forced / hosted sheet because
  action-required).
- The session is resumable across an app kill: `ActiveSessionStore`
  (`UserDefaults`-backed, NOT scoped per-account — deliberately wiped on
  logout) persists `{intentId, chargePointIdentifier, connectorId}` the
  instant polling begins; `MainTabView.onAppear` offers a resume sheet if one
  exists; `AuthManager.reconcileActiveSession()` re-derives it from
  server truth (`GET /v1/sessions/active`) on every sign-in, closing the gap
  where a *different* login on the same device would otherwise strand an
  active session with no way back in.
- Live Activity (Lock Screen / Dynamic Island) has **no direct Android
  analogue** — closest equivalents are an ongoing `Notification` with
  progress + a `RemoteViews`, live updates via FCM data messages, or (fresher
  API) Android 16 "Live Updates" progress-centric notifications, gated by API
  level. Scope this explicitly as a Phase 4 stretch item, not a blocking
  requirement — the REST/WS-driven in-app UI works completely without it, and
  the iOS code treats it as best-effort/optional for the exact same reason.

### History / receipts / session proof (`Features/History/`)
- `HistoryView`: past sessions, row disabled unless the status is one of the
  7 terminal states; captured/partially-captured rows open the invoice
  (`ReceiptView`), every other terminal outcome opens `SessionProofView`
  directly (no invoice exists for a session nothing was captured on).
- `ReceiptView` retries the invoice lookup up to 5×/1.5s apart (settlement
  writes the invoice row a moment *after* flipping the intent to
  `captured` — a real race, not a hypothetical one) before showing a
  "still being generated" state.
- `SessionProofView`: a **backend-curated** (never raw `payment_audit_log`)
  chronological timeline, available for every terminal outcome including
  non-captured ones, so a driver can see *why* nothing was charged.

### Wallet (`Features/Wallet/`)
- Add/replace card = fresh `SetupIntent` → Stripe PaymentSheet → read the
  resulting `pm_...` back from the *client secret* (not the sheet result
  itself) → `POST /v1/methods` (add) or `POST /v1/methods/{id}/replace`
  (swap, preserves default flag). **Bug fixed in-repo worth repeating on
  Android:** scope the `PaymentSheet` object itself to a value that's fully
  destroyed between flows (`.sheet(item:)` / a dedicated
  `CardSetupPaymentSheetHost`), not a long-lived modifier recomputing the
  sheet reactively — the latter caused an infinite dismiss/re-present loop
  when an unrelated state change (e.g. the list reloading) handed the SDK a
  fresh `PaymentSheet` mid-presentation.
- A client-only "preferred payment method" toggle (saved card vs. wallet)
  persists across launches (`PaymentPreferenceStore`, `UserDefaults`) and
  seeds — but doesn't lock — the per-session choice on `EstimateView`.

### Vehicles (`Features/Vehicles/`)
- Fully optional, skippable, never gates charging. Used only for a
  same-screen, client-side connector-compatibility *hint*
  (`ConnectorCompatibility.isMismatched`, case-insensitive substring match,
  under-flags on purpose) on `StationDetailView`. AC-only connector types
  (`Type1`/`Type2`) enforced client-side via a fixed picker, matching the
  backend's validation.

### Settings / account (`Features/Settings/`)
- Profile + lifetime stats (session count, spend **broken down per
  currency**, never summed — a real post-global-expansion scenario), change
  password / update email (both require re-entering the current password —
  treated as security-sensitive as the password itself), add/update mobile
  number (same OTP flow as onboarding, second entry point), sign out
  (best-effort server revoke, then unconditional local clear), and
  self-service account deletion (App Store Review Guideline 5.1.1(v) —
  Android has an equivalent Play policy requirement).

## 6. Networking layer (`Core/Networking/`)

- `APIClient`: thin `URLSession` wrapper. Every call goes through one
  `requestRaw` — attaches `Authorization: Bearer`, retries **exactly once**
  on a 401 via `AuthTokenProviding.refreshAccessToken()`, then calls
  `handleSessionExpired()` and surfaces `.unauthorized` if the refresh also
  fails. Every non-2xx is decoded against a stable envelope
  (`{"error":{"code","message","details"}}`) — callers switch on the
  **code**, never the human message.
- Idempotency: every money-mutating call (`authorize`, `stop`, ad-hoc `pay`)
  takes a fresh UUID `Idempotency-Key` header generated **once per user tap**
  (not per retry of that tap).
- `LiveSessionSocket`: raw `URLSessionWebSocketTask` to
  `wss://.../v1/sessions/{id}/live?token=<jwt>` — auth via query param
  (not a header) since the backend is written to support a browser
  `WebSocket` too. A clean/going-away close means "session finished, not an
  error" — must not be retried.
- `PaymentAPI.swift` (an `APIClient` extension) is the exhaustive, typed
  call-site catalog — see `docs/API_CONTRACTS.md` for the wire shapes and
  the "Screen ↔ API map" table in `ios/README.md` for which
  screen calls what.
- DTOs are split: OpenAPI-generated (`Core/Models/Generated/`, regenerated
  from `docs/openapi.json`, **do not hand-edit**) for endpoints with an
  explicit `response_model`, and hand-authored (`Core/Models/APIModels.swift`)
  for endpoints that return a plain, unmodeled `dict` (most `GET` list/
  history endpoints, `SessionStatus` = a raw `payment_intents` row). Every
  DTO decodes **tolerantly** (ignores unknown keys, defaults missing
  optional keys) since the backend intentionally returns some
  internal-only columns.

## 7. Cross-cutting concerns

- **Money:** always integer minor units from the API; `Money.swift` is a
  **display-only** mirror of the backend's ISO-4217 minor-unit table
  (0-decimal JPY-style, 2-decimal default, 3-decimal KWD-style currencies) —
  the app never computes a charge amount itself.
- **Errors:** `APIError` enum (`.api(status,code,message,details) | .unauthorized
  | .decoding | .transport | .invalidResponse`) — UI switches on `.code`.
- **Offline / connectivity:** no explicit offline mode or local cache layer
  anywhere — every screen is "loading / loaded / error, tap to retry". The
  one deliberate resilience feature is `ActiveSessionStore` (resume a
  session pointer across a kill) plus `PushManager.reconcileStaleActivities`
  (reconcile a Live Activity still on-screen from a previous process against
  server truth). A transient network error during session polling surfaces
  as `.failed` but does **not** clear the local resume pointer.
- **Push notifications:** APNs device-token registration
  (`POST/DELETE /v1/devices`) on sign-in, silently best-effort (a denial is
  a fully normal path, never surfaced as an error). Live Activity push-to-
  update tokens are registered per-session
  (`POST /v1/sessions/{id}/live-activity-token`) as early as authorization,
  not after the charger confirms — so the backend can reach it via APNs even
  if the app is later backgrounded/killed.
- **Haptics:** one centralized `HapticManager` (success/warning/error/tap/
  impact/select) — Android's equivalent is `HapticFeedbackConstants`/
  `VibrationEffect`, same "one call per meaningful state transition, none on
  first render" convention should be preserved.
- **Location:** `CLLocationManager` for the nearby-station query
  (when-in-use) plus an *upgrade* to Always authorization purely to support
  one active `CLCircularRegion` geofence at a time (Arrival Mode) — armed
  only when the driver taps "Navigate", not merely views a station; capped
  at one region so it never approaches iOS's monitoring limit. Fails open
  (never blocks charging) on any permission denial or monitoring failure.
- **Design system:** `AppTheme` (`App/Theme/AppTheme.swift`) — a small,
  named-asset-backed color palette (`BrandPrimary`, `BrandSecondary`,
  `AppBackground`, `Surface`, 3 status colors), a 5-step spacing scale
  (4/8/16/24/32), 3 corner radii, a rounded-design type scale, plus
  `PrimaryButtonStyle`/`SecondaryButtonStyle`/`GoogleButtonStyle` button
  styles and one `cardStyle()` view modifier used by nearly every screen.
  Very small and disciplined — worth reproducing exactly, not
  reinterpreting, as the first Android artifact.
- **Animations:** minimal and functional only — a 0.25s ease-in-out on the
  root auth-state switch, 0.15s ease-out button press scale/opacity, no
  custom transitions, no parallax/hero animations anywhere. Android should
  match this restraint (Material motion defaults + `AnimatedContent`/
  `Crossfade` for the root switch), not add polish the reference app itself
  doesn't have.

## 8. Testing (`StevarisTests/`)

10 XCTest files: model decoding (generated + hand-authored, round-trip),
money formatting parity with the backend's Python tests, Keychain store,
`ChargerIdentity` format/parse, `ConnectorCompatibility`, `StationAvailability`,
`StationStartCTA`, `SessionStateMachine`, `LocationManager`'s pure
`effectiveRadiusMeters`, `PushManager`'s hex-encoding. The common thread:
**every pure function/business rule is unit-tested in isolation from
SwiftUI**, and several tests exist specifically to assert parity with a
named backend Python source (money exponents, push content-state shape).
Android should keep the same discipline: pure Kotlin functions/classes for
`Money`, `ChargerIdentity`, `ConnectorCompatibility`, `StationAvailability`,
`StationStartCTA`, `SessionStateMachine`, all unit-testable with zero
Android framework dependencies.

## 9. Explicit non-goals carried over from the iOS scope

- No DC charging, no SOC ring/percentage, no "stop at 80%", no Autocharge/
  Plug & Charge.
- No self-service refund button (support handoff only) — AI/automation and
  consumer surfaces must never trigger captures/refunds directly (workspace
  rule).
- No in-app turn-by-turn (deep-links to Apple/Google Maps only).
- No offline data cache/local DB — every screen re-fetches from the API.
- Single PSP (Stripe) — the backend's `PaymentProvider` interface is
  designed to support a second, market-specific PSP later (e.g. India/UPI),
  but that is explicitly out of scope until a funded market exists.
