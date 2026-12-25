package space.sgym.core.data

import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import dev.convex.android.ConvexClientWithAuth
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.time.ZoneId
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import space.sgym.core.convex.AuthRejectedException
import space.sgym.core.convex.AuthSession
import space.sgym.core.convex.ConvexAuthProvider
import space.sgym.core.convex.ConvexConfig
import space.sgym.core.model.CoachMessage
import space.sgym.core.model.CoachModel
import space.sgym.core.model.CoachRole
import space.sgym.core.model.CoachThread

/** What the `/coach/stream` endpoint sends while it answers. */
sealed interface CoachStreamEvent {
    data class Chunk(val text: String) : CoachStreamEvent
    /** Tool progress (`tool_selected`, `tool_start`, `tool_done`, …), passed through as JSON. */
    data class Activity(val event: JsonObject) : CoachStreamEvent
    data class Done(val model: String?, val followUps: List<String>) : CoachStreamEvent
}

interface CoachRepository {
    suspend fun models(): List<CoachModel>

    /**
     * Streams an answer. [history] is the conversation before [message]. Errors
     * (offline, server error, signed out) are thrown with a readable message.
     */
    fun stream(
        message: String,
        model: String,
        history: List<CoachMessage>,
        conversationId: String,
        mode: String? = null,
        workoutContext: String? = null,
    ): Flow<CoachStreamEvent>

    suspend fun loadThreads(userId: String): List<CoachThread>
    suspend fun saveThreads(userId: String, threads: List<CoachThread>)
}

/**
 * Coach answers stream over Server-Sent Events from the deployment's HTTP
 * actions (`<name>.convex.site/coach/stream`), the same endpoint iOS uses. The
 * WebSocket client can't stream, so this is a plain HTTP request with the
 * session's JWT.
 */
