package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class PlannedTargetsTest {
    private fun strength(reps: Int, lb: Double) = SetMetrics(MetricsKind.STRENGTH, reps = reps, weightLb = lb)

    @Test
    fun mergeAppendsNewTargets() {
        val incoming = listOf(strength(8, 100.0), strength(8, 110.0))
        assertEquals(incoming, PlannedTargets.merge(emptyList(), emptyList(), incoming))
    }

    @Test
    fun reimportingTheSamePlanAddsNothing() {
        val plan = listOf(strength(8, 100.0), strength(8, 110.0), strength(6, 120.0))
        // First set already logged, the other two still queued.
        val merged = PlannedTargets.merge(listOf(strength(8, 100.0)), plan.drop(1), plan)
        assertEquals(plan.drop(1), merged)
    }

    @Test
    fun repeatedTargetsAreCountedOneForOne() {
        val plan = List(3) { strength(10, 50.0) }
        val merged = PlannedTargets.merge(listOf(strength(10, 50.0)), emptyList(), plan)
        assertEquals(2, merged.size)
    }

    @Test
    fun plannedSetsConvertPerKind() {
        val set = PlannedSet(reps = 5, weightLb = 225.0, durationSeconds = 45.0, durationMinutes = 2.0, distanceMiles = 1.5)
        assertEquals(strength(5, 225.0), PlannedTargets.metrics(set, MetricsKind.STRENGTH))
        assertEquals(45, PlannedTargets.metrics(set, MetricsKind.HOLDS).durationSeconds)
        assertEquals(2.0, PlannedTargets.metrics(set, MetricsKind.CARDIO).durationMinutes!!, 1e-9)
        assertEquals(1.5, PlannedTargets.metrics(set, MetricsKind.CARDIO).distanceMiles!!, 1e-9)
        assertEquals(1.5, PlannedTargets.metrics(PlannedSet(durationSeconds = 90.0), MetricsKind.ACTIVITY).durationMinutes!!, 1e-9)
    }
}
