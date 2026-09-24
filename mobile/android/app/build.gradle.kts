plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.rebound.rebound_v2"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.rebound.rebound_v2"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        val signingPath = System.getenv("REBOUND_KEYSTORE_PATH")
        if (!signingPath.isNullOrBlank()) {
            create("release") {
                storeFile = file(signingPath)
                storePassword = requireNotNull(System.getenv("REBOUND_KEYSTORE_PASSWORD"))
                keyAlias = requireNotNull(System.getenv("REBOUND_KEY_ALIAS"))
                keyPassword = requireNotNull(System.getenv("REBOUND_KEY_PASSWORD"))
            }
        }
    }

    buildTypes {
        release {
            // Distribution requires an owner-provided signing identity; never use debug keys.
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

flutter {
    source = "../.."
}
