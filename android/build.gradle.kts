// Root build file. All version numbers live in gradle/libs.versions.toml
// (the version catalog) -- see that file's header comment for why they
// were pinned without live Gradle/network access and what to check first.
plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.kotlin.android) apply false
    alias(libs.plugins.kotlin.compose) apply false
    alias(libs.plugins.kotlin.serialization) apply false
    alias(libs.plugins.hilt) apply false
    alias(libs.plugins.ksp) apply false
}
