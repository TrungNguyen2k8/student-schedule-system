import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties()
if (keyPropertiesFile.exists()) {
    FileInputStream(keyPropertiesFile).use { keyProperties.load(it) }
}

val envKeystoreFile: String? = System.getenv("KEYSTORE_FILE")
val propKeystoreFile: String? = keyProperties.getProperty("storeFile")
val resolvedKeystorePath: String? = when {
    !envKeystoreFile.isNullOrBlank() -> envKeystoreFile
    !propKeystoreFile.isNullOrBlank() -> propKeystoreFile
    else -> null
}
val hasReleaseSigning = resolvedKeystorePath != null &&
    (file(resolvedKeystorePath).exists() || rootProject.file(resolvedKeystorePath).exists())

android {
    namespace = "com.student.schedule"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.student.schedule"
        minSdk = 24
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                val ksFile = if (file(resolvedKeystorePath!!).exists()) {
                    file(resolvedKeystorePath)
                } else {
                    rootProject.file(resolvedKeystorePath)
                }
                storeFile = ksFile
                storePassword = System.getenv("KEYSTORE_PASSWORD")
                    ?: keyProperties.getProperty("storePassword")
                    ?: ""
                keyAlias = System.getenv("KEY_ALIAS")
                    ?: keyProperties.getProperty("keyAlias")
                    ?: ""
                keyPassword = System.getenv("KEY_PASSWORD")
                    ?: keyProperties.getProperty("keyPassword")
                    ?: ""
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = false
            isShrinkResources = false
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
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.browser:browser:1.8.0")
    implementation("androidx.credentials:credentials:1.3.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.3.0")
}
