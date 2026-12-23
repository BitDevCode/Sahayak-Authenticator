import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

val keyProperties = Properties().apply {
    val keyPropsFile = rootProject.file("key.properties")
    if (keyPropsFile.isFile) {
        keyPropsFile.inputStream().use { load(it) }
    }
}

val releaseStorePath: String? =
    System.getenv("SAHAYAK_KEYSTORE_PATH")?.takeIf { it.isNotBlank() }
        ?: keyProperties.getProperty("storeFile")?.takeIf { it.isNotBlank() }
val releaseStorePassword: String? =
    System.getenv("SAHAYAK_KEYSTORE_PASSWORD")?.takeIf { it.isNotBlank() }
        ?: keyProperties.getProperty("storePassword")?.takeIf { it.isNotBlank() }
val releaseKeyAlias: String? =
    System.getenv("SAHAYAK_KEY_ALIAS")?.takeIf { it.isNotBlank() }
        ?: keyProperties.getProperty("keyAlias")?.takeIf { it.isNotBlank() }
val releaseKeyPassword: String? =
    System.getenv("SAHAYAK_KEY_PASSWORD")?.takeIf { it.isNotBlank() }
        ?: keyProperties.getProperty("keyPassword")?.takeIf { it.isNotBlank() }

val releaseKeystoreFile = releaseStorePath?.let { path ->
    val candidate = file(path)
    if (candidate.isFile) candidate else rootProject.file(path).takeIf { it.isFile }
}

val hasReleaseSigningConfig: Boolean =
    releaseKeystoreFile != null &&
        releaseStorePassword != null &&
        releaseKeyAlias != null &&
        releaseKeyPassword != null

android {
    namespace = "io.github.bitdevcode.sahayak"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.bitdevcode.sahayak"
        minSdk = 26
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        if (!project.hasProperty("split-per-abi")) {
            ndk {
                abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64")
            }
        }
    }

    sourceSets {
        getByName("main") {
            jniLibs.srcDirs("src/main/jniLibs")
        }
    }

    if (hasReleaseSigningConfig) {
        signingConfigs {
            create("release") {
                storeFile = releaseKeystoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            // Leave release unsigned when no keystore is provided so F-Droid
            // build servers can compile cleanly from source with zero signing stubs.
            if (hasReleaseSigningConfig) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
        debug {
            isMinifyEnabled = false
        }
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }

    // F-Droid reproducible builds: disable Google Play dependency info metadata block.
    dependenciesInfo {
        includeInApk = false
        includeInBundle = false
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    // 100% FOSS AndroidX security & activity dependencies (ZERO Google Play Services / Firebase / ML Kit).
    implementation("androidx.biometric:biometric:1.1.0")
    implementation("androidx.activity:activity-ktx:1.9.3")
    implementation("androidx.fragment:fragment-ktx:1.8.5")

    testImplementation("junit:junit:4.13.2")
}
