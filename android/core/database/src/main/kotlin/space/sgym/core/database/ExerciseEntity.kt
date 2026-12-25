package space.sgym.core.database

import androidx.room.Dao
import androidx.room.Entity
import androidx.room.Index
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Transaction
import androidx.room.Upsert
import kotlinx.coroutines.flow.Flow

/** Catalog row. Lists (categories, muscles) are stored as JSON strings. */
@Entity(tableName = "exercises", indices = [Index("name")])
data class ExerciseEntity(
    @PrimaryKey val id: String,
    val name: String,
    val type: String,
    val description: String?,
    val icon: String?,
    val categoriesJson: String,
    val musclesJson: String,
    val ukName: String? = null,
    val ukDescription: String? = null,
)

@Dao
interface ExerciseDao {
    @Query("SELECT * FROM exercises ORDER BY name COLLATE NOCASE")
    fun observeAll(): Flow<List<ExerciseEntity>>

    @Query("SELECT * FROM exercises WHERE id = :id")
    fun observe(id: String): Flow<ExerciseEntity?>

    @Query("SELECT COUNT(*) FROM exercises")
    suspend fun count(): Int

    @Upsert
    suspend fun upsert(rows: List<ExerciseEntity>)

    @Query("DELETE FROM exercises WHERE id NOT IN (:keep)")
    suspend fun deleteAllExcept(keep: List<String>)

    /** Replaces the catalog in one transaction so observers never see it half-written. */
    @Transaction
    suspend fun replaceAll(rows: List<ExerciseEntity>) {
        upsert(rows)
        deleteAllExcept(rows.map { it.id })
    }
}
