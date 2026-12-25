package space.sgym.feature.workout

import android.content.SharedPreferences
import android.view.HapticFeedbackConstants
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import space.sgym.core.model.WeightUnit.KG
import space.sgym.core.model.WeightUnit.LB

class PlateLoadTest {
    @Test
    fun undoRemovesTheLastPairEvenWhenTheSleeveIsSorted() {
        val initial = PlateLoad.preview(LB, 185.0)
        assertEquals(listOf(45.0, 25.0), initial.pairs)
        assertEquals(70.0, initial.side, 0.0)
        val heavier = initial.add(45.0)
        assertEquals(275.0, heavier.total, 0.0)
        assertEquals(initial, heavier.undo())
        assertEquals(45.0, heavier.clear().total, 0.0)
        assertEquals(heavier, heavier.clear().undo())
    }

    @Test
    fun opensOnTheSetsCurrentWeight() {
        val load = PlateLoad.preview(LB, 135.0)
        assertEquals(listOf(45.0), load.pairs)
        assertEquals(45.0, load.side, 0.0)
        assertEquals(135.0, load.total, 0.0)
        assertEquals(45.0, PlateLoad.preview(LB, 0.0).total, 0.0)
        assertEquals(emptyList<Double>(), PlateLoad.preview(LB, 30.0).pairs)
        assertEquals(0.0, PlateLoad.preview(LB, 0.0, 0.0).total, 0.0)
        assertEquals(listOf(25.0, 15.0), PlateLoad.preview(KG, 100.0).pairs)
    }

    @Test
    fun removingOnePairIsUndoable() {
        val load = PlateLoad.preview(LB, 275.0)
        assertFalse(load.canUndo)
        val less = load.remove(45.0)
        assertEquals(listOf(45.0, 25.0), less.pairs)
        assertEquals(less, less.remove(10.0))
        assertEquals(load, less.undo())
        val nearLimit = PlateLoad.preview(LB, 999.0, 0.0).clear().selectBar(45.0)
        assertFalse(nearLimit.canUndo)
    }

    @Test
    fun metricChangePlatesSurvivePoundStorageAndBarChanges() {
        val load = PlateLoad.preview(KG, KG.fromLb(137.79))
        assertEquals(listOf(20.0, 1.25), load.pairs)
        val lighter = load.selectBar(15.0)
        assertEquals(57.5, lighter.total, 0.0)
        assertEquals(126.7658, KG.toLb(lighter.total), 0.001)
    }

    @Test
    fun roundsOnceAndRespectsThePreferredBar() {
        assertEquals(45.0, PlateLoad.preview(LB, 10.0).total, 0.0)
        assertEquals(10.0, PlateLoad.preview(LB, 10.0, 0.0).total, 0.0)
        assertEquals(47.5, PlateLoad.preview(LB, 46.25).total, 0.0)
        assertEquals(20.0, PlateLoad.preview(KG, 0.0, -5.0).bar, 0.0)
        assertEquals(20.0, PlateLoad.preview(KG, 0.0, 500.0).bar, 0.0)
        assertEquals(12.5, PlateLoad.preview(KG, 0.0, 12.5).bar, 0.0)
        assertEquals(141.0, PlateLoad.preview(LB, 141.0, 51.0).total, 0.0)
        assertEquals(listOf(45.0), PlateLoad.preview(LB, 141.0, 51.0).pairs)
    }

    @Test
    fun customBarWeightsAndParsingWorkAcrossPresetsAndLimits() {
        val initial = PlateLoad.preview(LB, 195.0)
        assertFalse(initial.isCustomBar)
        val custom = initial.selectBar(55.0)
        assertEquals(55.0, custom.bar, 0.0)
        assertTrue(custom.isCustomBar)
        assertEquals(205.0, custom.total, 0.0)
        assertFalse(custom.selectBar(45.0).isCustomBar)
        assertEquals(55.0, custom.selectBar(-5.0).bar, 0.0)
        assertEquals(55.0, custom.selectBar(Double.POSITIVE_INFINITY).bar, 0.0)
        assertEquals(55.0, custom.selectBar(950.0).bar, 0.0)

        assertEquals(55.0, PlateLoad.parseBarInput("55")!!, 0.0)
        assertEquals(12.5, PlateLoad.parseBarInput(" 12,5 ")!!, 0.0)
        assertEquals(0.0, PlateLoad.parseBarInput("0")!!, 0.0)
        assertNull(PlateLoad.parseBarInput(""))
        assertNull(PlateLoad.parseBarInput("-10"))
        assertNull(PlateLoad.parseBarInput("abc"))
    }

