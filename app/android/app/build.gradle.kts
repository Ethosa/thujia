import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("org.jetbrains.kotlin.plugin.serialization")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val knownAbis = listOf(
    "armeabi",
    "armeabi-v7a",
    "arm64-v8a",
    "x86",
    "x86_64",
    "mips",
    "mips64",
)
val thujiaAbis = (findProperty("thujiaAbis") as String?)
    ?.split(",")
    ?.map { it.trim() }
    ?.filter { it.isNotEmpty() }
    ?.takeIf { it.isNotEmpty() }
    ?.also { parsed ->
        val unknown = parsed.filter { it !in knownAbis }
        if (unknown.isNotEmpty()) {
            throw GradleException("Unknown thujiaAbis: ${unknown.joinToString()}")
        }
    }
    ?: listOf("arm64-v8a")
val thujiaAbiExcludes = knownAbis
    .filter { it !in thujiaAbis }
    .map { "**/$it/**" }
logger.lifecycle("Thujia ABIs: ${thujiaAbis.joinToString()}")

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}
val releaseKeystoreFile = keystoreProperties.getProperty("storeFile")?.let {
    rootProject.file(it)
}
val hasReleaseKeystore =
    releaseKeystoreFile != null &&
        releaseKeystoreFile.exists() &&
        !keystoreProperties.getProperty("keyAlias").isNullOrBlank()

android {
    namespace = "com.vpnmastery.vpn_mastery"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlin {
        compilerOptions {
            jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
        }
    }

    defaultConfig {
        applicationId = "com.vpnmastery.vpn_mastery"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            abiFilters.clear()
            abiFilters.addAll(thujiaAbis)
        }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storePassword = keystoreProperties.getProperty("storePassword")
                storeFile = releaseKeystoreFile
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                logger.warn(
                    "Thujia: no release keystore — signing with debug keys. Run scripts/create-release-keystore.bat",
                )
                signingConfigs.getByName("debug")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
            pickFirsts += listOf("**/libc++_shared.so")
            excludes += thujiaAbiExcludes
        }
    }
}

afterEvaluate {
    android.defaultConfig.ndk.abiFilters.clear()
    android.defaultConfig.ndk.abiFilters.addAll(thujiaAbis)
    logger.lifecycle(
        "Thujia ndk.abiFilters=${android.defaultConfig.ndk.abiFilters.joinToString()}",
    )
}

flutter {
    source = "../.."
}

dependencies {
    implementation(files("libs/libbox.aar"))
    implementation(files("libs/libXray-jni.aar"))
    compileOnly(files("libs/libXray-stub.jar"))
    implementation("com.zaneschepke:amneziawg-android:2.3.7")
    // Explicit: Xray path uses hev-socks5-tunnel (also transitive via amneziawg).
    implementation("com.zaneschepke:hevtunnel:1.0.1")
    implementation("org.slf4j:slf4j-api:1.7.36")
    implementation("com.github.tony19:logback-android:2.0.0")
    implementation("androidx.core:core-ktx:1.16.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-core:1.8.1")
    implementation("com.akuleshov7:ktoml-core:0.7.0")
    testImplementation("junit:junit:4.13.2")
}
