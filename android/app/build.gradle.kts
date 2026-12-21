import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// リリース用の署名（アップロード鍵）。
// - Codemagic：Code signing identities に登録したキーストアを android_signing で指定すると、
//   CM_KEYSTORE_PATH などの環境変数が入る（codemagic.yaml）。
// - 手元：android/key.properties（storeFile・storePassword・keyAlias・keyPassword）。リポジトリには入れない。
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val releaseStoreFile: String? =
    System.getenv("CM_KEYSTORE_PATH") ?: keyProperties.getProperty("storeFile")

android {
    namespace = "com.iwatchsan.neocalendar"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications（予定の通知）に必要
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Google Play のアプリの ID（iPhone 版の Bundle ID と同じ）。公開したあとは変えられない
        applicationId = "com.iwatchsan.neocalendar"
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
        if (releaseStoreFile != null) {
            create("release") {
                storeFile = file(releaseStoreFile)
                storePassword =
                    System.getenv("CM_KEYSTORE_PASSWORD") ?: keyProperties.getProperty("storePassword")
                keyAlias = System.getenv("CM_KEY_ALIAS") ?: keyProperties.getProperty("keyAlias")
                keyPassword =
                    System.getenv("CM_KEY_PASSWORD") ?: keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // アップロード鍵がなければ、手元で試せるようデバッグ用の鍵で署名する（Google Play には出せない）
            signingConfig =
                if (releaseStoreFile != null) signingConfigs.getByName("release")
                else signingConfigs.getByName("debug")
        }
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
