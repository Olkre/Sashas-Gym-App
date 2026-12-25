plugins {
    alias(libs.plugins.sgym.android.feature)
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "space.sgym.feature.workout"
}

dependencies {
    api(libs.androidx.navigation3.runtime)
    implementation(libs.kotlinx.serialization.core)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.core.ktx)
}
