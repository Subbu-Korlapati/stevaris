import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.hilt)
    alias(libs.plugins.ksp)
}

// Google Maps SDK requires a real API key restricted to this app's
// applicationId + release/debug signing SHA-1 (Google Cloud Console ->
// "Maps SDK for Android"). Never commit a real key: set
// `MAPS_API_KEY=AIza...` as its own line in the git-ignored
// `local.properties` (same file/pattern as `sdk.dir`). Falls back to an
// empty string so the project still configures/builds without one -- the
// map screen simply renders a blank Google base map (no crash, no build
// failure) until a real key is supplied, mirroring how iOS's
// `AppConfig.swift` ships a `pk_test_REPLACE_ME_ME` Stripe placeholder rather
// than failing to build without one.
val localProperties = Properties().apply {
    val localPropertiesFile = rootProject.file("local.properties")
    if (localPropertiesFile.exists()) {
        localPropertiesFile.inputStream().use { load(it) }
    }
}
val mapsApiKey: String = localProperties.getProperty("MAPS_API_KEY") ?: ""

// Real Google Sign-In (Phase 4 auth slice, docs/ROADMAP.md) needs a Google
// Cloud Console OAuth "Web application" client ID -- NOT the "Android"
// client (that one just needs to exist, registered against this app's
// applicationId + release/debug SHA-1, so Play Integrity trusts this app's
// signature; GoTrue's `id_token` grant validates the token's `aud` claim
// against the WEB client id instead, same as every other GoTrue mobile
// client). Same git-ignored `local.properties` pattern as `MAPS_API_KEY`
// above -- set `GOOGLE_WEB_CLIENT_ID=....apps.googleusercontent.com` there.
// Empty string means `GoogleCredentialSignIn.requestIdToken` short-circuits
// to "not configured" rather than crashing, mirroring iOS's own
// `pk_test_REPLACE_ME_ME`-style placeholder posture.
val googleWebClientId: String = localProperties.getProperty("GOOGLE_WEB_CLIENT_ID") ?: ""

// Stripe publishable key (`pk_...`, never a secret key). Placeholder so the
// project configures without a merchant account. Replace it with your own
// key. A `pk_live_` prefix selects Google Pay Production; this placeholder
// stays in Test.
val stripePublishableKey =
    "pk_test_REPLACE_ME"

android {
    namespace = "com.stevaris.app"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.stevaris.app"
        // Matches AppConfig.bundleIdentifier ("com.stevaris.app") on iOS --
        // keep the two platforms' application/bundle ids visually paired
        // even though they're different app-store listings.
        minSdk = 26
        targetSdk = 36
        // Version code 1 was uploaded and rejected for targeting API 35.
        versionCode = 2
        versionName = "0.1.0"

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        // Consumed by AndroidManifest.xml's `com.google.android.geo.API_KEY`
        // meta-data -- see the `mapsApiKey` doc comment above.
        manifestPlaceholders["MAPS_API_KEY"] = mapsApiKey
    }

    buildTypes {
        // Single environment today, mirroring AppConfig.apiBaseURL's own
        // "everything points at api.example.com for now" note --
        // add a `staging` build type here (own applicationIdSuffix +
        // BuildConfig field) once a real staging backend host exists.
        debug {
            isMinifyEnabled = false
            buildConfigField("String", "API_BASE_URL", "\"https://api.example.com\"")
            buildConfigField("String", "GOOGLE_WEB_CLIENT_ID", "\"$googleWebClientId\"")
            buildConfigField("String", "STRIPE_PUBLISHABLE_KEY", "\"$stripePublishableKey\"")
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            buildConfigField("String", "API_BASE_URL", "\"https://api.example.com\"")
            buildConfigField("String", "GOOGLE_WEB_CLIENT_ID", "\"$googleWebClientId\"")
            buildConfigField("String", "STRIPE_PUBLISHABLE_KEY", "\"$stripePublishableKey\"")
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
        // Material3's Scaffold/TopAppBar surface is still marked
        // @ExperimentalMaterial3Api upstream; opted in project-wide rather
        // than annotating every screen composable that hosts a top bar.
        freeCompilerArgs += listOf("-opt-in=androidx.compose.material3.ExperimentalMaterial3Api")
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }
}

dependencies {
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.lifecycle.runtime.ktx)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.activity.compose)

    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.graphics)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.material.icons.extended)
    implementation(libs.androidx.navigation.compose)
    // Pulled in ONLY for the `Theme.Material3.DayNight.NoActionBar` XML
    // parent style used by the pre-Compose launch theme (values/themes.xml)
    // -- androidx.compose.material3 is Kotlin-only and ships no XML style
    // resources of its own. No `com.google.android.material.*` widgets are
    // used anywhere in this Compose-only app.
    implementation(libs.material)
    debugImplementation(libs.androidx.compose.ui.tooling)
    debugImplementation(libs.androidx.compose.ui.test.manifest)

    implementation(libs.hilt.android)
    ksp(libs.hilt.compiler)
    implementation(libs.hilt.navigation.compose)

    implementation(libs.retrofit.core)
    implementation(libs.retrofit.kotlinx.serialization)
    implementation(libs.okhttp.core)
    implementation(libs.okhttp.logging.interceptor)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.android)

    implementation(libs.androidx.security.crypto)
    implementation(libs.androidx.datastore.preferences)

    // Real Google Sign-In (Phase 4 auth slice) -- see GoogleCredentialSignIn's
    // doc comment for why this replaces the old GoogleSignIn SDK approach.
    implementation(libs.androidx.credentials)
    implementation(libs.androidx.credentials.play.services.auth)
    implementation(libs.googleid)

    // Phase 4 slice 2 ("Charger discovery + maps", docs/ROADMAP.md) --
    // Google Maps Compose, Fused Location, and runtime-permission handling.
    implementation(libs.maps.compose)
    implementation(libs.play.services.maps)
    implementation(libs.play.services.location)
    implementation(libs.kotlinx.coroutines.play.services)
    implementation(libs.accompanist.permissions)
    // Async image loading for station/arrival-mode photos (Compose has no
    // AsyncImage built in, unlike SwiftUI's `AsyncImage`) -- Coil is the
    // Compose-idiomatic default (small, coroutine-native, no extra
    // annotation-processing step).
    implementation(libs.coil.compose)

    // Charging session + wallet slice (docs/ROADMAP.md Phase 4) -- Stripe's
    // PaymentSheet (card entry + Google Pay) against the SetupIntent/
    // PaymentIntent client secrets `/v1/methods/setup-intent` and
    // `/v1/sessions/authorize` return. Only touched from
    // `core/payments/*` and the Wallet/Session Compose screens, mirroring
    // the backend's own `PaymentProvider` boundary (no `stripe.*` calls
    // scattered elsewhere -- see the workspace's payment-architecture rule).
    implementation(libs.stripe.android)

    implementation(libs.androidx.camera.core)
    implementation(libs.androidx.camera.camera2)
    implementation(libs.androidx.camera.lifecycle)
    implementation(libs.androidx.camera.view)
    implementation(libs.mlkit.barcode.scanning)

    testImplementation(libs.junit)
    testImplementation(libs.mockk)
    testImplementation(libs.turbine)
    testImplementation(libs.kotlinx.coroutines.test)

    androidTestImplementation(platform(libs.androidx.compose.bom))
    androidTestImplementation(libs.androidx.test.ext.junit)
    androidTestImplementation(libs.androidx.test.espresso.core)
    androidTestImplementation(libs.androidx.compose.ui.test.junit4)
}
