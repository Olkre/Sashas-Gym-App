plugins {
    alias(libs.plugins.sgym.android.library)
    alias(libs.plugins.sgym.hilt)
    alias(libs.plugins.room)
}

android {
    namespace = "space.sgym.core.database"
}

room {
    // Exported schemas let future migrations be tested. Commit this folder.
    schemaDirectory("$projectDir/schemas")
}

dependencies {
    implementation(projects.core.convex)
    implementation(libs.androidx.room.runtime)
    api(libs.androidx.room.ktx)
    ksp(libs.androidx.room.compiler)
    implementation(libs.kotlinx.coroutines.core)
}
