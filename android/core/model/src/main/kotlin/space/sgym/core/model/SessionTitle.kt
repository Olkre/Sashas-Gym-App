package space.sgym.core.model

/**
 * Short workout titles built from the muscles a session trained.
 * Mirrors `ios/FastGym/SessionTitle.swift`.
 */
object SessionTitle {
    private sealed interface Part {
        data object Legs : Part
        data object Arms : Part
        data object UpperBody : Part
        data class Muscle(val name: String) : Part

        val isUpperBody: Boolean
            get() = when (this) {
                Arms, UpperBody -> true
                Legs -> false
                is Muscle -> CatalogMuscleGroup.forName(name) in setOf(
                    CatalogMuscleGroup.CHEST,
                    CatalogMuscleGroup.BACK,
                    CatalogMuscleGroup.SHOULDERS,
                )
            }

        fun displayName(ukrainian: Boolean): String = when (this) {
            Legs -> if (ukrainian) "Ноги" else "Legs"
            Arms -> if (ukrainian) "Руки" else "Arms"
            UpperBody -> if (ukrainian) "Верх тіла" else "Upper Body"
            is Muscle -> name
        }
    }

    private const val UPPER_BODY_MERGE = 3

    fun text(muscles: List<String>, ukrainian: Boolean = false): String? {
        val parts = mutableListOf<Part>()
        for (raw in muscles) {
            val name = raw.trim()
            if (name.isEmpty()) continue
            val part = when (CatalogMuscleGroup.forName(name)) {
                CatalogMuscleGroup.UPPER_LEGS, CatalogMuscleGroup.CALVES -> Part.Legs
                CatalogMuscleGroup.BICEPS, CatalogMuscleGroup.TRICEPS, CatalogMuscleGroup.FOREARMS -> Part.Arms
                CatalogMuscleGroup.CHEST -> Part.Muscle(CatalogMuscleGroup.CHEST.title)
                CatalogMuscleGroup.BACK -> Part.Muscle(CatalogMuscleGroup.BACK.title)
                CatalogMuscleGroup.SHOULDERS -> Part.Muscle(CatalogMuscleGroup.SHOULDERS.title)
                CatalogMuscleGroup.CORE -> Part.Muscle(CatalogMuscleGroup.CORE.title)
                CatalogMuscleGroup.OTHER -> Part.Muscle(name)
            }
            if (part !in parts) parts.add(part)
        }
        val upperCount = parts.count { it.isUpperBody }
        val finalParts = if (upperCount >= UPPER_BODY_MERGE && (upperCount < parts.size || upperCount > UPPER_BODY_MERGE)) {
            val firstUpper = parts.indexOfFirst { it.isUpperBody }
            parts.mapIndexedNotNull { idx, p ->
                when {
                    idx == firstUpper -> Part.UpperBody
                    p.isUpperBody -> null
                    else -> p
                }
            }
        } else {
            parts
        }
        return list(finalParts.map { it.displayName(ukrainian) }, ukrainian)
    }

    fun list(names: List<String>, ukrainian: Boolean = false): String? {
        val last = names.lastOrNull() ?: return null
        if (names.size == 1) return last
        val and = if (ukrainian) "і" else "&"
        return names.dropLast(1).joinToString(", ") + " $and $last"
    }
}
