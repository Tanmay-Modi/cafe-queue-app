import java.util.Properties

plugins {
    id("com.android.application")
    // Reads android/app/google-services.json (Firebase project queueeasy-d210c) for push notifications.
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "in.queueeasy.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Upload key for Google Play, read from android/key.properties (never committed).
    val keyProperties = Properties().apply {
        val file = rootProject.file("key.properties")
        if (file.exists()) file.inputStream().use { load(it) }
    }
    signingConfigs {
        if (keyProperties.getProperty("storeFile") != null) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    defaultConfig {
        // Final Play Store ID: it can never change after the first release.
        applicationId = "in.queueeasy.android"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        debug {
            if (providers.gradleProperty("cafeQueueDeviceTest").orNull == "true") {
                applicationIdSuffix = ".devicetest"
            }
        }
        release {
            // Google Play rejects debug-signed apps: release builds need the upload key (checked below).
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

// Only a release build stops without the upload key; debug and device-test builds do not need it.
gradle.taskGraph.whenReady {
    val releaseRequested = allTasks.any { it.project == project && it.name.contains("Release") }
    if (releaseRequested && android.signingConfigs.findByName("release") == null) {
        throw GradleException(
            "android/key.properties is missing: release builds must be signed with the QueueEasy upload key.",
        )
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
