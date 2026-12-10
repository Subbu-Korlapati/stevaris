# Stevaris — Native iOS Consumer App

**Status:** Scaffolded (SwiftUI/MVVM project source + generated/hand-authored
API models + auth/discovery/session/wallet/history/settings screens wired to
`payment-api`). Authored in a Linux agent environment with no Xcode available
to build/verify — see "Building" below for the one-time macOS setup and what
to double-check on first open. The Android app is the sibling
[`android`](../android) project.

> Stevaris is the consumer app for **discover → pay → charge → receipt**.
> It talks only to its payment API.

---

## 1. Tech stack

| Concern | Choice |
|---|---|
| Language / UI | Swift 5.9+, **SwiftUI** (iOS 17+), MVVM |
| Concurrency | `async/await` |
| Networking | `URLSession` + a typed `APIClient` (models generated from OpenAPI + hand-authored DTOs for untyped endpoints) |
| Realtime | `URLSessionWebSocketTask` for live session monitoring |
| Maps / discovery | **MapKit** (`Map(coordinateRegion:)` — the iOS16-compatible API; revisit once deployment target moves to 17+), CoreLocation |
| QR scanning | `AVFoundation`/`AVCaptureMetadataOutput` (`Core/Scanning/QRScannerView.swift`) — chosen over VisionKit's `DataScannerViewController` to stay at the iOS 16 deployment target without per-device availability checks |
| Payments | **Stripe iOS SDK** (`StripePaymentSheet` and `StripeApplePay` via SPM) — PaymentSheet for cards, PassKit / `STPApplePayContext` for Apple Pay |
| Secure storage | Keychain (tokens) via `Security.framework` |
| DI / state | `@EnvironmentObject` (`AuthManager`, `LocationManager`) + protocol-based services (`AuthTokenProviding`, `PaymentSheetProviding`) |
| Project generation | [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml` — no committed `.xcodeproj` |

---

## 2. Module / folder layout (as built)

```
ios/
  project.yml              XcodeGen spec (targets, deployment target, SPM deps, schemes)
  Scripts/
    generate_openapi_models.py   Regenerates Core/Models/Generated/ from ../../docs/openapi.json
  Stevaris/
    App/                    App entry (StevarisApp), RootView (auth-state router), MainTabView, Theme/
    Core/
      Networking/           APIClient (JWT + auto-refresh + idempotency), PaymentAPI (typed endpoint calls),
                             LiveSessionSocket (WS), APIError
      Auth/                 AuthManager (AuthState machine), KeychainStore
      Payments/             StripeService (PaymentSheet wrapper)
      Location/             LocationManager (CoreLocation)
      Scanning/             QRScannerView (AVFoundation QR capture)
      Push/                 PushManager (APNs device registration + Live Activity lifecycle), AppDelegate
      Models/
        Generated/          GeneratedAPIModels.swift — DO NOT hand-edit; re-run the script below
        APIModels.swift     Hand-authored DTOs for endpoints without an explicit response_model
    Features/
      Onboarding/           Welcome, Login, Register, EmailVerificationPending, ForgotPassword
      Discovery/            DiscoverMapView, DiscoverViewModel, StationDetailView,
                            ArrivalModeView (photos/amenities/hours/Confidence Score)
      Scan/                 ScanChargerView (camera + manual entry -> resolve -> station detail)
      Session/              SessionViewModel (state machine), EstimateView, ActiveSessionView,
                            ReceiptView
      Vehicles/             VehiclesView, VehicleFormView (optional connector-compatibility profile)
      History/              HistoryView (charging history), SessionProofView (curated
                            payment_audit_log timeline for every terminal outcome)
      Wallet/                WalletView (saved payment methods)
      Settings/             SettingsView (profile, sign out)
    Shared/                 AppConfig (per-scheme API base URL + APNs environment), Money (ISO-4217
                            minor-unit formatting), ChargerIdentity (client-side format check + QR
                            payload parsing), ConnectorCompatibility, LiveActivityAttributes (shared
                            with StevarisWidgets -- see below)
    Resources/              Assets.xcassets (AppIcon, brand/status colors), Stevaris.entitlements
  StevarisWidgets/          WidgetKit extension: ChargingLiveActivity (Lock Screen + Dynamic Island),
                            StevarisWidgetsBundle. Embedded into Stevaris.app; shares
                            LiveActivityAttributes.swift/Money.swift with the app target (see
                            project.yml) rather than a third shared-framework target, since that's
                            the only overlap.
  StevarisTests/
    ModelDecodingTests.swift     Codable round-trip tests for generated + hand-authored models
    MoneyFormattingTests.swift   Mirrors tests/test_money.py's currency-exponent cases
    PushManagerTests.swift       Device-token hex encoding + ChargingActivityAttributes.ContentState
                                  Codable parity with app/services/push_service.py's payloads
```

`Features/Session/SessionViewModel.swift` implements a first cut of the
client-side session state machine from the plan's §4 (estimating → reviewing
→ authorizing → requires-payment-confirmation → active → stopping →
finished/failed). `ios-state-machine` (a separate plan item) will expand this
to cover every terminal/edge case in the plan's failure-state table (card
declined, charger starts but app delayed, wrong stall, stop pending, etc.).

---

## 3. Screen ↔ API map (see `../../docs/API_CONTRACTS.md` and `PaymentAPI.swift`)

| Screen | API |
|---|---|
| Register / Login / Sign in with Apple / Resend verification / Forgot password | `POST /v1/mobile/auth/register` · `/login` · `/apple` · `/refresh` · `/resend-verification` · `/forgot-password` · `GET /v1/mobile/auth/me` (Stevaris-exclusive namespace -- see `app/api/routes_mobile_auth.py`) |
| Change password / Update email / Log out (Settings) | `POST /v1/mobile/auth/change-password` · `/update-email` · `/logout` |
| Update/add mobile number (Settings, already-verified account) | `POST /v1/mobile/auth/otp/mobile/send` · `/verify` (same endpoints as onboarding) |
| Delete account (Settings) | `DELETE /v1/mobile/auth/account` |
| Map / nearby | `GET /v1/stations?lat&lng&radius_km` |
| Station detail | `GET /v1/stations/{cp}` |
| Arrival info (photos/amenities/hours/Confidence Score) | same `GET /v1/stations/{cp}` response, no extra call -- `ArrivalModeView` reads the fields `StationDetailView` already fetched |
| QR scan / manual charger entry | resolves via `GET /v1/stations/{cp}` (client-format-checked first, see `ChargerIdentity`) then station detail |
| Estimate | `POST /v1/estimate` |
| Start (pay), registered | `POST /v1/sessions/authorize` → Stripe PaymentSheet with `client_secret` |
| Start (pay), guest/ad-hoc | `GET /v1/adhoc/{cp}/{connector}` (quote) → `POST /v1/adhoc/{cp}/{connector}/pay` (may return `requires_action` + `client_secret`) → `GET /v1/adhoc/sessions/{intent_id}` (poll) |
| Live monitor | `WS /v1/sessions/{id}/live` |
| Stop | `POST /v1/sessions/{id}/stop` |
| Charging history | `GET /v1/history/charging` |
| Payment history | `GET /v1/history/payments` |
| Receipt / invoice | `GET /v1/invoices` · `/{id}/pdf` |
| Session proof (Activity -> any terminal session, or "How this was calculated" from a receipt) | `GET /v1/sessions/{id}/proof` |
| Wallet | `POST /v1/methods/setup-intent` · `GET/POST/DELETE /v1/methods` |
| Vehicles (Settings -> "My vehicles") | `GET/POST/PATCH/DELETE /v1/vehicles` |
| Profile | `GET/PATCH /v1/mobile/profile` (Stevaris-exclusive -- `PATCH` deliberately has no `phone` field, see `app/api/routes_mobile_profile.py`) |
| Push device registration (on sign-in) / Live Activity token (per session) | `POST/DELETE /v1/devices` · `POST /v1/sessions/{id}/live-activity-token` |

---

## 4. Building (macOS + Xcode required)

This scaffold was written and reviewed without access to Xcode/a Swift
compiler, so **the first build after checkout is the real verification step**
— double-check it before relying on this scaffold further.

```bash
brew install xcodegen
cd ios
xcodegen generate
open Stevaris.xcodeproj
```

Re-run `xcodegen generate` after editing `project.yml` or adding/removing
source files.

`Stevaris/Shared/AppConfig.swift` ships a placeholder Stripe publishable
key (`pk_test_REPLACE_ME`). Replace it with your own key before taking
payments. Apple Pay uses
merchant ID `merchant.com.stevaris.app` (`Stevaris.entitlements` and
`ApplePaySupport`). The system sheet is offered when
`PKPaymentAuthorizationController.canMakePayments()` is true, including on
a device with no card in Wallet yet. Do not gate it on
`StripeAPI.deviceSupportsApplePay()`: that stays false until a supported
card is already in Wallet, which is what hid Apple Pay from App Review.
The merchant ID still has to be on the App ID, in the distribution
profile, and registered on the live Stripe account (Dashboard → iOS
certificate settings, CSR from Stripe) before a confirmation can succeed.

### Regenerating API models

After any backend schema change:

```bash
# From the repository root, with docs/openapi.json in place:
python3 ios/Scripts/generate_openapi_models.py
```

This rewrites `Core/Models/Generated/GeneratedAPIModels.swift` only. Endpoints
whose backend route has no explicit `response_model` (most `GET` list/history
endpoints) are **not** covered by the generator — their DTOs live in
`Core/Models/APIModels.swift` and must be updated by hand if the backend shape
changes; each type there documents its backend source of truth in a comment.

### Troubleshooting: "fixed it, rebuilt, same error/crash"

This project's source of truth (`project.yml` + `Stevaris/**`) lives wherever
this scaffold was authored/edited, not necessarily on the machine running
Xcode -- if you're copying/downloading the folder over to a separate macOS
box rather than editing in place, there are three independent places a stale
copy can hide, and clearing only one of them looks like "the fix didn't
work":

1. **Stale source files.** Re-copy the *entire* `ios` folder, not
   just the file(s) you think changed.
2. **Stale `.xcodeproj`.** Xcode only ever reads the generated
   `Stevaris.xcodeproj`, never `project.yml` directly -- "Clean Build Folder"
   does **not** regenerate it. After any `project.yml` edit (or if unsure),
   re-run `xcodegen generate` and let Xcode reload the project (it'll prompt,
   or just close/reopen it) before rebuilding.
3. **Stale installed app on the Simulator/device.** The least obvious one --
   even a truly fresh build can end up not replacing what's already
   installed under the same bundle ID if DerivedData was in a half-cleaned
   state. If (1) and (2) are both confirmed fresh and the exact same
   error/crash still reproduces, explicitly remove the app first: long-press
   the icon in Simulator → Remove App → Delete App (or
   `xcrun simctl uninstall booted com.stevaris.app`), *then* rebuild and run.

To verify what's actually in a *built* artifact rather than guessing from
source, inspect the real bundle directly:

```bash
find ~/Library/Developer/Xcode/DerivedData -iname "Stevaris.app" -path "*iphonesimulator*"
plutil -p "<path from above>/Info.plist"   # confirm a specific key made it in
```

This is exactly how the `NSCameraUsageDescription`-missing crash (despite the
key being correctly declared in source every time) turned out to be a stale
build/install, not a source bug -- see `Stevaris/Info.plist`'s header comment
for why that key now lives in a physical, checked-in plist file instead of
`GENERATE_INFOPLIST_FILE` + `INFOPLIST_KEY_*` build-setting synthesis (the
synthesized version is invisible/unverifiable short of this exact `plutil`
dance, which made a stale build indistinguishable from a real regression).

---

## 5. Key flows

1. **Onboarding:** register/login → tokens in Keychain → optional
   email-verification gate (`REQUIRE_EMAIL_VERIFICATION`) → optional add card
   (SetupIntent). Apple Pay is the PassKit button on Wallet and on the
   charger screen, including when Wallet has no card yet.
2. **Discover → navigate:** location permission → map of nearby stations with
   live status → tap → detail.
3. **Charge (registered):** station detail → estimate → authorize (hold
   placed synchronously, since a saved card/customer is off-session-capable)
   → live session (WS) → stop → receipt.
4. **Charge (guest/ad-hoc):** station detail → estimate → pay → if the hold
   isn't immediately capturable, confirm the returned `client_secret` via
   Stripe's hosted payment element → session starts asynchronously off the
   `payment_intent.amount_capturable_updated` webhook → poll
   `GET /v1/adhoc/sessions/{intent_id}` → live session → stop → receipt.

---

## 6. Non-functional

- **Security:** no card data in-app (Stripe SDK only); tokens in Keychain;
  `APIClient` never logs request/response bodies.
- **Resilience:** token auto-refresh on 401 (`AuthTokenProviding`);
  idempotency keys on authorize/stop mutations; `LiveSessionSocket`
  distinguishes a server-initiated clean close from a real transport error.
- **Multi-currency readiness:** `Shared/Money.swift` mirrors
  `app/domain/money.py`'s ISO-4217 minor-unit table (zero-decimal like JPY,
  three-decimal like KWD) rather than assuming cents everywhere.
- **Accessibility & i18n:** system fonts via `AppTheme.Typography` (Dynamic
  Type-compatible); locale-aware currency formatting in `Money.format`.
- **Config:** `Shared/AppConfig.swift` selects the API base URL per scheme
  via `SWIFT_ACTIVE_COMPILATION_CONDITIONS` in `project.yml`. This copy
  points every scheme at `https://api.example.com`. Replace that host
  with your own API before shipping a build.

---

## 7. Known gaps / next plan items

Tracked in the product plan:
full Stripe PaymentSheet/Apple Pay wiring in `EstimateView`'s
`PaymentConfirmationView` placeholder + starting-sequence UI
(`ios-session-flow`), the complete state machine + failure screens
(`ios-state-machine`), and vehicle profiles (`vehicle-profiles`) are done.

`vehicle-profiles`: new `payment.customer_vehicles` table
(`migrations/0012_customer_vehicles.sql`) + `app/services/vehicle_service.py`
+ `POST/GET/PATCH/DELETE /v1/vehicles` (`app/api/routes_vehicles.py`), owned
entirely by `the API project` (not CPO's `public` schema) since this is
customer-profile guidance data, never read by the money/OCPP path. iOS:
`Features/Vehicles/VehiclesView.swift` (list/add/delete/set-default) +
`VehicleFormView.swift` (add/edit, AC-only `Type1`/`Type2` picker mirroring
the backend's validation), reachable from Settings -> "My vehicles". Entirely
optional/skippable -- an empty vehicle list is a fully normal state, nothing
in the authorize/charge path reads it. `StationDetailView` uses the caller's
default vehicle (if any) for a best-effort, non-blocking connector-mismatch
hint; a failed/unauthenticated fetch there is swallowed silently rather than
surfaced as an error, since this is guidance, not a gate.

`ios-auth` (register/login/Sign in with Apple/refresh/forgot-password/
Keychain/account deletion) is done end-to-end against real `payment-api`
routes, including new backend endpoints added alongside it:
`POST /v1/auth/apple` (GoTrue `id_token` grant), `POST /v1/auth/forgot-password`
(GoTrue `/recover`), and `DELETE /v1/auth/account`
(`app/services/account_service.py`: detach saved cards -> anonymize
`payment_customers` PII -> delete the Supabase auth user).

`ios-discovery` (map, station detail, QR scan + manual entry) is also done:
`Core/Scanning/QRScannerView.swift` is a real `AVCaptureSession`-backed
scanner (permission-gated, with a manual-entry fallback and a `mailto:`
"report this code" handoff for a damaged/unreadable QR -- no support-
ticketing backend exists yet, see the plan's §5 open decisions);
`StationDetailView` adds a tariff breakdown (fixed the price-per-kWh display
to go through `Money.minorUnits(fromMajor:)` instead of a hardcoded `*100`,
which would have shown the wrong amount for a non-2-decimal currency) and a
"Navigate" button that deep-links to Apple Maps.

Remaining polish for a later pass: a nicer post-Apple-sign-in loading state,
richer password-strength UX on `RegisterView`, and station-list filters
(connector type / available-only) -- `catalog-enrichment` (below) landed the
richer catalog fields; the filter UI itself is still a later pass.

`push-notifications` (Phase 2) is done end-to-end: backend
(`migrations/0013_push_notifications.sql`, `app/adapters/apns_client.py`,
`app/services/push_service.py`, `POST/DELETE /v1/devices`,
`POST /v1/sessions/{id}/live-activity-token`) was implemented and deployed
first (see the backend's own test suite); this app-side half wires it up:

- `Core/Push/AppDelegate.swift` + `Core/Push/PushManager.swift` --
  `@UIApplicationDelegateAdaptor` relays the two APNs registration
  callbacks UIKit still requires into `PushManager`, which posts the device
  token to `POST /v1/devices` on every sign-in (`StevarisApp`'s
  `.onChange(of: authManager.state)`). A denied notification permission is
  a fully normal, silent outcome everywhere -- this is convenience
  (charging-confirmed/captured/incomplete alerts), never a gate on
  charging.
- Live Activities: `SessionViewModel.beginPolling` starts a
  `ChargingActivityAttributes` Activity (`PushManager.startActivity`) as
  soon as a hold is placed -- i.e. before the charger has even confirmed
  the handshake -- so its push-to-update token reaches
  `POST /v1/sessions/{id}/live-activity-token` well before
  `push_service.notify_charging_confirmed` needs it. Once registered, the
  backend pushes every update (charging -> paused/resumed -> a terminal
  state) directly via APNs; the app itself never calls `Activity.update`.
  `PushManager.endActivity()` runs when polling resolves a terminal state,
  as a same-process-foreground optimization only -- the backend's own
  `event: "end"` push (with a 5-minute dismissal date) is what actually
  finalizes the Lock Screen / Dynamic Island content when the app is
  backgrounded or killed, so ending it locally too is never the only path
  to a correct end state.
- `StevarisWidgets/` is a new WidgetKit extension target (`project.yml`)
  purely for the Live Activity UI (`ChargingLiveActivity.swift`: Lock
  Screen + Dynamic Island compact/expanded/minimal presentations) -- no
  network calls of its own, it only renders whatever content state
  `PushManager` (initial) or the backend (subsequent pushes) supplied.
  Bumped the deployment target to iOS 16.1 (from 16.0) since ActivityKit
  doesn't exist before that. Later bumped again to iOS 17.0 (see below) --
  ActivityKit's `request(attributes:content:pushType:)`/`end(_:dismissalPolicy:)`
  (vs. the `contentState`/`using:` overloads deprecated in 16.2) only needed
  16.2, so nothing here required the 17.0 move specifically, but it no
  longer needs a fallback path either now that the floor is past both.
- Deployment target raised 16.1 -> 17.0 to clear the remaining Xcode
  deprecation warnings without dual-implementation `#available` branches:
  `DiscoverMapView` now uses the `MapContentBuilder`-based `Map(position:)`
  + `Annotation` API (old `Map(coordinateRegion:...)`/`MapAnnotation` were
  iOS 17-deprecated); `Shared/ViewCompat.swift` adds `onChangeCompat` as a
  thin wrapper over the two-parameter `onChange(of:)` (also iOS 17) so call
  sites keep the old single-`newValue`-parameter feel.
  `StationDetailView.openInMaps` still branches on `#available(iOS 26, *)`
  though -- `MKMapItem(location:address:)` (replacing the now-deprecated
  `MKPlacemark`/`init(placemark:)`) needs iOS 26 specifically, well past
  17.0, so that fallback stays live for the foreseeable future.
  `Core/Models/Generated/GeneratedAPIModels.swift`'s `JSONValue` also
  needed an explicitly hand-written (rather than compiler-derived)
  `nonisolated static func ==` -- the derived `Equatable` conformance for
  this particular recursive enum kept inheriting MainActor isolation from
  the target's default-actor-isolation setting despite the type itself
  being `nonisolated`, which is a hard Swift 6 language mode error, not
  just a warning; mirrored in `Scripts/generate_openapi_models.py` so
  regeneration doesn't regress it.
- Deliberately NOT wired: unregistering the device token on a plain
  (non-account-deletion) logout. The backend upserts `device_tokens` keyed
  on the token itself, so the very next sign-in on that device (by the
  same or a different user) immediately re-homes it -- the only gap is a
  previous user's device silently receiving no further alerts is not
  guaranteed *instantly* on logout, which is a low-severity, accepted
  trade-off versus adding a token-bypassing raw request purely to close a
  race between "clear the access token" and "send one more authenticated
  request." Account deletion has no such gap:
  `account_service.delete_account` explicitly purges every device token
  server-side.

`catalog-enrichment` (Phase 2, "Arrival Mode") is done end-to-end: backend
(`migrations/0014_charger_catalog_enrichment.sql` adds
`photo_urls`/`amenities`/`opening_hours`/`access_notes` -- operator-managed,
via the existing `POST/PATCH /v1/ops/chargers/{cp}/catalog`
`CatalogUpsertRequest` -- plus `confidence_score`/`confidence_sample_size`,
which are SYSTEM-computed by the new
`app/services/catalog_confidence_service.py` and written by
`app/workers/reconciliation.py`'s existing sweep loop on an independent
`CATALOG_CONFIDENCE_RECOMPUTE_MINUTES` throttle -- no new worker/consumer was
added). `GET /v1/stations` and `GET /v1/stations/{cp}` both expose the new
fields via `routes_discovery.py::_station()`; an unenriched charger renders
empty arrays/nulls, never an error. iOS:

- `Core/Models/APIModels.swift`'s `Station` gained `photoUrls`/`amenities`/
  `openingHours`/`accessNotes`/`confidenceScore`/`confidenceSampleSize` (plus
  a new `OpeningHours` type), with a hand-written `Codable` init so older/
  cached responses missing these keys still decode cleanly to empty/nil
  rather than throwing.
- `Features/Discovery/ArrivalModeView.swift` is the new photo-forward screen:
  a page-style photo carousel, a Confidence Score badge (color-coded;
  "not enough data yet" -- neutral, not a low score -- below
  `catalog_confidence_min_sample`), an amenity chip grid (fixed icon mapping
  for `AmenityTag`'s vocabulary), a weekly opening-hours list or "Open 24/7",
  and free-text access notes.
- `StationDetailView` pushes to it via a new "Arrival info" card (thumbnail +
  Confidence Score teaser), shown only when an operator has entered at least
  one richness field -- kept as a separate push rather than inlined so the
  detail screen stays focused on "can I charge here, and how much."

Confidence Score is deliberately never exposed as writable anywhere in the
app or the operator API -- it is a pure signal derived from
`payment_intents` outcomes, same read-only/system-fed pattern already used
for `live_status`.

`session-proof` (Phase 2) is done end-to-end. `payment.payment_audit_log` is
an internal, append-only ledger -- several rows carry `metadata` that must
never reach a client (worst case: `app/workers/admin.py`'s blanket
per-webhook audit stores the *entire* raw Stripe event as `metadata`). The
new `app/services/session_proof_service.py` is the one place allowed to
read that table for consumer display, and it does so through a strict,
hand-curated action allow-list (`authorize`, `bind`/`legacy_fallback_bind`,
`capture`, `void`, `incomplete`, `refund`, `requires_action`,
`hold_failed`/`hold_canceled`) -- anything not on that list (raw webhook
echoes, `correlation_expired`, etc.) is silently dropped from the timeline
rather than risk leaking an internal field. `GET /v1/sessions/{id}/proof`
(`app/api/routes_sessions.py`, ownership-checked the same way `stop_session`
is) returns that curated timeline plus a small summary (status, amounts).
iOS: `Features/History/SessionProofView.swift` renders it as a vertical
timeline (icon + label + plain-language description + amount + timestamp
per entry). Reachable from three places, since a "why" matters most exactly
when there's no invoice to explain it:

- `HistoryView`: every terminal session row is tappable (previously only
  captured/partially-captured ones were) -- captured ones open `ReceiptView`
  as before, every other terminal outcome (canceled/expired/incomplete/
  failed/refunded, none of which have an invoice) opens `SessionProofView`
  directly.
- `ReceiptView` gained a secondary "How this was calculated" link to the
  same view, as a companion to the net/tax/gross breakdown.
- `ActiveSessionView`'s terminal-state summary: `SessionStateMachine`'s
  `.canceled` and `.failed` outcomes now resolve to a new `Action.viewProof`
  (previously `nil`/no action) so a driver sees this immediately when a
  session ends, not only later from history.

`global-expansion-pilot` (Phase 3) is done: `app/domain/markets.py`'s
`Market` registry existed since Phase 2 but had a real bug hiding behind it
-- `authorize_session` (`app/services/authorization_service.py`) always
called `settings.market()` with **no country**, which resolves to the
single process-wide `DEFAULT_MARKET_COUNTRY` ("IE") regardless of which
charger/market the session was actually for. Adding a second market to the
registry alone would not have activated anything; every session would still
have silently resolved IE's PSP preference. The fix: resolve the market from
`tariff.tax_rate.country` -- a tariff is already tagged with the tax
jurisdiction it was configured under, so it's the correct existing signal
for "which market is this charger in," with zero new schema needed. A tariff
with no explicit `tax_rate` still defaults to `country="IE"`
(`TaxRate`'s own dataclass default), so every existing tariff/market
resolves exactly as before this change.

With that wired correctly, two markets were promoted from `live=False` to
launched:

- **FR** (second EUR market): proves the abstraction end-to-end on VAT rate
  / peak window / timezone while holding currency and PSP constant, before
  touching either.
- **GB** (second currency, GBP): proves `money.py`'s ISO-4217 generalization
  (2-decimal default, ISO `minor_unit_exponent`) actually holds for a real
  non-EUR currency, still on the same Stripe PSP.

`migrations/0015_market_pilot_tax_rates.sql` seeds `payment.tax_rates` for
both (mirroring `0002_seed_tariffs.sql`'s IE seed) so an operator can create
a tariff for a real FR/GB charger via `tax_rate_id` without another backend
change -- no fictitious tariff/charger rows were seeded, since there are no
real FR/GB chargers in the catalog yet. Both use each country's standard VAT
rate as a conservative placeholder; confirm the applicable EV-charging-
specific rate with local tax counsel before any real commercial tariff goes
live under either country (noted directly in the migration and in
`Market.notes`).

**India/UPI stays `live=False`, deliberately.** Per the plan
("... before evaluating a second PSP for India/UPI"), this phase produced an
evaluation, not an integration:
[`docs/india_upi_psp_evaluation.md`](../../docs/india_upi_psp_evaluation.md)
compares Razorpay/Cashfree/PhonePe PG against this platform's
`PaymentProvider` requirements and concludes the real blocker is a product
question (UPI has no scheme-level hold/manual-capture primitive, so
"authorize an estimate, capture the true metered amount" needs its own
design pass) rather than vendor selection -- building a second PSP adapter
is explicitly out of scope for AI-driven work per this repo's payment
guardrails (`.cursor/rules/payment-architecture.mdc`) regardless.

Also fixed as a direct consequence of GB going live: `customer_stats`
(`app/repositories/payment_intents.py`, surfaced at `GET /v1/profile` and
the ops `GET /v1/ops/users/{id}`) previously summed `amount_captured` across
*every* currency into one `total_spend_cents` number -- harmless while only
EUR existed, silently wrong the moment a customer has both EUR and GBP
captures. It now returns `total_spend_by_currency` (a `{currency: cents}`
dict); iOS's `ProfileStats`/`SettingsView` render one "Total spend" line per
currency the customer has actually spent in, only qualifying the label with
the currency code when there's more than one.

Not done in this phase, called out explicitly rather than silently skipped:
a `GET /v1/markets` (or similar) endpoint for the app to discover which
markets/currencies/payment methods are live -- today the app only ever
learns a session's currency from the tariff/payment-intent response it
already gets back, which is sufficient for FR/GB (both `card`/`apple_pay`
via Stripe, same as IE) but will not be once a market needs a genuinely
different payment-method picker (e.g. India/UPI's eventual `upi` method in
`Market.supported_payment_methods`) -- a reasonable trigger for that future
phase to add such an endpoint rather than something FR/GB needed.
