plugins {
    alias(libs.plugins.sgym.android.feature)
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "space.sgym.feature.coach"
}

dependencies {
    implementation(libs.mlkit.text.recognition)
    implementation(libs.androidx.activity.compose)
    api(libs.androidx.navigation3.runtime)
    implementation(libs.kotlinx.serialization.json)
}
