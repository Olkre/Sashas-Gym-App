import javax.xml.parsers.DocumentBuilderFactory

plugins {
    alias(libs.plugins.sgym.android.library)
    alias(libs.plugins.sgym.android.compose)
}

android {
    namespace = "space.sgym.core.designsystem"
}

@CacheableTask
abstract class GenerateAppIcons : DefaultTask() {
    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val svgDirectory: DirectoryProperty

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @TaskAction
    fun generate() {
        val parser = DocumentBuilderFactory.newInstance().apply {
            setFeature("http://apache.org/xml/features/disallow-doctype-decl", true)
        }.newDocumentBuilder()
        // The web-only sf- and sym- sets use different viewports and stroke paths.
        val icons = svgDirectory.get().asFile.listFiles { file ->
            file.extension == "svg" && !file.name.startsWith("sf-") && !file.name.startsWith("sym-")
        }.orEmpty().sortedBy { it.name }
        check(icons.isNotEmpty()) { "No shared SGym icon SVGs found" }
        val output = outputDirectory.file("space/sgym/core/designsystem/GeneratedAppIcons.kt").get().asFile
        output.parentFile.mkdirs()
        output.writeText(buildString {
            appendLine("// Generated from the SVGs used by the SGym web app.")
            appendLine("package space.sgym.core.designsystem")
            appendLine()
            appendLine("internal object GeneratedAppIcons {")
            for (icon in icons) {
                val svg = parser.parse(icon).documentElement
                check(svg.tagName == "svg" && svg.getAttribute("viewBox") == "0 0 192 192") {
                    "Expected a 192 × 192 SVG for ${icon.name}"
                }
                val paths = svg.getElementsByTagName("path")
                check(paths.length == 1) { "Expected a single traced path in ${icon.name}" }
                val path = paths.item(0) as org.w3c.dom.Element
                val data = path.getAttribute("d")
                check(path.getAttribute("fill-rule") == "evenodd" && data.matches(Regex("[MmLlCcZz0-9., +\\-]+"))) {
                    "Unsupported traced path in ${icon.name}"
                }
                val name = icon.nameWithoutExtension.split('-').joinToString("") { it.replaceFirstChar(Char::uppercaseChar) }
                appendLine("    val $name by lazy { tracedAppIcon(\"$name\", \"$data\") }")
            }
            appendLine("}")
        })
    }
}

val generateAppIcons = tasks.register<GenerateAppIcons>("generateAppIcons") {
    svgDirectory.set(rootProject.layout.projectDirectory.dir("../web/src/components/icons/glyphs"))
    outputDirectory.set(layout.buildDirectory.dir("generated/appIcons"))
}

androidComponents.onVariants { variant ->
    requireNotNull(variant.sources.kotlin).addGeneratedSourceDirectory(generateAppIcons, GenerateAppIcons::outputDirectory)
}

dependencies {
    api(projects.core.model)
    implementation(libs.androidx.compose.material.icons.core)
    api(libs.androidx.compose.foundation)
    api(libs.androidx.compose.material3)
    api(libs.androidx.compose.ui)
}
