# Stevaris — Android

Native Kotlin/Jetpack Compose implementation of the Stevaris EV-charging app,
built to reach feature/UX parity with the reference
[`Stevaris iOS`](../iOS) app while following Android platform conventions —
not a port of the Swift source. See `docs/` for the full paper trail this
code was built against:

| Doc | What it covers |
|---|---|
| [`docs/DISCOVERY.md`](docs/DISCOVERY.md) | Phase 1 — screen-by-screen, API-by-API read-through of the iOS app (architecture, navigation, auth, payments, session lifecycle, networking, error handling, offline behaviour, push, maps, design system, etc.), with file:line citations into `ios`. |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Phase 2 — the Android stack decision log (Compose vs. Views, MVVM, Hilt, Navigation Compose, Retrofit/OkHttp, storage, security, payments, testing, modularisation), each entry justified against the iOS equivalent. |
| [`docs/ROADMAP.md`](docs/ROADMAP.md) | The 6-phase plan with an explicit "what does 'done' mean" + stop-and-validate checkpoint per phase, and per-phase status. **Read this to see exactly what is and isn't built yet.** |

## Current status

Phase 1 and 2 are complete (docs only, by design). Phase 3 (core
infrastructure) is scaffolded and **builds and passes tests end-to-end** —
see "Verified working" below. Phase 4 has two complete slices:

1. **Auth & onboarding** — the full sign-up → verify → sign-in → sign-out
   loop against the real `payment-api` backend.
2. **Charger discovery + maps** — Google Maps Compose station map,
   station detail (connector picker, tariff, "Start charging" CTA logic,
   Navigate), and Arrival Mode (photos/amenities/hours/Confidence Score).
   See `docs/ROADMAP.md`'s slice 2 entry for exactly what's deferred
   (Arrival Mode geofencing, the vehicle connector-mismatch hint, QR scan
   entry, and the session-lifecycle CTA destinations — each called out
   explicitly, not silently skipped).

History/Wallet/Settings remain placeholder screens. Everything past the
two slices above — QR scanning, the charging session state machine,
Stripe/wallet, notifications — is explicitly not yet built; see
`docs/ROADMAP.md`'s Phase 4 list for the ordered slice-by-slice plan and
don't assume anything not listed there exists.

## Tech stack (short version — see `docs/ARCHITECTURE.md` for the "why")

- Kotlin, Jetpack Compose (Material 3), single-Activity, package-by-feature
  under one `:app` Gradle module.
- MVVM (thin domain/data layer, matching the iOS app's own layering) +
  Hilt for DI.
- Navigation Compose, `StateFlow`-driven screen state.
- Retrofit + OkHttp + kotlinx.serialization for `payment-api` access;
  `AuthInterceptor` + `TokenAuthenticator` handle bearer tokens and
  refresh-on-401 (exactly-once retry) transparently.
- `EncryptedSharedPreferences` for tokens, Jetpack `DataStore` for the
  active-session resume pointer.
- JUnit4 + MockK + Turbine for tests (Compose UI tests to follow once more
  screens land).

## Repo layout

```
Android/
├── app/
│   ├── src/main/java/com/stevaris/app/
│   │   ├── core/            # networking, auth, design system, common domain logic
│   │   ├── features/        # one package per feature (onboarding, discover, ...)
│   │   └── navigation/      # NavHost, routes, tab shell
│   └── src/test/            # JUnit unit tests (mirrors StevarisTests on iOS)
├── docs/                    # DISCOVERY.md / ARCHITECTURE.md / ROADMAP.md
├── gradle/libs.versions.toml
└── build.gradle.kts / settings.gradle.kts
```

## Building

Requires JDK 17 and the Android SDK (`compileSdk`/`targetSdk` 35, `minSdk`
26). A `gradlew` wrapper (Gradle 8.13) is checked in — from this directory:

```bash
./gradlew assembleDebug testDebugUnitTest
```

`local.properties` (git-ignored) must point `sdk.dir` at a local Android
SDK install. If the wrapper's distribution download is blocked in a given
environment, any pre-installed Gradle 8.x can run the same tasks directly
(`gradle assembleDebug` from this directory) since the build has no
wrapper-specific behaviour.

The discovery/maps slice additionally needs a real Google Maps API key to
render anything other than a blank base map on a device: add
`MAPS_API_KEY=AIza...` as its own line in that same `local.properties`
(Google Cloud Console → "Maps SDK for Android", restricted to
`com.stevaris.app` + your debug/release SHA-1) — see
`app/build.gradle.kts`'s doc comment. The build succeeds with no key set.

**Verified working in this environment** (2026-07-30, Gradle 8.13, JDK 17,
against the checked-in version catalog): `./gradlew clean assembleDebug
testDebugUnitTest` — resource linking, Kotlin compilation, DEXing, and
packaging all succeed; produces a `~22 MB` `app-debug.apk`. All 20 unit
tests (`MoneyTest`, `ChargerIdentityTest`, `ConnectorCompatibilityTest`)
pass. Two build-breaking issues were found and fixed while getting to this
state, in case they resurface with a different Gradle/AGP/library version:

1. **`com.jakewharton.retrofit:retrofit2-kotlinx-serialization-converter`'s
   `asConverterFactory` extension lives under the package
   `com.jakewharton.retrofit2.converter.kotlinx.serialization`, not
   `retrofit2.converter.kotlinx.serialization`** (easy to get wrong since
   the artifact's own Maven `artifactId` starts with `retrofit2-`). See the
   import in `NetworkModule.kt`.
2. **`Scaffold`'s `topBar` slot and `TopAppBar` are still
   `@ExperimentalMaterial3Api`** in the Material 3 version pinned by the
   catalog. Opted in once, project-wide, via `freeCompilerArgs +=
   "-opt-in=androidx.compose.material3.ExperimentalMaterial3Api"` in
   `app/build.gradle.kts` rather than annotating every screen that hosts a
   top bar.

Not yet verified in this environment (no device/emulator was available):
running the APK on a device/emulator, and the two Phase 3 stop-and-validate
checkpoints in `docs/ROADMAP.md` that require live backend/device access
(token round-trip against `api.example.com`, EncryptedSharedPreferences
surviving process death). Do those next, before starting the next Phase 4
slice, per the roadmap's "validate each phase before progressing" rule.

## What's deliberately not here yet

Per `docs/ROADMAP.md` Phase 4, in dependency order: map pins/station
detail, QR scanning, the charging session state machine + live session UI,
Stripe/wallet, transaction history detail, vehicles, push notifications
(FCM — needs a backend addition, see `ARCHITECTURE.md` §9), and the
remaining settings/account-management actions. Sign in with Apple has no
Android equivalent and is intentionally omitted (Google Sign-In is the
platform-appropriate substitute, already scaffolded with a `TODO` at the
one call site that needs a Google Cloud OAuth Android client registered).
