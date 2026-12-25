plugins {
    alias(libs.plugins.sgym.android.library)
    alias(libs.plugins.sgym.hilt)
    alias(libs.plugins.kotlin.serialization)
}

android {
    namespace = "space.sgym.core.data"
}

dependencies {
    api(projects.core.model)
    api(libs.kotlinx.coroutines.core)
    implementation(projects.core.convex)
    implementation(projects.core.database)
    implementation(libs.posthog.android)
    implementation(libs.androidx.datastore.preferences)
    implementation(libs.androidx.work.runtime)
    implementation(libs.androidx.hilt.work)
    ksp(libs.androidx.hilt.compiler)
    testImplementation(libs.kotlinx.coroutines.test)
}
