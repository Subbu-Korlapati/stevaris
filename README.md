# Stevaris

Native Android and iOS apps for finding a charger, paying, charging, and keeping the receipt.

This folder is a standalone copy of both apps. It does not live inside the original mobile app tree. The API host, Stripe publishable key, and Google Sign-In client id are placeholders. Put your own values in before running against a backend.

- [Android](android/README.md) — Kotlin, Jetpack Compose, Hilt, Retrofit, Stripe Android SDK, Maps SDK, Credential Manager
- [iOS](ios/README.md) — SwiftUI, Stripe iOS SDK, Apple Pay, MapKit, Sign in with Apple, Google Sign-In, WidgetKit

`android/local.properties` is git-ignored. That is where the Maps key and Google web client id belong.
