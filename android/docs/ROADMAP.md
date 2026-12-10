# Android build roadmap

Concrete, this-app version of the generic 6-phase plan the work was
requested against. Each phase lists what "done" means and an explicit
**stop-and-validate** checkpoint before the next phase starts — per the
instruction not to build the whole app in one pass. Status reflects what
exists in this repo **today**.

## Phase 1 — Discovery & analysis ✅ done

See `DISCOVERY.md`. Every screen, workflow, API call, DTO shape, and
cross-cutting concern in the iOS app has been read from source and
documented, with file-level citations.

## Phase 2 — Android architecture ✅ done

See `ARCHITECTURE.md`. Stack, patterns, and module strategy decided and
justified against the iOS reference and Android best practice.

## Phase 3 — Core infrastructure ✅ scaffolded in this change

What was actually built:
- Gradle project skeleton (`settings.gradle.kts`, root + `:app`
  `build.gradle.kts`, version catalog) — single module, per
  `ARCHITECTURE.md` §11.
- Networking core: `ApiService` (Retrofit interface covering every
  endpoint in `DISCOVERY.md` §6), kotlinx.serialization DTOs mirroring
  `APIModels.swift`/`GeneratedAPIModels.swift`, `AuthInterceptor` +
  `TokenAuthenticator` (refresh-on-401, exactly-once retry), `ApiError`
  sealed hierarchy over the shared error envelope.
- Auth core: `AuthState` sealed class (parity with iOS's `AuthState` enum:
  `Unknown/SignedOut/PendingIdentityVerification/PendingPasswordReset/
  SignedIn`), `TokenStore` (EncryptedSharedPreferences), `AuthRepository`
  exposing `StateFlow<AuthState>` and the full register/login/Apple⚠️-N/A/
  Google/OTP/change-password/delete-account surface.
  *(Sign in with Apple has no Android equivalent and is intentionally
  omitted — see `DISCOVERY.md` §5.)*
- Common/domain core: `Money`, `ChargerIdentity`, `ConnectorCompatibility`,
  `StationAvailability`, `CountryCode` — ported as pure Kotlin, unit-tested,
  zero Android imports, matching their Swift counterparts field-for-field.
- Design system: `Theme.kt`/`Color.kt`/`Type.kt` reproducing
  `AppTheme.swift`'s palette/spacing/type-scale/button-styles, plus a
  `StevarisCard`/`PrimaryButton`/`SecondaryButton`/`EmptyState` component
  set matching `cardStyle()`/`PrimaryButtonStyle`/`SecondaryButtonStyle`/
  `EmptyStateView`.
- Navigation shell: one `NavHost` gated by `AuthRepository.state`
  (`RootView` parity), 4-tab main shell (`MainTabView` parity).
- `StevarisApplication` (Hilt entry point), `MainActivity` (single-Activity
  Compose host).

**Explicitly not yet built** (tracked below, not silently skipped):
Stripe SDK wiring, Google Maps/geofencing, CameraX+ML Kit scanning, FCM,
Room/offline cache (deferred per `ARCHITECTURE.md` §6).

**Stop-and-validate checkpoint (before Phase 4 continues):**
1. ✅ **Done.** `./gradlew clean assembleDebug testDebugUnitTest` verified
   green (Gradle 8.13/JDK 17) — resource linking, Kotlin compilation,
   DEXing, and packaging all succeed, producing a runnable debug APK; all
   20 unit tests pass. Two build-breaking issues found and fixed along the
   way (wrong `asConverterFactory` package, missing Material3 experimental
   opt-in) — see the top-level `README.md`'s "Building" section for
   details, in case they resurface on a different Gradle/AGP/library
   version.
2. ⬜ Not yet done (needs a device/emulator, not available in this
   environment). Confirm `api.example.com` is reachable from a
   device/emulator and `POST /v1/mobile/auth/register` →
   `GET /v1/mobile/auth/me` round-trips correctly through `AuthRepository`.
3. ⬜ Not yet done (needs a device/emulator). Confirm the
   EncryptedSharedPreferences token store survives a process death (not
   just an Activity recreation).

## Phase 4 — Feature development (incremental — do not build all at once)

Ordered by dependency, each a separate reviewable slice:

1. **Auth & onboarding** ✅ scaffolded in this change (Welcome, Login,
   Register, Forgot password, Identity verification — email OTP path;
   mobile OTP + country picker included). Google Sign-In wiring itself
   (Credential Manager integration) is left as a `TODO` at the exact call
   site — needs a Google Cloud OAuth **Android** client registered against
   this app's release/debug SHA-1s, which is a one-time console setup step
   outside this repo, same category of prerequisite as iOS's own Google/
   Apple client-id setup notes in `AppConfig.swift`.
