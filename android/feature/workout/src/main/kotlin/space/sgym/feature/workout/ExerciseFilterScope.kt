package space.sgym.feature.workout

import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import space.sgym.core.model.CatalogMuscleGroup

/** One filter pill: "All", an exercise type, or a muscle group. */
internal data class FilterScope(val id: String, val title: String)

/** Every pill for the current mode, as iOS `rebuildPills`. */
internal fun filterScopes(mode: space.sgym.core.model.CatalogFilterMode, types: List<space.sgym.core.model.ExerciseType>): List<FilterScope> =
    listOf(FilterScope("all", "All")) + when (mode) {
        space.sgym.core.model.CatalogFilterMode.TYPES -> types.map { FilterScope("type-${it.wire}", space.sgym.core.model.SessionCatalog.typeTitle(it)) }
        space.sgym.core.model.CatalogFilterMode.MUSCLES -> CatalogMuscleGroup.entries.map { FilterScope("muscle-${it.name}", it.title) }
    }
