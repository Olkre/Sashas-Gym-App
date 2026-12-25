package space.sgym.feature.workout

import android.content.SharedPreferences
import android.view.HapticFeedbackConstants
import kotlin.math.floor
import kotlin.math.roundToInt
import space.sgym.core.model.SetValueScrub
import space.sgym.core.model.WeightUnit

/** All amounts are in the display unit. Each entry is one matched pair, in tap order. */
internal data class PlateLoad(
    val unit: WeightUnit,
    val bar: Double,
    val pairs: List<Double> = emptyList(),
    val history: List<List<Double>> = emptyList(),
) {
    val sizes = if (unit == WeightUnit.LB) listOf(45.0, 35.0, 25.0, 10.0, 5.0, 2.5, 1.25)
        else listOf(25.0, 20.0, 15.0, 10.0, 5.0, 2.5, 1.25)
    val bars = if (unit == WeightUnit.LB) listOf(45.0, 35.0, 25.0, 15.0, 0.0)
        else listOf(20.0, 15.0, 10.0, 5.0, 0.0)
    val side = pairs.sum()
    val total = bar + 2 * side
    val isCustomBar get() = bar !in bars
    private val maximum = SetValueScrub.maximum(weightScrubKind(unit))
    val maxCustomBar get() = maxOf(0.0, floor(maxOf(0.0, maximum - 2 * side) * 100.0) / 100.0)

    fun canAdd(size: Double) = size in sizes && total + 2 * size <= maximum
    fun canSelect(weight: Double): Boolean {
        if (!weight.isFinite()) return false
        val normalized = normalizeBar(weight)
        return normalized >= 0.0 && normalized + 2 * side <= maximum
    }
    fun selectBar(weight: Double) = if (canSelect(weight)) copy(bar = normalizeBar(weight)) else this
    private fun edit(next: List<Double>) = copy(pairs = next, history = history + listOf(pairs))
    fun add(size: Double) = if (canAdd(size)) edit(pairs + size) else this
    fun remove(size: Double): PlateLoad {
        val index = pairs.lastIndexOf(size)
        return if (index < 0) this else edit(pairs.toMutableList().apply { removeAt(index) })
    }
    fun clear() = if (pairs.isEmpty()) this else edit(emptyList())

    // A heavier bar can make a previously valid load exceed the ruler.
    val canUndo get() = history.isNotEmpty() && bar + 2 * history.last().sum() <= maximum
    fun undo() = if (canUndo) copy(pairs = history.last(), history = history.dropLast(1)) else this

    companion object {
        fun normalizeBar(weight: Double) = (weight * 100.0).roundToInt() / 100.0

        fun parseBarInput(text: String): Double? {
            val cleaned = text.trim().replace(',', '.')
            if (cleaned.isEmpty()) return null
            val parsed = cleaned.toDoubleOrNull() ?: return null
            if (!parsed.isFinite() || parsed < 0.0) return null
            return normalizeBar(parsed)
        }

        fun preview(unit: WeightUnit, displayed: Double, preferredBar: Double? = null, smith: Boolean = false): PlateLoad {
            val defaultBar = if (smith) (if (unit == WeightUnit.LB) 15.0 else 7.5)
                else (if (unit == WeightUnit.LB) 45.0 else 20.0)
            val empty = PlateLoad(unit, defaultBar)
            val load = preferredBar?.let(empty::selectBar) ?: empty
            val plateTarget = maxOf(0.0, ((displayed - load.bar) / 2.5).roundToInt() * 2.5)
            var remaining = minOf(plateTarget, maxOf(0.0, load.maximum - load.bar))
            val plates = buildList {
                for (size in load.sizes) {
                    while (remaining + 1e-6 >= 2 * size) {
                        add(size)
                        remaining -= 2 * size
                    }
                }
            }
            return load.copy(pairs = plates)
        }
    }
}

internal object PlateBarStore {
    fun globalKey(unit: WeightUnit, smith: Boolean) =
        if (smith) "plateBar.smith.${unit.symbol}" else "plateBar.${unit.symbol}"

    fun preferredBar(prefs: SharedPreferences, unit: WeightUnit, smith: Boolean, exerciseId: String?): Double? {
        if (!exerciseId.isNullOrBlank()) {
            readBar(prefs, "plateBar.exercisePounds.$exerciseId")?.let { return PlateLoad.normalizeBar(unit.fromLb(it)) }
        }
        return readBar(prefs, globalKey(unit, smith))
    }

    fun savePreferredBar(prefs: SharedPreferences, bar: Double, unit: WeightUnit, smith: Boolean, exerciseId: String?) {
        if (!bar.isFinite()) return
        val normalized = PlateLoad.normalizeBar(bar)
        val maximum = SetValueScrub.maximum(weightScrubKind(unit))
        if (normalized < 0.0 || normalized > maximum) return
        val key = if (!exerciseId.isNullOrBlank()) "plateBar.exercisePounds.$exerciseId" else globalKey(unit, smith)
        val stored = if (!exerciseId.isNullOrBlank()) unit.toLb(normalized) else normalized
        prefs.edit().putString(key, stored.toString()).apply()
    }

    private fun readBar(prefs: SharedPreferences, key: String): Double? {
        val raw = prefs.all[key] ?: return null
        return when (raw) {
            is String -> raw.toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0.0 }
            is Number -> raw.toDouble().takeIf { it.isFinite() && it >= 0.0 }
            else -> null
        }
    }
}

/** What a plate-sheet action feels like; [constant] picks the closest `HapticFeedbackConstants` for the device. */
internal enum class PlateHaptic {
    ADD, REMOVE, UNDO, CLEAR, USE, BLOCKED;

    fun constant(sdk: Int): Int = when (this) {
        ADD -> HapticFeedbackConstants.KEYBOARD_TAP
        REMOVE -> HapticFeedbackConstants.CLOCK_TICK
        UNDO -> if (sdk >= 34) HapticFeedbackConstants.SEGMENT_TICK else HapticFeedbackConstants.CONTEXT_CLICK
        CLEAR -> HapticFeedbackConstants.LONG_PRESS
        USE -> if (sdk >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.VIRTUAL_KEY
        BLOCKED -> if (sdk >= 30) HapticFeedbackConstants.REJECT else HapticFeedbackConstants.TEXT_HANDLE_MOVE
    }
}
