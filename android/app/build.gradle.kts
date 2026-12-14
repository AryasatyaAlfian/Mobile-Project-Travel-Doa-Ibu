plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.mobile_project_doa_ibu"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    compileOptions {
        // Wajib untuk flutter_local_notifications (desugaring java.time).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }


    signingConfigs {
        create("demo") {
            // Keystore demo agar SHA-1 build stabil dan bisa didaftarkan sebagai
            // Android OAuth client. Ganti dengan keystore rilis resmi sebelum publikasi.
            storeFile = file("doaibu-demo.jks")
            storePassword = "doaibu2026"
            keyAlias = "doaibu"
            keyPassword = "doaibu2026"
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.mobile_project_doa_ibu"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        debug {
            // APK debug/QA WAJIB ditandatangani keystore yang sudah terdaftar
            // sebagai Android OAuth client (`demo`, SHA-1 00:5F:F2:…:B4), bukan
            // ~/.android/debug.keystore mesin build. Debug keystore mesin ini
            // (8F:24:…:B4) tidak terdaftar → Google menolak dengan
            // ApiException: 10 / DEVELOPER_ERROR.
            signingConfig = signingConfigs.getByName("demo")
        }
        release {
            signingConfig = signingConfigs.getByName("demo")
        }
    }
}

dependencies {
    // Diperlukan flutter_local_notifications 23 (API notifikasi baru).
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}
