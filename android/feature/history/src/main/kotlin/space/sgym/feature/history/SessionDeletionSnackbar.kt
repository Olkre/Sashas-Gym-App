package space.sgym.feature.history

import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import space.sgym.core.data.SessionDeletionUndo

@HiltViewModel
class SessionDeletionViewModel @Inject constructor(val deletion: SessionDeletionUndo) : ViewModel()

/**
 * App-wide "Workout deleted · Undo" snackbar. It stays up for the whole Undo
 * window and goes away when the delete commits, like the iOS toast.
 */
@Composable
fun SessionDeletionSnackbarHost(
    modifier: Modifier = Modifier,
    viewModel: SessionDeletionViewModel = hiltViewModel(),
) {
    val deletion = viewModel.deletion
    val host = remember { SnackbarHostState() }
    val pending by deletion.pendingIds.collectAsStateWithLifecycle()
    val latest = pending.lastOrNull()

    // Restarting on a new id (or none) cancels the shown snackbar, which dismisses it.
    LaunchedEffect(latest) {
        if (latest == null) return@LaunchedEffect
        val result = host.showSnackbar("Workout deleted", actionLabel = "Undo", duration = SnackbarDuration.Indefinite)
        if (result == SnackbarResult.ActionPerformed) deletion.undo()
    }
    LaunchedEffect(Unit) {
        deletion.errors.collect { host.showSnackbar(it) }
    }
    SnackbarHost(host, modifier.testTag("session_deletion_snackbar"))
}
