package space.sgym.core.designsystem

import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.annotation.DrawableRes
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder

/**
 * The Convex deployment URL (`https://<name>.convex.cloud`), used to load
 * AI-generated icons from its `/exercise-icon` HTTP route. Null hides them.
 */
val LocalConvexDeploymentUrl = staticCompositionLocalOf<String?> { null }

/** Where an exercise's icon comes from, mirroring iOS `FWExerciseIcon.source`. */
sealed interface ExerciseIconSource {
    data class Bundled(@DrawableRes val res: Int) : ExerciseIconSource
    data class Generated(val jobId: String) : ExerciseIconSource
    data class Emoji(val text: String) : ExerciseIconSource
}

data class ExerciseIconItem(
    val key: String,
    val label: String,
    @DrawableRes val res: Int,
)

object ExerciseIcons {
    /** Bundled icons, keyed by the iOS asset name after `ExerciseIcons/`. */
    val bundled: Map<String, Int> = mapOf(
        "absmachine" to R.drawable.exercise_icon_absmachine,
        "barbell" to R.drawable.exercise_icon_barbell,
        "barbellrow" to R.drawable.exercise_icon_barbellrow,
        "bench" to R.drawable.exercise_icon_bench,
        "benchpress" to R.drawable.exercise_icon_benchpress,
        "bodyweight" to R.drawable.exercise_icon_bodyweight,
        "bouldering" to R.drawable.exercise_icon_bouldering,
        "cable" to R.drawable.exercise_icon_cable,
        "cablelateralraise" to R.drawable.exercise_icon_cablelateralraise,
        "cablerow" to R.drawable.exercise_icon_cablerow,
        "calfextensionmachine" to R.drawable.exercise_icon_calfextensionmachine,
        "dipstation" to R.drawable.exercise_icon_dipstation,
        "facepull" to R.drawable.exercise_icon_facepull,
        "forearmbarbellcurl" to R.drawable.exercise_icon_forearmbarbellcurl,
        "glutelift" to R.drawable.exercise_icon_glutelift,
        "hammercurl" to R.drawable.exercise_icon_hammercurl,
        "hipabductionadduction" to R.drawable.exercise_icon_hipabductionadduction,
        "inclinedumbbellpress" to R.drawable.exercise_icon_inclinedumbbellpress,
        "kettlebell" to R.drawable.exercise_icon_kettlebell,
        "kneelingsinglecablelatpulldown" to R.drawable.exercise_icon_kneelingsinglecablelatpulldown,
        "lateraldumbbellraise" to R.drawable.exercise_icon_lateraldumbbellraise,
        "latpulldown" to R.drawable.exercise_icon_latpulldown,
        "legcurl" to R.drawable.exercise_icon_legcurl,
        "legextension" to R.drawable.exercise_icon_legextension,
        "legpress" to R.drawable.exercise_icon_legpress,
        "machine" to R.drawable.exercise_icon_machine,
        "overheadpress" to R.drawable.exercise_icon_overheadpress,
        "pecdeck" to R.drawable.exercise_icon_pecdeck,
        "pullupbar" to R.drawable.exercise_icon_pullupbar,
        "seatedoverheadshoulderpress" to R.drawable.exercise_icon_seatedoverheadshoulderpress,
        "singlearmdumbbellpreachercurl" to R.drawable.exercise_icon_singlearmdumbbellpreachercurl,
        "singlearmmtsrow" to R.drawable.exercise_icon_singlearmmtsrow,
        "smithmachine" to R.drawable.exercise_icon_smithmachine,
        "squat" to R.drawable.exercise_icon_squat,
        "stretch" to R.drawable.exercise_icon_stretch,
        "tricepoverheadextension" to R.drawable.exercise_icon_tricepoverheadextension,
        "weightedhangs" to R.drawable.exercise_icon_weightedhangs,
    )

