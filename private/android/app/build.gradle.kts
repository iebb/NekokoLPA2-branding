import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingProperties = Properties().apply {
    val propertiesFile = rootProject.file("key.properties")
    if (propertiesFile.isFile) {
        propertiesFile.inputStream().use { load(it) }
    }
}

fun signingValue(prefix: String, key: String): String? {
    val propertyValue = signingProperties.getProperty("$prefix.$key")
    if (!propertyValue.isNullOrBlank()) {
        return propertyValue
    }

    val envKey = "NLPA_${prefix.uppercase()}_${
        key.replace(Regex("([a-z])([A-Z])"), "$1_$2").uppercase()
    }"
    return System.getenv(envKey)?.takeIf { it.isNotBlank() }
}

fun hasSigningValues(prefix: String): Boolean {
    return listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
        .all { !signingValue(prefix, it).isNullOrBlank() }
}

android {
    namespace = "ee.nekoko.nlpa2"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        buildConfig = true
        // The QRTR user service is described by an AIDL interface.
        aidl = true
    }


    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    packagingOptions {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    signingConfigs {
        create("community") {
            signingValue("community", "storeFile")?.let { storeFile = file(it) }
            storePassword = signingValue("community", "storePassword")
            keyAlias = signingValue("community", "keyAlias")
            keyPassword = signingValue("community", "keyPassword")
        }
        create("esim9") {
            signingValue("esim9", "storeFile")?.let { storeFile = file(it) }
            storePassword = signingValue("esim9", "storePassword")
            keyAlias = signingValue("esim9", "keyAlias")
            keyPassword = signingValue("esim9", "keyPassword")
        }
    }

    flavorDimensions += "version"

    productFlavors {
        create("privileged") {
            dimension = "version"
            manifestPlaceholders["appName"] = "NLPA Pro Rooted"
            if (hasSigningValues("esim9")) {
                signingConfig = signingConfigs.getByName("esim9")
            }

        }
        create("normal") {
            dimension = "version"
            applicationIdSuffix = ".std"
            manifestPlaceholders["appName"] = "NLPA Pro"
            if (hasSigningValues("esim9")) {
                signingConfig = signingConfigs.getByName("esim9")
            }

        }
        create("m") {
            dimension = "version"
            applicationIdSuffix = ".multi"
            manifestPlaceholders["appName"] = "NLPA M"
            if (hasSigningValues("esim9")) {
                signingConfig = signingConfigs.getByName("esim9")
            }

        }
        // Separate package: a five-signer APK cannot update to a single lineage.
        create("lineage") {
            dimension = "version"
            applicationIdSuffix = ".multi.lineage"
            manifestPlaceholders["appName"] = "NLPA M Lineage (Experimental)"
            minSdk = 28
            // scripts/build.py signs the final APK with the lineage leaf only.
        }
        create("sekiu") {
            dimension = "version"
            applicationIdSuffix = ".sekiu"
            manifestPlaceholders["appName"] = "NLPA S"
            if (hasSigningValues("community")) {
                signingConfig = signingConfigs.getByName("community")
            }

        }
        create("store") {
            dimension = "version"
            applicationId = "ee.nekoko.nlpa"
            manifestPlaceholders["appName"] = "NLPA Pro"
            if (hasSigningValues("community")) {
                signingConfig = signingConfigs.getByName("community")
            }
        }
        create("community") {
            dimension = "version"
            applicationId = "ee.nekoko.nlpa2.sekiu"
            manifestPlaceholders["appName"] = "NLPA Pro Community"
            if (hasSigningValues("community")) {
                signingConfig = signingConfigs.getByName("community")
            }
        }
        // The lite edition; its Play app is signed with the 9eSIM key too.
        create("lite") {
            dimension = "version"
            applicationId = "ee.nekoko.lpa"
            manifestPlaceholders["appName"] = "NekokoLPA"
            if (hasSigningValues("esim9")) {
                signingConfig = signingConfigs.getByName("esim9")
            }
        }
        create("esim9") {
            dimension = "version"
            applicationId = "ee.nekoko.nlpa.flavor1"
            manifestPlaceholders["appName"] = "9eSIM"
            if (hasSigningValues("esim9")) {
                signingConfig = signingConfigs.getByName("esim9")
            }

        }

    }


    sourceSets {
        listOf("normal", "store", "privileged").forEach { flavor ->
            getByName(flavor) {
                res.setSrcDirs(listOf("../../../icons/icon-black-gold/android/res"))
            }
        }
        getByName("m") {
            res.setSrcDirs(listOf("../../../icons/icon-multi/android/res"))
        }
        getByName("lineage") {
            res.setSrcDirs(listOf("../../../icons/icon-multi/android/res"))
        }
        getByName("sekiu") {
            res.setSrcDirs(listOf("../../../icons/icon-sekiu/android/res"))
        }
        getByName("lite") {
            res.setSrcDirs(listOf("../../../icons/icon-blue/android/res"))
        }
        getByName("esim9") {
            res.setSrcDirs(listOf("../../../icons/icon-9esim-v2/android/res"))
        }

    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ee.nekoko.nlpa2"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        getByName("release") {
            isMinifyEnabled = false
            isShrinkResources = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            
            // Force version code to match flutter.versionCode, preventing ABI splitting logic from changing it
            applicationVariants.all {
                outputs.all {
                    (this as? com.android.build.gradle.internal.api.ApkVariantOutputImpl)?.versionCodeOverride = flutter.versionCode
                }
            }
        }
        debug {
            if (hasSigningValues("esim9")) {
                signingConfig = signingConfigs.getByName("esim9")
            }
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")

    // Only the `shell` user may open a QRTR socket, so the app asks Shizuku to
    // run a service there and takes the descriptor back over Binder.
    implementation("dev.rikka.shizuku:api:13.1.5")
    implementation("dev.rikka.shizuku:provider:13.1.5")

    testImplementation("junit:junit:4.13.2")
}
