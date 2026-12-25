package space.sgym.core.database

import androidx.room.AutoMigration
import androidx.room.Database
import androidx.room.RoomDatabase

/**
 * On-device cache. It is safe to wipe: the exercise catalog comes back from
 * Convex, and the workout draft is the only row that can hold unsynced edits.
 */
@Database(
    entities = [ExerciseEntity::class, WorkoutDraftEntity::class],
    version = 2,
    autoMigrations = [AutoMigration(from = 1, to = 2)],
    exportSchema = true,
)
abstract class SGymDatabase : RoomDatabase() {
    abstract fun exerciseDao(): ExerciseDao
    abstract fun workoutDraftDao(): WorkoutDraftDao
}
