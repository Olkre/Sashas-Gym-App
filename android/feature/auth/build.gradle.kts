plugins {
    alias(libs.plugins.sgym.android.feature)
}

android {
    namespace = "space.sgym.feature.auth"
}

dependencies {
    implementation(libs.androidx.activity.compose)
    // Sign in with Google through Credential Manager.
    implementation(libs.androidx.credentials)
    implementation(libs.androidx.credentials.play.services.auth)
    implementation(libs.googleid)
}
