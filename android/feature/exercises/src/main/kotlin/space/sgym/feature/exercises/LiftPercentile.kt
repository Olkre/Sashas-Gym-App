package space.sgym.feature.exercises

import android.net.Uri
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.text.NumberFormat
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.runInterruptible
import org.json.JSONObject
import space.sgym.core.model.BodyWeightEntry
import space.sgym.core.model.WeightUnit

internal enum class PercentilePopulation(val label: String, val key: String, val source: String, val wire: String) {
    GYM("Gym lifters", "gym", "Symmetric Strength (self-reported)", "self_reported_gym"),
    COMPETITION("Raw powerlifting meets", "verified", "OpenPowerlifting (judged meet results)", "verified_competition"),
}

/**
 * What the account already knows, used to prefill the sheet: the profile's body-map
 * anatomy (`users:me` `gender`, the only sex-like field the profile stores) and the
 * latest weigh-in (`home:weightProgress`). The app stores no birthday or age.
 */
internal data class PercentileProfile(val sex: String? = null, val bodyWeightLb: Double? = null) {
    /** The latest weigh-in in [unit], as shown in the field. */
    fun bodyWeightText(unit: WeightUnit, locale: Locale = Locale.getDefault()): String =
        bodyWeightLb?.let {
            NumberFormat.getNumberInstance(locale).apply {
                maximumFractionDigits = 2
                isGroupingUsed = false
            }.format(unit.fromLb(it))
        }.orEmpty()

    companion object {
        fun from(gender: String?, entries: List<BodyWeightEntry>): PercentileProfile = PercentileProfile(
            sex = gender?.trim()?.lowercase(Locale.ROOT)?.takeIf { it == "female" || it == "male" },
            bodyWeightLb = entries.maxByOrNull { it.recordedAt }?.weightLb?.takeIf { it.isFinite() && it > 0 },
        )
    }
}

internal data class LiftPercentile(val slug: String) {
    val includesBodyWeight: Boolean get() = slug in listOf("pull-up", "chin-up", "dip")
    val hasCompetition: Boolean get() = slug in listOf("squat", "bench-press", "deadlift")

    data class Result(val percentile: Double, val sampleSize: Int)

    suspend fun compare(
        population: PercentilePopulation,
        sex: String,
        bodyWeight: Double,
        maxWeight: Double,
        unit: WeightUnit,
        age: Int?,
    ): Result? = coroutineScope {
        val endpoint = Uri.parse(ENDPOINT).buildUpon()
            .appendQueryParameter("lift", slug)
            .appendQueryParameter("sex", sex)
            .appendQueryParameter("bw", bodyWeight.toString())
            .appendQueryParameter("e1rm", maxWeight.toString())
            .appendQueryParameter("unit", unit.symbol)
        val allAgesUrl = endpoint.build().toString()
        if (population != PercentilePopulation.GYM || age == null) {
            return@coroutineScope fetch(allAgesUrl, population)
        }
        val baseline = async { fetch(allAgesUrl, population) }
        val ranked = fetch(endpoint.appendQueryParameter("age", age.toString()).build().toString(), population)
        val allAges = baseline.await()
        // The provider can silently return the all-ages cohort when age data is sparse.
        ranked?.takeIf { allAges != null && it.sampleSize < allAges.sampleSize }
    }

    private suspend fun fetch(url: String, population: PercentilePopulation): Result? = runInterruptible(Dispatchers.IO) {
        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 6_000
            connection.readTimeout = 6_000
            connection.instanceFollowRedirects = false
            if (connection.responseCode !in 200..299) throw IOException("Strength percentile lookup failed")
            val response = JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
            if (!response.optBoolean("success")) throw IOException("Invalid strength percentile response")
            val cohort = response.optJSONObject(population.key) ?: return@runInterruptible null
            val percentile = cohort.optDouble("percentile")
            val samples = cohort.optInt("sample_size")
            if (cohort.optString("population") != population.wire || percentile !in 0.0..100.0 || samples <= 0) {
                return@runInterruptible null
            }
            Result(percentile, samples)
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        private const val ENDPOINT = "https://fitnessvolt.com/wp-json/rpe-training/v1/public/rank"
        const val ATTRIBUTION = "https://fitnessvolt.com/strength-standards/strength-data/"
        private val whitespace = Regex("\\s+")

        fun forExercise(name: String, equipment: String): LiftPercentile? {
            val normalized = name.trim().lowercase(Locale.ROOT).replace(whitespace, " ")
            if (equipment == "calisthenics" || equipment == "general") {
                val bodyweight = when (normalized.replace('-', ' ')) {
                    "pull up", "pull ups", "pullup", "pullups", "weighted pull up", "weighted pull ups" -> "pull-up"
                    "chin up", "chin ups", "chinup", "chinups", "weighted chin up", "weighted chin ups" -> "chin-up"
                    "dip", "dips", "weighted dip", "weighted dips", "parallel bar dips" -> "dip"
                    else -> null
                }
                if (bodyweight != null) return LiftPercentile(bodyweight)
            }
            if (equipment != "barbell" && equipment != "general") return null
            return when (normalized.removePrefix("barbell ")) {
                "squat", "back squat" -> LiftPercentile("squat")
                "bench press", "flat bench press" -> LiftPercentile("bench-press")
                "deadlift", "conventional deadlift" -> LiftPercentile("deadlift")
                "front squat" -> LiftPercentile("front-squat")
                "sumo deadlift" -> LiftPercentile("sumo-deadlift")
                "power clean" -> LiftPercentile("power-clean")
                "incline bench press" -> LiftPercentile("incline-bench-press")
                "overhead press", "standing overhead press", "military press" -> LiftPercentile("overhead-press")
                "push press" -> LiftPercentile("push-press")
                "snatch press" -> LiftPercentile("snatch-press")
                "pendlay row" -> LiftPercentile("pendlay-row")
                else -> null
            }
        }
    }
}