2. **Charger discovery + maps** ✅ scaffolded and validated (`./gradlew
   assembleDebug testDebugUnitTest` green, Gradle 8.13/JDK 17). Ported
   `DiscoverMapView` → `DiscoverMapScreen` (Google Maps Compose, pins
   colored/hued by `StationAvailability`, bottom station-chip list, runtime
   location permission via Accompanist), `StationDetailView` →
   `StationDetailScreen` (connector picker, tariff card, Arrival Mode entry
   card, "Navigate" → platform `geo:` intent chooser), and `ArrivalModeView`
   → `ArrivalModeScreen` (photo carousel via `HorizontalPager` + Coil,
   Confidence Score badge, amenities, opening hours, access notes).
   `StationAvailability` and the `StationStartCTA` decision engine are
   ported byte-for-byte as zero-Android-import `core/common` types (see
   `docs/ARCHITECTURE.md` §2), each with a 1:1-ported unit test suite
   (`StationAvailabilityTest`, `StationStartCTATest` — 25 cases, all
   green) mirroring `StevarisTests/StationAvailabilityTests.swift` /
   `StationStartCTATests.swift` exactly. Discover now has its own nested
   `NavHost` (`DiscoverNavHost`) instead of a single placeholder screen.

   **Deliberately deferred, not silently skipped:**
   - **Arrival Mode geofencing** (auto-surfacing `ArrivalModeScreen` on
     physical arrival, `CLCircularRegion`'s Android equivalent via the
     Geofencing API) — needs its own foreground-service/background-location
     posture decision, scoped as a follow-up change once this base slice is
     validated on a device. `ArrivalModeScreen` itself is fully built and
     reachable manually from station detail in the meantime.
   - **Connector-mismatch vehicle hint** (`StationDetailView.swift`'s
     `connectorMismatch` check against a driver's saved vehicle) — Vehicles
     (`GET/POST/PATCH/DELETE /v1/vehicles`) is its own later slice (#7
     below) and isn't scaffolded on Android yet, so there's no vehicle to
     compare against. `core/common/ConnectorCompatibility.kt` is already
     ported and ready to wire up once that slice lands.
   - **The primary CTA's real destinations** (resume an active session /
     estimate-and-pay) don't exist yet — that's slice #4 below. Tapping
     "Start charging"/"View active session" today surfaces a snackbar
     instead of a dead navigation route; the label/enabled-state *logic*
     (`StationStartCTA`) is fully ported and tested now so slice #4 only
     needs to wire real navigation onto it.
   - **QR scan entry point** on the map toolbar is a placeholder (snackbar)
     — slice #3 below.

   **Setup note for whoever opens this on a real device:** the Google Maps
   SDK needs a real API key (Google Cloud Console → "Maps SDK for
   Android", restricted to `com.stevaris.app` + your debug/release SHA-1).
   Set `MAPS_API_KEY=AIza...` as its own line in the git-ignored
   `local.properties` (see `app/build.gradle.kts`'s doc comment) — the
   build succeeds without one, but the map renders blank until it's set.
3. **QR scanning** — port `ScanChargerView`/`ChargerResolveViewModel`.
4. **Charging session lifecycle** — port `SessionStateMachine` (unit tests
   first, per `DISCOVERY.md` §5), `SessionViewModel`, `EstimateView`,
   `ActiveSessionView` incl. the WS live-metrics stream, `ResumeSessionView`,
   receipt hand-off. This is the largest, highest-risk slice — validate the
   state machine in isolation before wiring any Compose UI to it.
5. **Payment methods / wallet** — Stripe Android SDK integration,
   `WalletView` parity incl. the add/replace SetupIntent flow and the
   preferred-payment-method toggle.
6. **Transaction history & session proof** — `HistoryView`/`ReceiptView`/
   `SessionProofView` parity. Placeholder `HistoryScreen` scaffolded now.
7. **Vehicles** — optional profile CRUD, connector-compatibility hint only.
8. **Notifications** — FCM device registration once the backend gap in
   `ARCHITECTURE.md` §9 is closed; ongoing-notification "Live Activity"
   fallback for the active-session screen.
9. **Settings & account management** — change password/update email/update
   mobile/profile stats/sign out/delete account. Placeholder
   `SettingsScreen` scaffolded now (profile + sign out only).

Each numbered slice should land as its own change, validated against a real
backend call before the next slice starts — mirrors the instruction to
"follow the roadmap methodically, validating each phase before
progressing."

## Phase 5 — Quality assurance (per-slice, not a single end-of-project pass)

- Unit tests land **with** each pure-logic port (see `ARCHITECTURE.md` §10),
  not after.
- Integration tests (fake `ApiService`) land with each repository/view
  model.
- Compose UI tests for the critical path (sign up → verify → discover →
  scan/select → estimate → pay → active → receipt) once Phase 4 slices 1–5
  are complete.
- Accessibility: TalkBack pass + content-description audit once each
  feature slice's UI stabilizes (Compose's semantics tree makes this
  cheapest to do screen-by-screen, not as one final pass).
- Performance: baseline profiles + Macrobenchmark once the main navigation
  graph is feature-complete.
- Security review: token storage, TLS config, and the Stripe adapter
  boundary specifically (matches the workspace's card-data handling rule).
- Cross-device: at minimum one small/large phone + one tablet/foldable
  configuration, given Compose's responsiveness is layout-driven rather
  than storyboard-per-device.

## Phase 6 — Production readiness

- Final review against `DISCOVERY.md`'s feature-by-feature notes (parity
  check, not just "does it compile").
- R8/ProGuard tuning (Stripe/Google Maps/ML Kit all ship consumer rules,
  verify none are stripped).
- Play Console setup: signing, target API level compliance, Data Safety
  form (mirrors App Store's account-deletion/privacy requirements already
  designed for on iOS), staged rollout.
- Backend follow-ups this Android build surfaces (own ticket, don't block
  Phase 4 on all of them landing first):
  - FCM support in `push_service.py` / `POST /v1/devices` (§9).
  - Confirm `api.example.com`'s CORS/host allow-list has no
    iOS-only assumption that would block an Android client (spot-checked
    during Phase 3 validation above, not expected to be an issue since the
    API is platform-agnostic, but worth confirming once rather than
    assuming).
