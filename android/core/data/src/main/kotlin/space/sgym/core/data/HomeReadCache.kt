package space.sgym.core.data

import android.content.Context
import android.util.AtomicFile
import dagger.hilt.android.qualifiers.ApplicationContext
import dev.convex.android.AuthState
import dev.convex.android.ConvexClientWithAuth
import java.io.File
import java.security.MessageDigest
import java.util.Base64
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.serializer
import space.sgym.core.convex.AuthSession
import space.sgym.core.convex.ConvexConfig

/** Disposable Home reads. The active authenticated account and deployment own each file. */
@Singleton
internal class HomeReadCache @Inject constructor(
    @ApplicationContext context: Context,
    private val client: ConvexClientWithAuth<AuthSession>,
    private val config: ConvexConfig,
    private val json: Json,
) {
    private val directory = File(context.cacheDir, "home-reads-v1")
    private val ioLock = Mutex()
    // The native Convex client may wait for its first connection before publishing Authenticated.
    val offlineAccount = MutableStateFlow<String?>(null)

    inline fun <reified T> observe(
        name: String,
        args: Map<String, Any?> = emptyMap(),
        slot: String = "$name:$args",
        period: String = "",
    ): Flow<Result<T>> = observe(slot, period, serializer<T>(), client.subscribe<T>(name, args))

    @OptIn(ExperimentalCoroutinesApi::class)
    fun <T> observe(
        slot: String,
        period: String,
        serializer: KSerializer<T>,
        live: Flow<Result<T>>,
    ): Flow<Result<T>> = combine(client.authState, offlineAccount) { state, offline ->
        when (state) {
            is AuthState.Authenticated -> ReadScope(accountFromToken(state.userInfo.token), online = true)
            else -> offline?.let { ReadScope(it, online = false) }
        }
    }.distinctUntilChanged().flatMapLatest { scope ->
        if (scope == null) return@flatMapLatest emptyFlow()
        val account = scope.account ?: return@flatMapLatest live
        val accountDirectory = File(directory, homeCacheNamespace(config.deploymentUrl, account))
        val file = AtomicFile(File(accountDirectory, digest(slot)))
        flow {
            val cached = withContext(Dispatchers.IO) {
                ioLock.withLock {
                    runCatching {
                        val raw = file.readFully().decodeToString()
                        if (raw.substringBefore('\n') != period) return@runCatching null
                        Result.success(json.decodeFromString(serializer, raw.substringAfter('\n')))
                    }.getOrNull()
                }
            }
            var last = cached
            if (cached != null) emit(cached)
            if (!scope.online) return@flow
            live.catch { emit(Result.failure(it)) }.collect { result ->
                if (result.isSuccess && result != last) {
                    last = result
                    emit(result)
                    withContext(Dispatchers.IO) {
                        ioLock.withLock {
                            if (activeAccount() == account) {
                                write(file, "$period\n" + json.encodeToString(serializer, result.getOrThrow()))
                            }
                        }
                    }
                } else if (last == null) {
                    emit(result)
                }
            }
        }
    }

    fun activeAccount(): String? =
        (client.authState.value as? AuthState.Authenticated)?.userInfo?.let { accountFromToken(it.token) }
            ?: offlineAccount.value

    suspend fun clearAccount(account: String?) {
        if (account == null) return
        withContext(Dispatchers.IO) {
            ioLock.withLock { File(directory, homeCacheNamespace(config.deploymentUrl, account)).deleteRecursively() }
        }
    }

    private fun write(file: AtomicFile, value: String) {
        val stream = runCatching { file.startWrite() }.getOrNull() ?: return
        try {
            stream.write(value.encodeToByteArray())
            file.finishWrite(stream)
        } catch (_: java.io.IOException) {
            file.failWrite(stream)
        }
    }

    private data class ReadScope(val account: String?, val online: Boolean)
}

internal fun accountFromToken(token: String): String? = runCatching {
    val payload = Base64.getUrlDecoder().decode(token.split('.')[1]).decodeToString()
    // Convex Auth uses "userId|sessionId". A new sign-in for the same user can reuse their reads.
    Json.parseToJsonElement(payload).jsonObject["sub"]?.jsonPrimitive?.contentOrNull
        ?.substringBefore('|')?.takeIf(String::isNotBlank)
}.getOrNull()

internal fun homeCacheNamespace(deployment: String, account: String): String = digest("$deployment\n$account")

private fun digest(value: String): String = Base64.getUrlEncoder().withoutPadding().encodeToString(
    MessageDigest.getInstance("SHA-256").digest(value.encodeToByteArray()),
)
