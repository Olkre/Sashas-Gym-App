package space.sgym.feature.coach

import android.net.Uri
import java.lang.reflect.Proxy
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.test.*
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import space.sgym.core.data.*
import space.sgym.core.model.*

@OptIn(ExperimentalCoroutinesApi::class)
class CoachViewModelTest {
    @Before fun setup() = Dispatchers.setMain(UnconfinedTestDispatcher())
    @After fun teardown() = Dispatchers.resetMain()
    private class Auth : AuthRepository {
        val me = MutableStateFlow<User?>(User("a", "A", null))
        override val status = flowOf(AuthStatus.SignedIn)
        override fun observeMe() = me
        override suspend fun restore() = Unit
        override suspend fun signIn(email: String, password: String) = Result.success(Unit)
        override suspend fun signUp(name: String, email: String, password: String) = Result.success(Unit)
        override suspend fun signOut() { me.value = null }
        override suspend fun deleteAccount() = Result.success(Unit)
    }
    private class Coach : CoachRepository {
        val gate = CompletableDeferred<Unit>()
        val saved = mutableListOf<Pair<String, List<CoachThread>>>()
        override suspend fun models() = listOf(CoachModel("model", "Model"))
        override fun stream(
            message: String,
            model: String,
            history: List<CoachMessage>,
            conversationId: String,
            mode: String?,
            workoutContext: String?,
        ): Flow<CoachStreamEvent> = flow {
            gate.await()
            emit(CoachStreamEvent.Chunk("Answer"))
        }
        override suspend fun loadThreads(userId: String) = listOf(CoachThread(userId, "Thread for $userId", listOf(CoachMessage("m-$userId", CoachRole.USER, "Message for $userId")), 0))
        override suspend fun saveThreads(userId: String, threads: List<CoachThread>) { saved += userId to threads }
    }
    private val reader = object : CoachAttachmentReader {
        override suspend fun name(uri: Uri) = "test.csv"
        override suspend fun read(uri: Uri, image: Boolean) = ReadCoachAttachment("sets")
    }
    private fun settings(): SettingsRepository = Proxy.newProxyInstance(SettingsRepository::class.java.classLoader, arrayOf(SettingsRepository::class.java)) { _, method, _ ->
        when (method.name) {
            "getWeightUnit" -> flowOf(WeightUnit.LB)
            else -> error("Unexpected settings method ${method.name}")
        }
    } as SettingsRepository

    @Test fun accountSwitchClearsVisibleConversationAndLoadsOnlyNewAccountsThreads() = runTest {
        val auth = Auth()
        val coach = Coach()
        val vm = CoachViewModel(coach, auth, settings(), reader)
        vm.openThread(vm.state.value.threads.single())
        assertEquals("Message for a", vm.state.value.messages.single().content)
        vm.send("Question")
        assertTrue(vm.state.value.isSending)
        auth.me.value = User("b", "B", null)
        assertFalse(vm.state.value.isSending)
        assertTrue(vm.state.value.messages.isEmpty())
        assertEquals("b", vm.state.value.threads.single().id)
        assertTrue(coach.saved.none { (id, threads) -> id == "b" && threads.any { it.id == "a" } })
    }
    @Test fun newChatDuringStreamDoesNotLeaveComposerStuckOrReceiveOldAnswer() = runTest {
        val coach = Coach()
        val vm = CoachViewModel(coach, Auth(), settings(), reader)
        vm.send("Question")
        assertTrue(vm.state.value.isSending)
        vm.newChat()
        coach.gate.complete(Unit)
        assertFalse(vm.state.value.isSending)
        assertTrue(vm.state.value.messages.isEmpty())
    }
}
