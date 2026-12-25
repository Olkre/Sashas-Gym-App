import java.util.Properties

plugins {
    alias(libs.plugins.sgym.android.application)
    alias(libs.plugins.sgym.android.compose)
    alias(libs.plugins.sgym.hilt)
    alias(libs.plugins.baselineprofile)
}

// Upload-key signing for Play. android/keystore.properties is never committed; CI writes it
// from secrets (see .github/workflows/android-play-internal.yml). Without it, release builds
// fall back to the debug key so they still install locally.
val keystoreProperties = Properties().apply {
    rootProject.file("keystore.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}
val hasUploadKey = keystoreProperties.getProperty("storeFile") != null

// Play rejects a version code it has already seen, so CI passes -Psgym.versionCode=N.
val sgymVersionCode: Int = providers.gradleProperty("sgym.versionCode").orNull?.toInt() ?: 1

android {
    namespace = "space.sgym.android"

    defaultConfig {
        applicationId = "com.sgym.app"
        versionCode = sgymVersionCode
        versionName = "0.1.2"

        // The Convex client ships native code for these ABIs only. Filtering keeps
        // JNA's extra ABIs out and avoids installing on devices it can't run on.
        ndk.abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64")
    }

    signingConfigs {
        if (hasUploadKey) {
            create("release") {
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
        }
        release {
            // R8 full mode: shrink, optimize and obfuscate code; strip unused resources.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            // Signed with the upload key when keystore.properties exists, otherwise with the
            // debug key so release builds still install locally.
            signingConfig = signingConfigs.getByName(if (hasUploadKey) "release" else "debug")
        }
    }

    packaging {
        resources.excludes += "/META-INF/{AL2.0,LGPL2.1}"
    }
}

baselineProfile {
    // Profiles are generated on demand and committed under src/release/generated.
    automaticGenerationDuringBuild = false
    dexLayoutOptimization = true
}

dependencies {
    implementation(projects.core.designsystem)
    implementation(projects.core.data)
    implementation(projects.core.convex)
    implementation(projects.feature.auth)
    implementation(projects.feature.coach)
    implementation(projects.feature.exercises)
    implementation(projects.feature.history)
    implementation(projects.feature.home)
    implementation(projects.feature.settings)
    implementation(projects.feature.workout)

    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.core.splashscreen)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.navigation3.runtime)
    implementation(libs.androidx.navigation3.ui)
    implementation(libs.androidx.lifecycle.viewmodel.navigation3)
    implementation(libs.androidx.profileinstaller)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.material.icons.core)
    implementation(libs.androidx.work.runtime)
    implementation(libs.androidx.hilt.work)
    implementation(libs.posthog.android)

    baselineProfile(projects.baselineprofile)

    testImplementation(libs.junit4)
    androidTestImplementation(libs.androidx.test.ext.junit)
    androidTestImplementation(libs.androidx.compose.ui.test.junit4)
    debugImplementation(libs.androidx.compose.ui.test.manifest)
}
