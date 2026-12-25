package space.sgym.feature.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import space.sgym.core.data.SettingsRepository

data class ActivityColorSwatch(val name: String, val hex: String)

val ActivityColorPresets = listOf(
    ActivityColorSwatch("Default", "30A32E"),
    ActivityColorSwatch("Blue", "2563EB"),
    ActivityColorSwatch("Green", "16A34A"),
    ActivityColorSwatch("Pink", "DB2777"),
    ActivityColorSwatch("Barbie", "FF2D9B"),
    ActivityColorSwatch("Purple", "9333EA"),
)

@HiltViewModel
class ActivityColorViewModel @Inject constructor(
    private val settings: SettingsRepository,
) : ViewModel() {

    val selectedHex: StateFlow<String> = settings.activityColorHex
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), "30A32E")

    fun selectHex(hex: String): Boolean {
        val clean = hex.removePrefix("#").trim().uppercase()
        if (clean.matches(Regex("^[0-9A-F]{6}$"))) {
            viewModelScope.launch {
                settings.setActivityColorHex(clean)
            }
            return true
        }
        return false
    }
}
