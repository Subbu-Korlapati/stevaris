# Add project specific ProGuard rules here.
# Stripe, Google Maps, Play Services, ML Kit, and CameraX all ship their own
# consumer-rules.pro inside their AARs, so no manual keep rules should be
# needed for them -- verify with `./gradlew :app:assembleRelease` +
# `./gradlew :app:testReleaseUnitTest` once Phase 4 wires those libraries in,
# per docs/ROADMAP.md's Phase 6 R8/ProGuard tuning note.

# Stripe CustomerSheet is compiled into the same SDK as PaymentSheet. This app
# never opens CustomerSheet. R8 still type-checks one of its Kotlin coroutine
# constructors and prints "does not type check and will be assumed to be
# unreachable". That constructor is not on the payment path. Keep the class
# so R8 does not rewrite it.
-keep class com.stripe.android.customersheet.CustomerSheetViewModel { *; }
-keep class com.stripe.android.customersheet.CustomerSheetViewModel$* { *; }
-dontwarn com.stripe.android.customersheet.**

# kotlinx.serialization: keep serializer() companions for DTOs.
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.AnnotationsKt
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class com.stevaris.app.core.network.dto.** {
    kotlinx.serialization.KSerializer serializer(...);
}
