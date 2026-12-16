import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

// The app id and version come from the root Cargo.toml (`[workspace.metadata.amboss]
// app_id`, `[workspace.package] version`) — one source for every shell.
val cargoToml: String = rootDir.resolve("../../Cargo.toml").readText()
fun cargoValue(key: String): String =
    Regex("""(?m)^$key\s*=\s*"([^"]+)"""").find(cargoToml)?.groupValues?.get(1)
        ?: error("$key not found in Cargo.toml")
val appId = cargoValue("app_id")
val appVersion = cargoValue("version")

// Google Play takes an upload only with a versionCode above the last one:
// the build number every platform's release takes, the
// minutes since 2026-07-01 00:00 UTC, so no upload needs a
// new version in Cargo.toml. The count and its bounds are
// xtask/build_number.sh's, which `just release` asks too; BUILD_NUMBER=…
// sets another there (`just release-all` hands its one number in so).
val buildNumberRun = providers.exec {
    commandLine("bash", rootDir.resolve("../../xtask/build_number.sh").path)
    isIgnoreExitValue = true
}
val buildNumber: Int = buildNumberRun.standardOutput.asText.get().trim().toIntOrNull()
    ?: error(buildNumberRun.standardError.asText.get().trim())

// The upload key for a release, from a keystore.properties beside this
// project that never enters the repository (storeFile, storePassword,
// keyAlias, keyPassword); without it a release bundle is built unsigned.
val keystoreFile = rootDir.resolve("keystore.properties")
val keystore: Properties? = keystoreFile.takeIf { it.isFile }?.let { file ->
    Properties().apply { file.inputStream().use { load(it) } }
}

android {
    namespace = "app.myapp"
    // The Compose BOM's libraries compile against API 37.
    compileSdk = 37

    defaultConfig {
        applicationId = appId
        minSdk = 24
        targetSdk = 36
        versionCode = buildNumber
        versionName = appVersion
        ndk { abiFilters += "arm64-v8a" }
    }

    signingConfigs {
        keystore?.let { properties ->
            create("release") {
                storeFile = rootDir.resolve(properties.getProperty("storeFile"))
                storePassword = properties.getProperty("storePassword")
                keyAlias = properties.getProperty("keyAlias")
                keyPassword = properties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.findByName("release")
        }
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    sourceSets {
        getByName("main") {
            // The schema's Kotlin typed layer and the shared library of the
            // bridge (`just android`), under the repository's target/ like
            // every build output.
            kotlin.directories += "../../../target/bridge/android/generated"
            jniLibs.directories += "../../../target/bridge/android/jniLibs"
            // The texts in every language and the list of them (`cargo xtask
            // i18n --android`), generated from the catalogs of app_wiring/i18n.
            res.directories += "../../../target/bridge/android/res"
        }
    }

    packaging { jniLibs { useLegacyPackaging = false } }

    // The unit tests run on the JVM: android.util.Log answers there
    // without logging.
    testOptions { unitTests.isReturnDefaultValues = true }
}

dependencies {
    @Suppress("UNCHECKED_CAST")
    (gradle.extra["ambossAndroidLibs"] as List<String>).forEach { implementation(project(":$it")) }
    implementation(platform("androidx.compose:compose-bom:2026.09.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.compose.ui:ui-tooling-preview")
    debugImplementation("androidx.compose.ui:ui-tooling")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.core:core-ktx:1.19.1")
    // The launch screen (the system's from Android 12, the library's below):
    // Theme.App.Starting, MainActivity's installSplashScreen().
    implementation("androidx.core:core-splashscreen:1.2.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.11.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
}
