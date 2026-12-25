package space.sgym.feature.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.stateIn
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.WeightUnit

/** The 1RM calculator only needs the chosen weight unit; its inputs live in the screen. */
@HiltViewModel
class OneRepMaxViewModel @Inject constructor(settings: SettingsRepository) : ViewModel() {
    val weightUnit: StateFlow<WeightUnit> =
        settings.weightUnit.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), WeightUnit.LB)
}
