import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Share the phone app's signing key. The Wearable Data Layer only connects
// apps with the same application ID and signature.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("../android/key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.codepup.openhiit_wear"
    compileSdk = 36

    defaultConfig {
        // Must match the phone app for the Data Layer to pair them.
        applicationId = "com.codepup.workout_timer"
        // Wear OS 3 and later.
        minSdk = 30
        targetSdk = 36
        versionCode = 2
        versionName = "2.0.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlin {
        jvmToolchain(17)
    }

    buildFeatures {
        compose = true
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = (keystoreProperties["storeFile"] as String?)?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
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
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    sourceSets {
        // The phone's messages, shared with its tests (see protocol/README.md).
        getByName("test").resources.srcDir("../../protocol/fixtures")
    }

    testOptions {
        unitTests.isReturnDefaultValues = true
    }
}

dependencies {
    implementation("com.google.android.gms:play-services-wearable:19.0.0")
    implementation("androidx.wear:wear-remote-interactions:1.1.0")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.wear:wear-ongoing:1.0.0")
    implementation("androidx.health:health-services-client:1.0.0")
    implementation("com.google.guava:guava:33.3.1-android")

    implementation("androidx.activity:activity-compose:1.9.3")
    // Play services brings an old Fragment, too old for the Activity Result API.
    implementation("androidx.fragment:fragment:1.8.5")
    implementation("androidx.wear.compose:compose-material:1.4.1")
    implementation("androidx.wear.compose:compose-foundation:1.4.1")
    implementation("androidx.compose.ui:ui-tooling-preview:1.7.5")
    implementation("androidx.wear:wear-tooling-preview:1.0.0")
    debugImplementation("androidx.compose.ui:ui-tooling:1.7.5")

    // Android's org.json is a stub in unit tests, so use the real one there.
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
