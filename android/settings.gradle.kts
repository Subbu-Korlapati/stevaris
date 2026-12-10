pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

// Fixes Android Studio/Gradle's "Undefined Toolchain Download Repositories"
// error -- without this, Gradle has no configured source to AUTO-DOWNLOAD a
// JDK toolchain from if a required version (e.g. via Android Studio's own
// "update Gradle daemon JVM" suggestion, or a future `jvmToolchain(...)`
// call) isn't already installed locally. This only matters when a
// toolchain download is actually needed; it's a no-op otherwise. Pinned
// version written without network access to verify the very latest patch
// (same honest caveat as this repo's other version pins, see
// `docs/ARCHITECTURE.md` §12) -- bump if Gradle warns it's outdated.
plugins {
    id("org.gradle.toolchains.foojay-resolver-convention") version "0.8.0"
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "Stevaris"
include(":app")
