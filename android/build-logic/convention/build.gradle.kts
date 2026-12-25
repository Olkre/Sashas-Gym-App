plugins {
    `kotlin-dsl`
}

group = "space.sgym.buildlogic"

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

dependencies {
    compileOnly(libs.android.gradle.plugin)
    compileOnly(libs.kotlin.gradle.plugin)
    compileOnly(libs.compose.gradle.plugin)
    compileOnly(libs.ksp.gradle.plugin)
}

tasks {
    validatePlugins {
        enableStricterValidation = true
        failOnWarning = true
    }
}

gradlePlugin {
    plugins {
        register("androidApplication") {
            id = libs.plugins.sgym.android.application.get().pluginId
            implementationClass = "space.sgym.buildlogic.AndroidApplicationConventionPlugin"
        }
        register("androidLibrary") {
            id = libs.plugins.sgym.android.library.get().pluginId
            implementationClass = "space.sgym.buildlogic.AndroidLibraryConventionPlugin"
        }
        register("androidCompose") {
            id = libs.plugins.sgym.android.compose.get().pluginId
            implementationClass = "space.sgym.buildlogic.AndroidComposeConventionPlugin"
        }
        register("androidFeature") {
            id = libs.plugins.sgym.android.feature.get().pluginId
            implementationClass = "space.sgym.buildlogic.AndroidFeatureConventionPlugin"
        }
        register("hilt") {
            id = libs.plugins.sgym.hilt.get().pluginId
            implementationClass = "space.sgym.buildlogic.HiltConventionPlugin"
        }
        register("jvmLibrary") {
            id = libs.plugins.sgym.jvm.library.get().pluginId
            implementationClass = "space.sgym.buildlogic.JvmLibraryConventionPlugin"
        }
    }
}
