plugins {
    alias(libs.plugins.sgym.jvm.library)
    alias(libs.plugins.kotlin.serialization)
}

dependencies {
    // Workout drafts are stored on the device as JSON, so models are @Serializable.
    api(libs.kotlinx.serialization.core)
    // AuthRefresh.kt reads the JWT expiry and suspends between refresh retries.
    api(libs.kotlinx.coroutines.core)
    implementation(libs.kotlinx.serialization.json)
    testImplementation(libs.kotlinx.coroutines.test)
}
