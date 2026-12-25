import com.google.gms.googleservices.GoogleServicesTask
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

val defines = providers.gradleProperty("dart-defines").orElse("").get().split(',')
    .map { Base64.getDecoder().decode(it).toString(Charsets.UTF_8) }
val environments = defines.filter { it.startsWith("APP_ENV=") }
val qaDebug = environments == listOf("APP_ENV=qa")
val debugPort = if (qaDebug) 18088 else 8088

val signingKeys = listOf("STORE_FILE", "KEY_ALIAS", "STORE_PASSWORD", "KEY_PASSWORD")
val signingEnv = signingKeys.map { providers.environmentVariable("RIDEON_CUSTOMER_RELEASE_$it").orNull }
val repoRoot = rootProject.projectDir.parentFile.parentFile.parentFile
val signingFile = File(repoRoot, "secrets/keystore.properties")
val explicitRelease = gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }
val signingValues = if (explicitRelease && signingEnv.all { it == null } && signingFile.isFile) {
    val props = Properties().apply { signingFile.inputStream().use { load(it) } }
    listOf(props.getProperty("storeFile")?.let { repoRoot.resolve(it).path }, props.getProperty("keyAlias"),
        props.getProperty("storePassword"), props.getProperty("keyPassword"))
} else signingEnv
val releaseStore = signingValues[0]
val releaseAlias = signingValues[1]
val releaseStorePassword = signingValues[2]
val releaseKeyPassword = signingValues[3]
val hasReleaseSigning = listOf(releaseStore, releaseAlias, releaseStorePassword, releaseKeyPassword)
    .all { !it.isNullOrBlank() } && !releaseAlias.equals("androiddebugkey", ignoreCase = true) &&
    !file(requireNotNull(releaseStore)).name.equals("debug.keystore", ignoreCase = true)

android {
    namespace = "com.rideon.customer"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {

        applicationId = "com.rideon.customer"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(requireNotNull(releaseStore))
                storePassword = releaseStorePassword
                keyAlias = releaseAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = if (qaDebug) ".qa" else ".dev"
        }
        release {
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

// Never reuse Google resources generated for an earlier, Firebase-enabled debug build.
val disabledGoogleResources = layout.buildDirectory.dir("generated/res/noFirebase")
androidComponents.onVariants { variant ->
    if (variant.buildType != "release") {
        val variantName = variant.name
        val taskName = "process${variantName.replaceFirstChar { it.uppercaseChar() }}GoogleServices"
        tasks.named<GoogleServicesTask>(taskName) {
            enabled = false
            googleServicesJsonFiles.set(emptyList())
            outputDirectory.set(disabledGoogleResources.map { it.dir(variantName) })
        }
    }
}

tasks.matching { it.name == "preDebugBuild" }.configureEach {
    doFirst {
        val apiDefines = defines.filter { it.startsWith("API_BASE_URL=") }
        val development = environments.isEmpty() || environments == listOf("APP_ENV=development")
        val explicitLoopback = apiDefines == listOf("API_BASE_URL=http://127.0.0.1:$debugPort")
        // CustomerEnvironment already defaults to loopback 8088 for development.
        check((development || qaDebug) && (explicitLoopback || development && apiDefines.isEmpty())) {
            "Development defaults to http://127.0.0.1:8088; QA requires explicit http://127.0.0.1:18088. Duplicate or non-loopback defines are not allowed."
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    if (!hasReleaseSigning) {
        doFirst { error("Release requires official RIDEON_CUSTOMER_RELEASE_* settings or secrets/keystore.properties.") }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