@Singleton
internal class DefaultCoachRepository @Inject constructor(
    @ApplicationContext private val context: Context,
    private val client: ConvexClientWithAuth<AuthSession>,
    private val auth: ConvexAuthProvider,
    private val config: ConvexConfig,
    private val json: Json,
) : CoachRepository {

    private val fileLock = Mutex()

    override suspend fun models(): List<CoachModel> =
        client.queryOnce<List<CoachModelDto>>("coachModels:listAllowed").map { CoachModel(it.id, it.label) }

    override fun stream(
        message: String,
        model: String,
        history: List<CoachMessage>,
        conversationId: String,
        mode: String?,
        workoutContext: String?,
    ): Flow<CoachStreamEvent> = flow {
        val body = buildJsonObject {
            put("message", message)
            put("model", model)
            putJsonArray("history") {
                history.filter { it.requestContent.isNotBlank() }.takeLast(MAX_HISTORY).forEach {
                    addJsonObject {
                        put("role", if (it.role == CoachRole.USER) "user" else "assistant")
                        put("content", it.requestContent)
                    }
                }
            }
            put("conversationId", conversationId)
            put("useJev", false)
            put("timeZone", ZoneId.systemDefault().id.ifEmpty { "America/New_York" })
            mode?.let { put("mode", it) }
            workoutContext?.let { put("workoutContext", it) }
        }.toString()

        var connection = open(body, auth.accessToken() ?: throw IOException(SIGNED_OUT))
        if (connection.responseCode == 401) {
            connection.disconnect()
            val fresh = try {
                auth.accessToken(forceRefresh = true)
            } catch (rejected: AuthRejectedException) {
                null
            } ?: throw IOException(SIGNED_OUT)
            connection = open(body, fresh)
        }
        try {
            val status = connection.responseCode
            if (status !in 200..299) {
                val text = connection.errorStream?.bufferedReader()?.use { it.readText() }.orEmpty()
                val serverMessage = runCatching {
                    json.parseToJsonElement(text).jsonObject["error"]?.jsonPrimitive?.contentOrNull
                }.getOrNull()
                throw IOException(serverMessage ?: "Coach request failed ($status).")
            }
            var event: String? = null
            val data = StringBuilder()
            var finished = false
            connection.inputStream.bufferedReader().useLines { lines ->
                for (line in lines) {
                    currentCoroutineContext().ensureActive()
                    when {
                        line.isEmpty() -> {
                            val name = event
                            if (name != null && data.isNotEmpty()) {
                                val parsed = parse(name, data.toString())
                                if (parsed != null) emit(parsed)
                                if (name == "done") finished = true
                            }
                            event = null
                            data.clear()
                            if (finished) break
                        }
                        line.startsWith("event:") -> event = line.removePrefix("event:").trim()
                        line.startsWith("data:") -> {
                            if (data.isNotEmpty()) data.append('\n')
                            data.append(line.removePrefix("data:").trimStart())
                        }
                    }
                }
            }
            if (!finished) {
                val name = event
                if (name == "done" && data.isNotEmpty()) parse(name, data.toString())?.let { emit(it) }
                else throw IOException("The coach stopped before the answer was complete.")
            }
        } finally {
            connection.disconnect()
        }
    }.flowOn(Dispatchers.IO)

    private fun parse(event: String, data: String): CoachStreamEvent? {
        val obj = runCatching { json.parseToJsonElement(data).jsonObject }.getOrNull()
            ?: throw IOException("The coach sent an unreadable update.")
        return when (event) {
            "chunk" -> obj["content"]?.jsonPrimitive?.contentOrNull?.takeIf { it.isNotEmpty() }?.let(CoachStreamEvent::Chunk)
            "activity" -> CoachStreamEvent.Activity(obj)
            "done" -> CoachStreamEvent.Done(
                model = obj["model"]?.jsonPrimitive?.contentOrNull,
                followUps = runCatching {
                    obj["followUps"]?.jsonArray?.mapNotNull { it.jsonPrimitive.contentOrNull }
                }.getOrNull().orEmpty(),
            )
            "error" -> throw IOException(obj["message"]?.jsonPrimitive?.contentOrNull ?: "The coach could not respond right now.")
            else -> null
        }
    }

    private fun open(body: String, token: String): HttpURLConnection {
        val site = config.deploymentUrl.replace(".convex.cloud", ".convex.site")
        val connection = URL("$site/coach/stream").openConnection() as HttpURLConnection
        connection.requestMethod = "POST"
        connection.connectTimeout = 15_000
        connection.readTimeout = 180_000
        connection.doOutput = true
        connection.setRequestProperty("Content-Type", "application/json")
        connection.setRequestProperty("Accept", "text/event-stream")
        connection.setRequestProperty("Authorization", "Bearer $token")
        connection.outputStream.use { it.write(body.toByteArray()) }
        return connection
    }

    override suspend fun loadThreads(userId: String): List<CoachThread> = withContext(Dispatchers.IO) {
        fileLock.withLock {
            val file = threadsFile(userId)
            if (!file.exists()) return@withLock emptyList()
            runCatching { json.decodeFromString(ListSerializer(CoachThread.serializer()), file.readText()) }
                .getOrDefault(emptyList())
        }
    }

    override suspend fun saveThreads(userId: String, threads: List<CoachThread>) = withContext(Dispatchers.IO) {
        fileLock.withLock {
            val file = threadsFile(userId)
            val tmp = File(file.parentFile, file.name + ".tmp")
            tmp.writeText(json.encodeToString(ListSerializer(CoachThread.serializer()), threads.take(MAX_THREADS)))
            tmp.renameTo(file)
            Unit
        }
    }

    /** One file per account, named by a hash so ids don't end up in file names. */
    private fun threadsFile(userId: String): File {
        val digest = MessageDigest.getInstance("SHA-256").digest(userId.toByteArray())
        val name = digest.take(8).joinToString("") { "%02x".format(it) }
        return File(context.filesDir, "coach").apply { mkdirs() }.resolve("threads_$name.json")
    }

    @Serializable
    private data class CoachModelDto(val id: String, val label: String)

    private companion object {
        const val MAX_HISTORY = 40
        const val MAX_THREADS = 50
        const val SIGNED_OUT = "Sign in again to use Coach."
    }
}