    @Test
    fun remembersBarWeightPerExerciseWithoutCrossContaminating() {
        val prefs = InMemorySharedPreferences()
        assertNull(PlateBarStore.preferredBar(prefs, LB, smith = false, exerciseId = "heck-squat"))

        PlateBarStore.savePreferredBar(prefs, 55.0, LB, smith = false, exerciseId = "heck-squat")
        PlateBarStore.savePreferredBar(prefs, 35.0, LB, smith = false, exerciseId = "bench-press")
        PlateBarStore.savePreferredBar(prefs, 22.5, KG, smith = false, exerciseId = "metric-squat")

        assertEquals(55.0, PlateBarStore.preferredBar(prefs, LB, smith = false, exerciseId = "heck-squat")!!, 0.0)
        assertEquals(35.0, PlateBarStore.preferredBar(prefs, LB, smith = false, exerciseId = "bench-press")!!, 0.0)
        assertEquals(22.5, PlateBarStore.preferredBar(prefs, KG, smith = false, exerciseId = "metric-squat")!!, 0.0)
        assertNull(PlateBarStore.preferredBar(prefs, LB, smith = false, exerciseId = "deadlift"))

        assertEquals(24.95, PlateBarStore.preferredBar(prefs, KG, smith = false, exerciseId = "heck-squat")!!, 0.0)

        PlateBarStore.savePreferredBar(prefs, 25.0, LB, smith = false, exerciseId = null)
        assertEquals(55.0, PlateBarStore.preferredBar(prefs, LB, smith = false, exerciseId = "heck-squat")!!, 0.0)
        assertEquals(25.0, PlateBarStore.preferredBar(prefs, LB, smith = false, exerciseId = "deadlift")!!, 0.0)

        // Legacy integer values stored before decimal/custom support remain readable.
        prefs.edit().putInt(PlateBarStore.globalKey(LB, smith = true), 15).apply()
        assertEquals(15.0, PlateBarStore.preferredBar(prefs, LB, smith = true, exerciseId = "smith-squat")!!, 0.0)
    }

    @Test
    fun neitherPlateNorBarChangesCanExceedTheRuler() {
        for (unit in listOf(LB, KG)) {
            val load = PlateLoad.preview(unit, unit.fromLb(999.0), 0.0)
            assertEquals(if (unit == LB) 997.5 else 452.5, load.total, 0.0)
            assertFalse(load.canAdd(1.25))
            assertEquals(load, load.add(1.25))
            assertEquals(load, load.selectBar(15.0))
        }
    }

    @Test
    fun everyPlateActionHasItsOwnFeedbackOnEveryAndroidVersion() {
        for (sdk in listOf(29, 30, 33, 34, 36)) {
            val feel = PlateHaptic.entries.map { it.constant(sdk) }
            assertEquals("sdk $sdk", PlateHaptic.entries.size, feel.toSet().size)
        }
        assertEquals(HapticFeedbackConstants.KEYBOARD_TAP, PlateHaptic.ADD.constant(29))
        assertEquals(HapticFeedbackConstants.CLOCK_TICK, PlateHaptic.REMOVE.constant(36))
        assertEquals(HapticFeedbackConstants.LONG_PRESS, PlateHaptic.CLEAR.constant(29))
    }

    @Test
    fun newerHapticsOnlyAppearWhereTheyAreSupported() {
        assertEquals(HapticFeedbackConstants.CONTEXT_CLICK, PlateHaptic.UNDO.constant(33))
        assertEquals(HapticFeedbackConstants.SEGMENT_TICK, PlateHaptic.UNDO.constant(34))
        assertEquals(HapticFeedbackConstants.VIRTUAL_KEY, PlateHaptic.USE.constant(29))
        assertEquals(HapticFeedbackConstants.CONFIRM, PlateHaptic.USE.constant(30))
        assertEquals(HapticFeedbackConstants.REJECT, PlateHaptic.BLOCKED.constant(30))
    }
}

private class InMemorySharedPreferences : SharedPreferences {
    private val store = mutableMapOf<String, Any?>()
    override fun getAll(): Map<String, *> = store.toMap()
    override fun getString(key: String?, defValue: String?): String? = store[key] as? String ?: defValue
    override fun getStringSet(key: String?, defValues: MutableSet<String>?): MutableSet<String>? = defValues
    override fun getInt(key: String?, defValue: Int): Int = store[key] as? Int ?: defValue
    override fun getLong(key: String?, defValue: Long): Long = store[key] as? Long ?: defValue
    override fun getFloat(key: String?, defValue: Float): Float = store[key] as? Float ?: defValue
    override fun getBoolean(key: String?, defValue: Boolean): Boolean = store[key] as? Boolean ?: defValue
    override fun contains(key: String?): Boolean = store.containsKey(key)
    override fun edit(): SharedPreferences.Editor = object : SharedPreferences.Editor {
        private val pending = mutableMapOf<String, Any?>()
        private var cleared = false
        override fun putString(key: String?, value: String?) = apply { if (key != null) pending[key] = value }
        override fun putStringSet(key: String?, values: MutableSet<String>?) = this
        override fun putInt(key: String?, value: Int) = apply { if (key != null) pending[key] = value }
        override fun putLong(key: String?, value: Long) = apply { if (key != null) pending[key] = value }
        override fun putFloat(key: String?, value: Float) = apply { if (key != null) pending[key] = value }
        override fun putBoolean(key: String?, value: Boolean) = apply { if (key != null) pending[key] = value }
        override fun remove(key: String?) = apply { if (key != null) pending[key] = null }
        override fun clear() = apply { cleared = true; pending.clear() }
        override fun commit(): Boolean { apply(); return true }
        override fun apply() {
            if (cleared) store.clear()
            pending.forEach { (k, v) -> if (v == null) store.remove(k) else store[k] = v }
        }
    }
    override fun registerOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) {}
    override fun unregisterOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) {}
}
