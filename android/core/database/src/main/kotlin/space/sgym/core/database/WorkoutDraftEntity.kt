package space.sgym.core.database

import androidx.room.Dao
import androidx.room.Entity
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Upsert
import kotlinx.coroutines.flow.Flow

/** The single in-progress workout, stored as JSON (see `WorkoutDraft` in core:model). */
@Entity(tableName = "workout_draft")
data class WorkoutDraftEntity(
    @PrimaryKey val id: Int = SINGLE_ROW,
    val json: String,
) {
    companion object {
        const val SINGLE_ROW = 0
    }
}

@Dao
interface WorkoutDraftDao {
    @Query("SELECT * FROM workout_draft WHERE id = 0")
    fun observe(): Flow<WorkoutDraftEntity?>

    @Query("SELECT * FROM workout_draft WHERE id = 0")
    suspend fun get(): WorkoutDraftEntity?

    @Upsert
    suspend fun save(row: WorkoutDraftEntity)

    @Query("DELETE FROM workout_draft")
    suspend fun clear()
}
