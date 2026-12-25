package space.sgym.core.data

import kotlinx.serialization.json.Json
import org.junit.Assert.assertFalse
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import space.sgym.core.data.wire.ProgressDto
import space.sgym.core.data.wire.SessionDto
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.SetMetrics

class ConvexDtosTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun decodesSessionWithMixedSetKinds() {
        val session = json.decodeFromString(
            SessionDto.serializer(),
            """
            {"_id":"s1","_creationTime":1,"userId":"u","status":"completed","title":"Push",
             "startedAt":1700000000000,"exercises":[
               {"_id":"e1","exerciseId":"x1","exerciseName":"Bench","exerciseType":"barbell","sets":[
                 {"_id":"set1","clientSetId":"c1","metrics":{"kind":"strength","reps":8,"weightLb":185}},
                 {"_id":"set2","metrics":{"kind":"cardio","durationMinutes":5}}]}]}
            """.trimIndent(),
        ).toModel()

        assertEquals("Push", session.title)
        assertEquals(2, session.setCount)
        assertEquals(8 * 185.0, session.totalVolumeLb, 0.0)
        assertEquals(ExerciseType.BARBELL, session.exercises.single().type)
        assertEquals("c1", session.exercises.single().sets.first().clientSetId)
    }

    @Test
    fun decodesProgressHistory() {
        val progress = json.decodeFromString(
            ProgressDto.serializer(),
            """
            {"exercise":{"id":"x","name":"Bench"},"last_session":null,
             "highest_weight":{"weight":225,"reps":3,"date":"2026-10-01T10:00:00.000Z","session_id":"s9","metrics":{"kind":"strength","reps":3,"weightLb":225}},
             "stats":{"total_sessions":2,"total_sets":6,"total_reps":40,"average_weight":180},
             "rep_history":[
               {"session_id":"s9","date":"2026-10-01T10:00:00.000Z","sets":[{"id":"a","reps":3,"weight":225,"comments":null,"start_time":"x","metrics":{"kind":"strength","reps":3,"weightLb":225}}]},
               {"session_id":"s8","date":"2026-09-20T10:00:00.000Z","sets":[{"id":"b","reps":5,"weight":205,"comments":null,"start_time":"x"}]}],
             "has_more_history":false}
            """.trimIndent(),
        ).toModel()

        assertEquals(2, progress.totalSessions)
        assertEquals(225.0, progress.best?.metrics?.weightLb)
        assertEquals(listOf(205.0, 225.0), progress.topWeightBySession.map { it.second })
    }

    @Test
    fun decodesSessionWithSetNotes() {
        val session = json.decodeFromString(
            SessionDto.serializer(),
            """
            {"_id":"s2","_creationTime":1,"userId":"u","status":"completed","title":"Legs",
             "startedAt":1700000000000,"exercises":[
               {"_id":"e2","exerciseId":"x2","exerciseName":"Squat","exerciseType":"barbell","sets":[
                 {"_id":"set1","clientSetId":"c1","metrics":{"kind":"strength","reps":5,"weightLb":315},"notes":"RPE 8, felt fast"},
                 {"_id":"set2","metrics":{"kind":"strength","reps":5,"weightLb":315}}]}]}
            """.trimIndent(),
        ).toModel()

        val sets = session.exercises.single().sets
        assertEquals("RPE 8, felt fast", sets[0].notes)
        assertEquals(null, sets[1].notes)
    }

    @Test
    fun exerciseWritesPreservePercentagesAndSendFloat64() {
        val args = space.sgym.core.model.ExerciseInput(" Press ", ExerciseType.BARBELL, "", listOf("a", "b", "a"),
            activationPercents = mapOf("a" to 40, "b" to 0)).toExerciseArgs()
        assertEquals(listOf(mapOf("muscleGroupId" to "a", "activationPercent" to 40.0),
            mapOf("muscleGroupId" to "b", "activationPercent" to 0.0)), args["muscleActivations"])
    }

    @Test
    fun decodesYearHistoryCursorEndTimeAndSetCounts() {
        val page = json.decodeFromString(space.sgym.core.data.wire.PaginatedSummaries.serializer(),
            """{"page":[{"id":"s","startedAt":1000,"endedAt":601000,"totalSets":3,"exercises":[{"exerciseName":"Press","setCount":3}]}],"isDone":false,"continueCursor":"next"}""")
        assertEquals("next", page.continueCursor)
        assertEquals(601000L, page.page.single().toModel().endedAt!!.toEpochMilli())
        assertEquals(mapOf("Press" to 3), page.page.single().toModel().exerciseSetCounts)
    }

    @Test
    fun decodesPartnerStateAndCurrentMutualFollowerIdentity() {
        val state = json.decodeFromString(PartnerWorkoutState.serializer(),
            """{"sessionId":"own","me":{"userId":"me","name":"Me","imageUrl":null},"invitation":{"id":"link","person":{"userId":"friend","name":"Friend","imageUrl":null},"status":"accepted"},"friendSessionStatus":"active","friendExercises":[{"_id":"row","exerciseId":"x","exerciseName":"Press","exerciseType":"barbell","icon":null,"sets":[{"_id":"set","order":1,"metrics":{"kind":"strength","reps":8,"weightLb":100}}]}]}""")
        assertEquals("friend", state.invitation!!.person.id)
        assertEquals(8, state.friendExercises.single().asDraft().sets.single().metrics.reps)
        assertEquals("old", json.decodeFromString(WorkoutPartner.serializer(), """{"id":"old","name":"Old"}""").id)
    }

    @Test
    fun partnerWriteTargetsUseMySessionAndOnlyTheSelectedActivePartnersRow() {
        fun participant(id: String, status: String = "active") = PartnerParticipant(
            person = WorkoutPartner(id, id),
            sessionId = "session-$id",
            sessionStatus = status,
            exercises = listOf(PartnerExercise("row-$id", "press", "Press", "general")),
        )
        val link = PartnerWorkoutState(
            sessionId = "mine",
            partners = listOf(participant("a"), participant("b"), participant("c", "completed")),
        )
        assertEquals(PartnerWriteTarget("mine", "row-b"), link.writeTarget("b", "press"))
        assertEquals(null, link.writeTarget("c", "press"))
        assertEquals(null, link.writeTarget("left", "press"))
        assertEquals(null, link.writeTarget("a", "squat"))
        assertEquals(null, link.copy(sessionId = null).writeTarget("a", "press"))
    }

    @Test
    fun partnerLiveRowsPreserveNewSetEditorIdentityAndServerIds() {
        val row = json.decodeFromString(PartnerExercise.serializer(), """
            {"_id":"row","exerciseId":"press","exerciseName":"Press","exerciseType":"general","sets":[
                {"_id":"old","metrics":{"kind":"strength","reps":6,"weightLb":90}},
                {"_id":"new","metrics":{"kind":"strength","reps":8,"weightLb":80},"notes":"pause"}
            ]}
        """.trimIndent())
        val sets = row.asDraft(mapOf("new" to "local-key")).sets
        assertEquals(listOf("partner:old", "local-key"), sets.map { it.clientSetId })
        assertEquals("new", sets.last().serverSetId)
        assertEquals("pause", sets.last().notes)
    }

    @Test
    fun partnerWritesUseLinkedEndpointShapeAndCarryMergeBaseline() {
        val base = space.sgym.core.model.DraftSet("partner:key", SetMetrics(MetricsKind.STRENGTH, reps = 8, weightLb = 100.0), "partner-set", "cue")
        val args = partnerSetArgs("own-session", "partner-row", base.clientSetId, base.metrics.copy(reps = 10), base, "new cue")
        assertEquals("own-session", args["sessionId"])
        assertEquals("partner-row", args["sessionExerciseId"])
        val row = (args["sets"] as List<*>).single() as Map<*, *>
        assertEquals("partner-set", row["setId"])
        assertEquals(base.metrics.toConvexArgs(), row["baseMetrics"])
        assertEquals("cue", row["baseNotes"])
        assertEquals("new cue", row["notes"])
        assertFalse(args.containsKey("pruneMissingExercises"))
    }

    @Test
    fun commitMetricsAreAllDoubles() {
        // The Convex client sends Int as int64, which v.number() rejects.
        val args = SetMetrics(MetricsKind.STRENGTH, reps = 8, weightLb = 185.0).toConvexArgs()
        assertEquals(mapOf("kind" to "strength", "reps" to 8.0, "weightLb" to 185.0), args)
        val hold = SetMetrics(MetricsKind.HOLDS, durationSeconds = 45).toConvexArgs()
        assertTrue(hold["durationSeconds"] is Double)
    }
}
