// The Android shell of MyApp:
// Kotlin + Jetpack Compose over the Rust core. The core comes as
// `libmyapp_shell_bridge.so` (Amboss's native transport, its JNI entries)
// plus the schema's Kotlin typed layer, both made by `just android` into the
// repository's target/bridge/android/. Gradle's own output goes to
// target/gradle/ as well: one tree holds every build output.
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("com.android.application") version "9.1.0" apply false
    // AGP's built-in Kotlin compiles the sources; declared to pin Kotlin,
    // the Compose compiler plugin follows it.
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.4.0" apply false
}

dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "myapp"
include(":app")

// Amboss's Kotlin libraries: the `androidlib/` of every Amboss crate the
// bridge's Android build compiles with `impl` (and of the JNI base, which
// has no `impl`), wherever cargo has the crate — the sibling Amboss
// checkout the root Cargo.toml links by path. `cargo tree` resolves the
// features as the build does. Needs `cargo` on PATH
// (the dev shell has it).
val ambossAndroidLibs: Map<String, File> = run {
    fun cargo(vararg args: String): String = providers.exec {
        workingDir = rootDir.resolve("../..")
        commandLine("cargo", *args)
    }.standardOutput.asText.get()
    @Suppress("UNCHECKED_CAST")
    val packages = (groovy.json.JsonSlurper().parseText(
        cargo("metadata", "--format-version", "1")
    ) as Map<String, Any>)["packages"] as List<Map<String, Any>>
    val dirs = packages.associate { it["name"] as String to File(it["manifest_path"] as String).parentFile }
    @Suppress("UNCHECKED_CAST")
    val hasImpl = packages.associate {
        it["name"] as String to (it["features"] as Map<String, Any>).containsKey("impl")
    }
    // One line per package of the Android build: `name version (source)|feature,feature`.
    cargo(
        "tree", "-p", "myapp_shell_bridge", "--features", "android", "-e", "normal",
        "--target", "aarch64-linux-android",
        "--prefix", "none", "-f", "{p}|{f}",
    )
        .lines()
        .map { it.removeSuffix(" (*)") }
        .mapNotNull { line -> line.split("|").takeIf { it.size == 2 } }
        .map { (pkg, features) -> pkg.substringBefore(" ") to features.split(",") }
        .filter { (name, features) ->
            name.startsWith("amboss_") && ("impl" in features || hasImpl[name] == false)
        }
        .mapNotNull { (name, _) ->
            dirs[name]?.resolve("androidlib")?.takeIf { it.isDirectory }?.let { name to it }
        }
        .toMap()
}
ambossAndroidLibs.forEach { (name, dir) ->
    include(":$name")
    project(":$name").projectDir = dir
}
// Every project builds under the repository's target/gradle/: the root
// there, the app under app/, each Amboss library under amboss/<crate> –
// not next to its sources in the cargo checkout.
val gradleOut = rootDir.resolve("../../target/gradle")
gradle.beforeProject {
    layout.buildDirectory.set(
        when {
            project == rootProject -> gradleOut
            name in ambossAndroidLibs -> gradleOut.resolve("amboss/$name")
            else -> gradleOut.resolve(name)
        }
    )
}
gradle.extra["ambossAndroidLibs"] = ambossAndroidLibs.keys.toList()
