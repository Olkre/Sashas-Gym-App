package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class BadgesTest {
    @Test
    fun platesLoadHeaviestFirst() {
        assertEquals(listOf(45.0, 45.0), BarbellPlates.perSide(225.0))
        assertEquals(listOf(45.0, 25.0), BarbellPlates.perSide(185.0))
        assertEquals(listOf(25.0), BarbellPlates.perSide(95.0))
        assertEquals(emptyList<Double>(), BarbellPlates.perSide(45.0))
        assertEquals(List(6) { 45.0 }, BarbellPlates.perSide(585.0))
    }

    @Test
    fun milestonesBreakDownForEitherUnit() {
        assertEquals(listOf(45.0), BarbellPlates.perSide(135.0, WeightUnit.LB))
        assertEquals(listOf(45.0, 45.0, 45.0), BarbellPlates.perSide(315.0, WeightUnit.LB))
        assertEquals(List(5) { 45.0 }, BarbellPlates.perSide(495.0, WeightUnit.LB))
        assertEquals(listOf(1.25), BarbellPlates.perSide(47.5, WeightUnit.LB))
        assertEquals(listOf(25.0, 15.0), BarbellPlates.perSide(100.0, WeightUnit.KG))
        assertEquals(emptyList<Double>(), BarbellPlates.perSide(20.0, WeightUnit.LB))
        assertEquals(emptyList<Double>(), BarbellPlates.perSide(Double.NaN, WeightUnit.LB))
    }

    @Test
    fun loadedPlatesFollowProgress() {
        val plates = BarbellPlates.perSide(315.0, WeightUnit.LB)
        assertEquals(0, BarbellPlates.loadedCount(plates, 45.0, 134.0))
        assertEquals(1, BarbellPlates.loadedCount(plates, 45.0, 135.0))
        assertEquals(2, BarbellPlates.loadedCount(plates, 45.0, 280.0))
        assertEquals(3, BarbellPlates.loadedCount(plates, 45.0, 400.0))
        assertEquals(1, BarbellPlates.loadedCount(listOf(45.0, 25.0), 45.0, 160.0))
        assertEquals(0, BarbellPlates.loadedCount(plates, 45.0, Double.NaN))
    }

    @Test
    fun liftMilestonesLeadTheCelebration() {
        val streak = EarnedBadge("streak_7", "7-day streak", "", "consistency", "flame", target = 7.0, earnedAtMillis = 2)
        val club = EarnedBadge("club_1000", "1000 club", "", "strength", "trophy", target = 1000.0, earnedAtMillis = 1)
        val bench = EarnedBadge("bench_225", "Two plates", "", "strength", "dumbbell", lift = "bench", target = 225.0, earnedAtMillis = 1)
        assertEquals(listOf("bench_225", "club_1000", "streak_7"), BadgeCelebrationOrder.ordered(listOf(streak, club, bench)).map { it.id })
    }

    @Test
    fun progressLabelsUsePoundsForStrengthAndVolume() {
        val volume = BadgeStatus("volume_50k", "Volume", "", "volume", "scalemass", earned = false, current = 12400.0, target = 50000.0)
        assertEquals("12,400 / 50,000 lb", volume.progressLabel)
        val sessions = BadgeStatus("sessions_10", "Ten", "", "milestones", "flag", earned = true, current = 14.0, target = 10.0)
        assertEquals("10 / 10", sessions.progressLabel)
    }
}
