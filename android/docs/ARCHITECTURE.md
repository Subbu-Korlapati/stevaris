# Android architecture & technology decisions

Phase 2 deliverable. Each decision states the iOS equivalent it must reach
parity with (see `DISCOVERY.md`), the Android choice, and why — same format
as the iOS plan's own decision log, so both platforms' rationale stays
readable side by side.

## Guiding constraints (non-negotiable, inherited from the workspace rules)

- Talks **only** to `payment-api` — never the Bridge, Kafka, or CPO tables.
- Money is integer minor units end-to-end; the app formats, never computes,
  amounts.
- Every money mutation carries a client-generated idempotency key.
- No PAN/CVV ever stored, logged, or transits app code — Stripe
  tokens/PaymentSheet only, behind one wrapper.
- Webhook/refund/capture logic is entirely server-side; the app never
  attempts a refund/capture itself (there is no such API exposed to it).

## 1. Language & UI toolkit

**Kotlin + Jetpack Compose (Material 3), single-Activity.**

XML/View-based UI was not seriously considered: Compose is Google's
current, actively-developed recommendation, and its declarative,
state-driven model is the closest structural match to SwiftUI (the iOS
codebase leans on this heavily — `@Published` + `switch`-over-enum screen
state translates directly to `StateFlow`/`mutableStateOf` +
`when`-over-sealed-class). Reusing that mental model minimizes the
"translate the intent, not just the syntax" risk called out in the task.

## 2. Architecture pattern

**MVVM with a thin domain/data separation — not full Clean Architecture
with UseCase classes for every action.**

The iOS app itself is plain MVVM with **no** repository or interactor layer
— `PaymentAPI.swift` (an `APIClient` extension) *is* the data layer, called
directly from `@MainActor ... ObservableObject` view models. Matching that
level of layering (rather than importing a heavier pattern iOS doesn't use)
keeps the two codebases' business logic comparable file-for-file, which
matters for a team maintaining both. Concretely:

- **UI layer:** Compose screens, stateless where possible, hoisting state
  to a `ViewModel`.
- **ViewModel layer:** one `androidx.lifecycle.ViewModel` per screen/feature
  (mirrors one `ObservableObject` per screen), exposing a single
  `StateFlow<UiState>` sealed-class/data-class (mirrors `@Published var
  phase: SessionPhase`, `ChargerResolveViewModel.State`, etc.) rather than
  several independent `Boolean`/nullable properties.
  Pure, framework-free business logic (`SessionStateMachine`,
  `ChargerIdentity`, `Money`, `ConnectorCompatibility`, `StationAvailability`,
  `StationStartCTA`) lives in **plain Kotlin objects/classes with zero
  Android imports**, exactly like their iOS counterparts, so they stay
  unit-testable without Robolectric/instrumentation.
- **Data layer:** a small `Repository` per domain area (`AuthRepository`,
  `StationsRepository`, `SessionRepository`, `WalletRepository`, ...) wrapping
  the generated Retrofit API — this is the **one** deliberate deviation from
  the iOS "extension does it all" shape, because Android/Hilt idioms make
  constructor-injected repositories the natural seam for testing (fakes) and
  for the future modularization in §9, at negligible extra ceremony. There
  are still no UseCase/Interactor classes wrapping single repository calls —
  that layer would be pure boilerplate for logic this shallow, matching the
  reasoning the iOS side already applied by skipping it.

## 3. Dependency injection

**Hilt.**

The iOS app's DI is manual (`@EnvironmentObject` + constructor passing of
one shared `APIClient`). Android's ecosystem default for exactly this shape
is Hilt (built on Dagger, first-party Jetpack support, `hiltViewModel()`
integrates directly with Navigation Compose). Koin was considered as a
lighter-weight alternative but Hilt's compile-time graph validation is worth
the extra annotation ceremony for a payments app where a missing binding
should be a build failure, not a runtime crash.

## 4. Navigation

**Navigation Compose, single `NavHost`, one root `when` on auth state.**

Mirrors `RootView`'s single `switch (authManager.state)` exactly: a
top-level `AuthGate` composable observes `AuthRepository.state:
StateFlow<AuthState>` and swaps between the Splash / Onboarding / Identity
verification / Password reset / Main-tabs nav graphs — so, like iOS, there
is exactly **one** place that decides "is the driver signed in", and every
other screen hangs off exactly one of those roots. The 4-tab main shell
(Discover/Activity/Wallet/Settings) is a `Scaffold` + `NavigationBar` with
its own nested `NavHost`, matching `MainTabView`'s `TabView`.