    /** Complete catalog of bundled icons with readable labels matching iOS. */
    val allBundledIcons: List<ExerciseIconItem> = listOf(
        ExerciseIconItem("absmachine", "Abs machine", R.drawable.exercise_icon_absmachine),
        ExerciseIconItem("barbell", "Barbell", R.drawable.exercise_icon_barbell),
        ExerciseIconItem("barbellrow", "Barbell row", R.drawable.exercise_icon_barbellrow),
        ExerciseIconItem("bench", "Bench", R.drawable.exercise_icon_bench),
        ExerciseIconItem("benchpress", "Bench press", R.drawable.exercise_icon_benchpress),
        ExerciseIconItem("bodyweight", "Bodyweight", R.drawable.exercise_icon_bodyweight),
        ExerciseIconItem("bouldering", "Bouldering", R.drawable.exercise_icon_bouldering),
        ExerciseIconItem("cable", "Cable", R.drawable.exercise_icon_cable),
        ExerciseIconItem("cablelateralraise", "Cable lateral raise", R.drawable.exercise_icon_cablelateralraise),
        ExerciseIconItem("cablerow", "Cable row", R.drawable.exercise_icon_cablerow),
        ExerciseIconItem("calfextensionmachine", "Calf extension machine", R.drawable.exercise_icon_calfextensionmachine),
        ExerciseIconItem("dipstation", "Dip station", R.drawable.exercise_icon_dipstation),
        ExerciseIconItem("facepull", "Face pull", R.drawable.exercise_icon_facepull),
        ExerciseIconItem("forearmbarbellcurl", "Forearm barbell curl", R.drawable.exercise_icon_forearmbarbellcurl),
        ExerciseIconItem("glutelift", "Glute lift", R.drawable.exercise_icon_glutelift),
        ExerciseIconItem("hammercurl", "Hammer curl", R.drawable.exercise_icon_hammercurl),
        ExerciseIconItem("hipabductionadduction", "Hip abduction/adduction", R.drawable.exercise_icon_hipabductionadduction),
        ExerciseIconItem("inclinedumbbellpress", "Incline dumbbell press", R.drawable.exercise_icon_inclinedumbbellpress),
        ExerciseIconItem("kettlebell", "Kettlebell", R.drawable.exercise_icon_kettlebell),
        ExerciseIconItem("kneelingsinglecablelatpulldown", "Single-cable lat pulldown", R.drawable.exercise_icon_kneelingsinglecablelatpulldown),
        ExerciseIconItem("lateraldumbbellraise", "Lateral dumbbell raise", R.drawable.exercise_icon_lateraldumbbellraise),
        ExerciseIconItem("latpulldown", "Lat pulldown", R.drawable.exercise_icon_latpulldown),
        ExerciseIconItem("legcurl", "Leg curl", R.drawable.exercise_icon_legcurl),
        ExerciseIconItem("legextension", "Leg extension", R.drawable.exercise_icon_legextension),
        ExerciseIconItem("legpress", "Leg press", R.drawable.exercise_icon_legpress),
        ExerciseIconItem("machine", "Machine", R.drawable.exercise_icon_machine),
        ExerciseIconItem("overheadpress", "Overhead press", R.drawable.exercise_icon_overheadpress),
        ExerciseIconItem("pecdeck", "Pec deck", R.drawable.exercise_icon_pecdeck),
        ExerciseIconItem("pullupbar", "Pull-up bar", R.drawable.exercise_icon_pullupbar),
        ExerciseIconItem("seatedoverheadshoulderpress", "Seated overhead press", R.drawable.exercise_icon_seatedoverheadshoulderpress),
        ExerciseIconItem("singlearmdumbbellpreachercurl", "Preacher curl", R.drawable.exercise_icon_singlearmdumbbellpreachercurl),
        ExerciseIconItem("singlearmmtsrow", "Single-arm MTS row", R.drawable.exercise_icon_singlearmmtsrow),
        ExerciseIconItem("smithmachine", "Smith machine", R.drawable.exercise_icon_smithmachine),
        ExerciseIconItem("squat", "Squat", R.drawable.exercise_icon_squat),
        ExerciseIconItem("stretch", "Stretch / Cardio", R.drawable.exercise_icon_stretch),
        ExerciseIconItem("tricepoverheadextension", "Tricep overhead extension", R.drawable.exercise_icon_tricepoverheadextension),
        ExerciseIconItem("weightedhangs", "Weighted hangs", R.drawable.exercise_icon_weightedhangs),
    )

    /** Shown when nothing else fits (iOS uses the `dumbbell.fill` symbol). */
    private val fallback = ExerciseIconSource.Bundled(R.drawable.exercise_icon_barbell)

    /** SF Symbols iOS may store or pick, mapped to the closest bundled icon. */
    private val symbols = mapOf(
        "figure.run" to "stretch",
        "figure.walk" to "stretch",
        "figure.outdoor.cycle" to "stretch",
        "figure.strengthtraining.traditional" to "barbell",
    )

    fun source(icon: String?, name: String, type: String?): ExerciseIconSource {
        val value = icon?.trim()?.takeIf { it.isNotEmpty() }
        if (value != null) {
            if (value.startsWith(GENERATED)) return ExerciseIconSource.Generated(value.removePrefix(GENERATED))
            if (value.length <= 8 && value.none { it.code < 128 }) return ExerciseIconSource.Emoji(value)
            bundled(value)?.let { return it }
        }
        return defaultIcon(name, type)?.let(::bundled) ?: fallback
    }

