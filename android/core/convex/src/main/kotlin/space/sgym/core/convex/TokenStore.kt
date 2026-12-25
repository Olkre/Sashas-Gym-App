package space.sgym.core.convex

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

/** Persists the [AuthSession] between launches. */
interface TokenStore {
    suspend fun load(): AuthSession?
    suspend fun save(session: AuthSession)
    suspend fun clear()
}

/**
 * AES-256-GCM with a non-exportable Android Keystore key. The file lives in
 * `noBackupFilesDir`, so tokens never reach cloud backups or device transfers.
 */
@Singleton
class KeystoreTokenStore @Inject constructor(
    @ApplicationContext context: Context,
    private val config: ConvexConfig,
    private val json: Json,
) : TokenStore {

    private val file = File(
        context.noBackupFilesDir,
        if (config.environment == ConvexEnvironment.TEST) "convex_session_test.bin" else "convex_session.bin",
    )
    private val mutex = Mutex()

    override suspend fun load(): AuthSession? = io {
        if (!file.exists()) return@io null
        runCatching {
            val bytes = Base64.decode(file.readText(), Base64.NO_WRAP)
            val iv = bytes.copyOfRange(0, IV_SIZE)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, iv))
            val plain = cipher.doFinal(bytes, IV_SIZE, bytes.size - IV_SIZE)
            json.decodeFromString(AuthSession.serializer(), plain.decodeToString())
        }.getOrElse {
            // Key invalidated (e.g. restored device) or corrupt file: start signed out.
            file.delete()
            null
        }
    }

    override suspend fun save(session: AuthSession) = io {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val encrypted = cipher.iv + cipher.doFinal(json.encodeToString(AuthSession.serializer(), session).encodeToByteArray())
        val tmp = File(file.parentFile, "${file.name}.tmp")
        tmp.writeText(Base64.encodeToString(encrypted, Base64.NO_WRAP))
        tmp.renameTo(file)
        Unit
    }

    override suspend fun clear() = io { file.delete(); Unit }

    private suspend fun <T> io(block: () -> T): T =
        withContext(Dispatchers.IO) { mutex.withLock { block() } }

    private fun key(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        (keyStore.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE).run {
            init(
                KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build(),
            )
            generateKey()
        }
    }

    private companion object {
        const val ANDROID_KEYSTORE = "AndroidKeyStore"
        const val KEY_ALIAS = "sgym_convex_session"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val IV_SIZE = 12
        const val TAG_BITS = 128
    }
}