## 5. Networking

**Retrofit + OkHttp + kotlinx.serialization** (not Moshi/Gson).

- The backend's JSON is snake_case; kotlinx.serialization's
  `@SerialName`-per-field + a global `JsonNamingStrategy` gives the same
  explicit, greppable field-by-field mapping `CodingKeys` provides in every
  iOS DTO, and it's the JVM library with the least reflection/codegen
  surprise for a payments codebase.
- **Auth + refresh-on-401 + idempotency**, ported 1:1 from `APIClient.swift`:
  an OkHttp `Authenticator` (not just an `Interceptor`) implements the
  "retry exactly once after a token refresh, then force sign-out" flow —
  `Authenticator.authenticate` is the correct OkHttp seam for a 401 retry
  (an `Interceptor` alone can't cleanly gate "only retry once"); a separate
  request `Interceptor` attaches `Authorization` + a per-call
  `Idempotency-Key` header the same way `APIClient.requestRaw` does.
  Every non-2xx response is parsed against the same
  `{"error":{"code","message","details"}}` envelope into a sealed
  `ApiError`, mirroring `APIError.swift` field-for-field (callers switch on
  `.code`, never the human message).
- **WebSocket:** OkHttp's native `WebSocket` (no extra dependency) for
  `wss://.../v1/sessions/{id}/live?token=...` — same query-param auth as
  iOS, same "clean/going-away close = finished, not an error" contract.
- DTOs mirror `APIModels.swift`/`GeneratedAPIModels.swift` 1:1 (see
  `app/src/main/java/com/stevaris/app/core/network/dto/`), decoded
  tolerantly (`ignoreUnknownKeys = true`, `coerceInputValues = true`, and
  reasonable defaults for fields the backend may omit on an older/cached
  row) for the same reason the Swift `Codable` implementations are
  hand-written rather than derived where the backend response is a raw,
  partially-internal DB row (`SessionStatus`).

## 6. Local storage & security

- **Secrets (access/refresh token pair):** `EncryptedSharedPreferences`
  (AndroidX Security-Crypto, AES-256-GCM, key in the Android Keystore) — the
  direct analogue of `KeychainStore.swift`'s
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` Keychain item: on-device
  only, decryptable after first unlock, never backed up.
  `AndroidManifest.xml`'s `android:allowBackup`/`dataExtractionRules` must
  explicitly exclude this prefs file from Auto Backup, matching Keychain's
  own "does not survive a fresh install" posture for this data.
- **Non-sensitive local state** (`ActiveSessionStore`, `PaymentPreferenceStore`
  equivalents — a resume pointer and a UI preference, never a credential):
  Jetpack **DataStore (Preferences)**, the direct successor to
  `SharedPreferences`/iOS's plain `UserDefaults` usage for the same two
  values.
- **No local database (Room) in the initial build** — the iOS app has zero
  offline cache/local DB anywhere (see `DISCOVERY.md` §7); matching that
  scope means Android doesn't need one either. Flagged as an **optional
  Phase 5+ enhancement** (e.g. caching charging history for instant paint)
  if product wants offline-first history — not built speculatively.
- **Transport security:** TLS via `api.example.com` (same backend
  host as iOS today); a Network Security Config pinning that host and
  disallowing cleartext everywhere else. Certificate pinning is left as a
  follow-up decision (Stripe's own SDK already pins its endpoints; pinning
  our own backend trades security for an ops/rotation cost the iOS side
  hasn't taken on either — stay symmetric until a real threat model calls
  for it).

## 7. Payments

**Stripe Android SDK (`com.stripe:stripe-android`), PaymentSheet, Google Pay
via Stripe's own Google Pay integration** — the direct Android counterpart
of `StripePaymentSheet` + Apple Pay on iOS. Manual-capture PaymentIntents
and SetupIntents are unchanged (that's a backend/Stripe-account setting, not
a per-platform SDK choice) — the Android `StripeService` wrapper reproduces
`Core/Payments/StripeService.swift`'s exact shape: one object owning SDK
configuration, `makePaymentSheet`/`makeSetupPaymentSheet` factory calls, and
`retrieveSetupIntent` to read back the resulting `pm_...` id — kept as the
**only** place `com.stripe.android.*` types are imported outside DI wiring,
mirroring the backend's own `PaymentProvider` boundary and the workspace
rule that Stripe stays behind one adapter.

Same three-way checkout branch as iOS must be preserved exactly (see
`DISCOVERY.md` §5, Session flow): silent charge (saved default card, no
sheet) vs. hosted PaymentSheet because guest/ad-hoc or the driver picked
Google Pay as preferred, vs. hosted PaymentSheet because the backend
returned `requires_action`.

## 8. Maps, location, and QR scanning

- **Maps:** Google Maps Compose
  (`com.google.maps.android:maps-compose`) + `com.google.android.gms:
  play-services-maps` — direct MapKit analogue, same "pins colored by
  `StationAvailability`, tap → station detail" interaction.
- **Location:** Fused Location Provider
  (`com.google.android.gms:play-services-location`) for the nearby-station
  query, `ACCESS_FINE_LOCATION`/`ACCESS_COARSE_LOCATION` at runtime
  (When-In-Use equivalent) with an explicit later upgrade prompt for
  `ACCESS_BACKGROUND_LOCATION` (Always-equivalent) scoped *only* to arming
  one geofence, matching `LocationManager.requestAlwaysPermission`'s
  "only meaningful once foreground location is already granted, never
  treated as an error on denial" posture. **Geofencing:** the Geofencing
  API (`com.google.android.gms:play-services-location`'s
  `GeofencingClient`), one active geofence at a time, armed only on
  "Navigate" tap — same trigger point and same single-region scope as iOS's
  `CLCircularRegion` usage (Android's practical geofence ceiling is 100 per
  app, far above iOS's 20, so the "stay well under the limit" rationale
  carries over even more comfortably).
- **QR scanning:** CameraX (`androidx.camera:camera-camera2/lifecycle/view`)
  + ML Kit Barcode Scanning (`com.google.mlkit:barcode-scanning`) — the
  direct analogue of `AVCaptureMetadataOutput`, including the same
  "debounce repeated detections of the same code, format-check client-side
  before ever calling the API" behavior from `ChargerResolveViewModel`.

## 9. Push notifications & "Live Activity" parity

**Firebase Cloud Messaging (FCM)** for alert-style pushes (session
confirmed/captured/incomplete/hold-expired) — the direct APNs analogue.

**This is a genuine, explicit backend gap, not just a client-side wiring
task** (same spirit as the iOS plan's own §1.3/§1.4 gap analysis): today's
`POST /v1/devices` (`DeviceTokenRequest{device_token, environment}`) and
`app/services/push_service.py` are APNs-only — `environment` means
"sandbox"/"production" *for APNs specifically*. Shipping Android push needs
a small, explicit backend change (e.g. a `platform: "ios" | "android"`
field alongside `environment`, and an FCM sender path in `push_service.py`
next to the existing APNs one) **before** Android push notifications can go
live — this is called out as a Phase 3/4 backend task in `ROADMAP.md`, not
silently assumed.

**"Live Activity" (Lock Screen/Dynamic Island) has no exact Android
analogue** — closest options, cheapest first:
1. An ongoing, high-priority `Notification` (progress-style, updated via
   local state while the app process is alive) — covers the common
   "app open or recently backgrounded" case with no new backend work.
2. FCM **data messages** (not notification messages) triggering an update
   to that same ongoing notification while backgrounded — needs the
   backend push-sender work above regardless, so this is a natural
   same-phase follow-on once it exists.
3. Android 16's progress-centric "Live Updates" notification style, if the
   deployment `minSdk`/target device mix makes it viable by the time this
   is built.
Recommendation: ship (1) as part of the session-flow feature phase (no
blocking dependency), track (2)/(3) as an explicit Phase 4 stretch item
once the FCM backend path exists — never block the core charging flow on
this, matching how the iOS code itself treats Live Activity as best-effort.

## 10. Testing

- **Unit tests:** JUnit4 (Android's default, best first-party tooling
  support) + **Turbine** for `Flow`/`StateFlow` assertions + **MockK** for
  Kotlin-idiomatic mocking. Every pure business-rule class from
  `DISCOVERY.md` §8 (`SessionStateMachine`, `Money`, `ChargerIdentity`,
  `ConnectorCompatibility`, `StationAvailability`, `StationStartCTA`) gets a
  1:1 ported test file with the same cases as its `StevarisTests` Swift
  counterpart — this is the cheapest, highest-confidence parity check
  available and should be treated as close to a spec as the app has.
- **Repository/ViewModel tests:** fake `ApiService`/`Repository`
  implementations (no live network), `kotlinx-coroutines-test`'s
  `runTest`/`TestDispatcher`.
- **UI tests:** Compose UI testing (`androidx.compose.ui.test`) for
  critical flows (login, start-session happy path) + Espresso only where a
  Compose test can't reach (e.g. system permission dialogs).
- **Static analysis:** ktlint/Detekt in CI, mirroring SwiftLint's role on
  the iOS side (not present in-repo yet as of this writing, but recommended
  alongside this Android build for both platforms).

## 11. Build & modularization strategy

**Start single-module (`:app`), package-by-feature, with clear internal
boundaries (`core.*` vs `features.*`) that make future extraction into
Gradle modules mechanical rather than a redesign.**

Rationale: the iOS project itself is a **single Xcode target** (`Stevaris`)
with folders, not several local Swift Packages — `StevarisWidgets` is the
only second target, and it exists because WidgetKit *requires* a separate
extension target, not for architectural layering. Matching that scope for
the initial Android build avoids introducing multi-module Gradle
complexity (inter-module `api`/`implementation` boundaries, version catalog
plumbing across modules) that can't be verified end-to-end in this
authoring environment (no Android SDK/Gradle available — see the top-level
README's "Building" section) and that the reference app doesn't itself
need yet.

**Planned extraction (do this once the app outgrows one module, not
before):**
```
:core:common        Money, ChargerIdentity, ConnectorCompatibility, StationAvailability, StationStartCTA — zero Android deps, fastest to unit test
:core:network        ApiService, DTOs, auth interceptor/authenticator, ApiError
:core:auth           AuthRepository, TokenStore, AuthState
:core:designsystem   Theme, reusable Compose components
:core:datastore      ActiveSessionStore/PaymentPreferenceStore-equivalent
:feature:onboarding, :feature:discovery, :feature:session, :feature:wallet,
:feature:history, :feature:settings, :feature:vehicles
:app                 DI wiring, NavHost, Application/Activity
```
The current package layout (`com.stevaris.app.core.*`,
`com.stevaris.app.features.*`) already matches this split 1:1 so the move
is a mechanical "promote package to module" exercise later, matching how
the iOS `Core/`/`Features/` folder split would map onto local Swift
Packages if that repo ever needed the same move.

## 12. Version baseline

Pinned in `gradle/libs.versions.toml`. Kotlin 2.x / AGP 8.7+ / Compose BOM
2024.xx-series / Hilt 2.5x / Retrofit 2.11 / OkHttp 4.12 /
kotlinx.serialization 1.7 / kotlinx.coroutines 1.9 / Navigation Compose 2.8 /
androidx.security-crypto 1.1 / androidx.datastore 1.1 / Stripe Android 20.x /
Google Maps Compose 4.x / CameraX 1.4 / ML Kit barcode-scanning 17.x.
**Written without network/Gradle access to verify against the very latest
patch releases** (mirrors the iOS `project.yml`'s own honest framing) — bump
these via the version catalog as a first "does the toolchain still resolve"
step before writing any new feature code, and check each major library's
current stable line at that time rather than trusting the specific patch
numbers pinned here indefinitely.

## Summary decision table

| Concern | iOS | Android |
|---|---|---|
| UI | SwiftUI | Jetpack Compose (Material 3) |
| Pattern | MVVM, no repository layer | MVVM + thin repository layer |
| DI | Manual (`@EnvironmentObject`) | Hilt |
| Navigation | `NavigationStack` + one root `switch` | Navigation Compose + one root `when` |
| Networking | `URLSession` + typed `APIClient` extension | Retrofit + OkHttp + kotlinx.serialization |
| Realtime | `URLSessionWebSocketTask` | OkHttp `WebSocket` |
| Secrets | Keychain | EncryptedSharedPreferences (Keystore-backed) |
| Prefs | `UserDefaults` | DataStore (Preferences) |
| Local DB | none | none (Room deferred, optional) |
| Payments | Stripe iOS SDK, PaymentSheet, Apple Pay | Stripe Android SDK, PaymentSheet, Google Pay |
| Maps | MapKit | Google Maps Compose |
| Location | CoreLocation + `CLCircularRegion` | Fused Location Provider + Geofencing API |
| QR | AVFoundation | CameraX + ML Kit Barcode Scanning |
| Push | APNs + Live Activity | FCM (+ backend gap, see §9) + ongoing-notification fallback |
| Testing | XCTest | JUnit4 + Turbine + MockK + Compose UI test |
| Modularization | Single target + folders | Single module + packages now, planned module split later |
