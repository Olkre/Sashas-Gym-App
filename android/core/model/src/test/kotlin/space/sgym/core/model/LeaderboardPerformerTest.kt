package space.sgym.core.model

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LeaderboardPerformerTest {
    private fun performer(rank: Int, kind: String?, reps: Double?, weightLb: Double?) = LeaderboardPerformer(
        rank = rank, userId = "u", userName = "Sam", userImageUrl = null, label = "45 sec",
        kind = kind, weightLb = weightLb, reps = reps, performedAt = Instant.EPOCH, isSelf = false,
    )

    @Test
    fun strengthShowsRepsAtWeightInTheChosenUnit() {
        assertEquals("8 @ 225 lb", performer(1, "strength", 8.0, 225.0).performance(WeightUnit.LB))
        assertEquals("8 @ 102.1 kg", performer(1, "strength", 8.0, 225.0).performance(WeightUnit.KG))
    }

    @Test
    fun otherKindsUseTheServerLabel() {
        assertEquals("45 sec", performer(4, "holds", 45.0, null).performance(WeightUnit.LB))
    }

    @Test
    fun onlyThePodiumGetsColors() {
        assertEquals(LeaderboardPerformer.Podium.GOLD, performer(1, null, null, null).podium)
        assertEquals(LeaderboardPerformer.Podium.BRONZE, performer(3, null, null, null).podium)
        assertNull(performer(4, null, null, null).podium)
    }
}