    private fun bundled(name: String): ExerciseIconSource? {
        val key = symbols[name] ?: name.removePrefix("ExerciseIcons/").let { if (it == "cardio") "stretch" else it }
        return bundled[key]?.let { ExerciseIconSource.Bundled(it) }
    }

    /** Same name and type rules as iOS `FWExerciseIcon.defaultIcon`. */
    fun defaultIcon(title: String, type: String?): String? {
        val t = title.lowercase()
        return when {
            "bench" in t -> "benchpress"
            "overhead" in t -> "tricepoverheadextension"
            "tricep" in t || "pushdown" in t -> "tricepoverheadextension"
            "lat pull" in t || "pulldown" in t -> "latpulldown"
            "barbell row" in t -> "barbellrow"
            "cable row" in t || "seated row" in t -> "cablerow"
            "cable lateral" in t || "lateral raise" in t -> "cablelateralraise"
            "cable" in t -> "cable"
            "face pull" in t -> "facepull"
            "pec deck" in t || "fly" in t -> "pecdeck"
            "dip" in t -> "dipstation"
            "curl" in t -> "hammercurl"
            "squat" in t -> "squat"
            "leg press" in t -> "legpress"
            "leg extension" in t -> "legextension"
            "leg curl" in t || "hamstring" in t -> "legcurl"
            "smith" in t -> "smithmachine"
            "barbell" in t || "deadlift" in t -> "barbell"
            "pull-up" in t || "chin-up" in t -> "pullupbar"
            "push-up" in t || "bodyweight" in t -> "bodyweight"
            "abs" in t || "crunch" in t -> "absmachine"
            "run" in t || "treadmill" in t -> "figure.run"
            "walk" in t -> "figure.walk"
            "cycle" in t || "bike" in t -> "figure.outdoor.cycle"
            "machine" in t -> "machine"
            else -> when (type?.lowercase()) {
                "barbell" -> "barbell"
                "cable" -> "cable"
                "machine" -> "machine"
                "smith" -> "smithmachine"
                "calisthenics" -> "bodyweight"
                "cardio" -> "figure.run"
                else -> null
            }
        }
    }

    /** iOS `FWExerciseIcon.color(for:)`: a stable per-name tint. */
    @Composable
    fun tint(title: String): Color {
        val index = title.sumOf { it.code } % LIGHT.size
        return if (isSystemInDarkTheme()) DARK[index] else LIGHT[index]
    }

    private const val GENERATED = "generated:"

    private val LIGHT = listOf(
        Color(0.039f, 0.588f, 0.039f), Color(0.07f, 0.55f, 0.59f), Color(0.47f, 0.32f, 0.77f),
        Color(0.85f, 0.44f, 0.16f), Color(0.20f, 0.46f, 0.85f), Color(0.80f, 0.26f, 0.46f),
    )
    private val DARK = listOf(
        Color(0.46f, 0.84f, 0.46f), Color(0.35f, 0.80f, 0.85f), Color(0.70f, 0.55f, 0.95f),
        Color(0.95f, 0.65f, 0.40f), Color(0.50f, 0.70f, 0.98f), Color(0.95f, 0.55f, 0.70f),
    )
}

private val generatedCache = LruCache<String, ImageBitmap>(64)

/** Loads a generated icon PNG, or returns null while it loads or if it fails. */
@Composable
internal fun rememberGeneratedIcon(jobId: String): ImageBitmap? {
    val deployment = LocalConvexDeploymentUrl.current ?: return null
    val url = remember(deployment, jobId) {
        deployment.trimEnd('/').replace(".convex.cloud", ".convex.site") +
            "/exercise-icon?id=" + URLEncoder.encode(jobId, "UTF-8")
    }
    var image by remember(url) { mutableStateOf(generatedCache.get(url)) }
    LaunchedEffect(url) {
        if (image != null) return@LaunchedEffect
        image = withContext(Dispatchers.IO) {
            runCatching {
                val connection = URL(url).openConnection() as HttpURLConnection
                try {
                    connection.connectTimeout = 10_000
                    connection.readTimeout = 10_000
                    if (connection.responseCode != 200) return@runCatching null
                    connection.inputStream.use { BitmapFactory.decodeStream(it) }?.asImageBitmap()
                } finally {
                    connection.disconnect()
                }
            }.getOrNull()
        }?.also { generatedCache.put(url, it) }
    }
    return image
}
