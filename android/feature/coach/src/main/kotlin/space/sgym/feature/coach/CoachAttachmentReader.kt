package space.sgym.feature.coach

import android.content.Context
import android.graphics.ImageDecoder
import android.net.Uri
import android.provider.OpenableColumns
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.suspendCancellableCoroutine
import java.io.ByteArrayOutputStream
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

data class ReadCoachAttachment(val text: String, val preview: ByteArray? = null)

/** System picker grants access to the chosen item only. No media bytes leave the device. */
interface CoachAttachmentReader {
    suspend fun name(uri: Uri): String
    suspend fun read(uri: Uri, image: Boolean): ReadCoachAttachment
}

class OnDeviceCoachAttachmentReader @Inject constructor(@ApplicationContext private val context: Context) : CoachAttachmentReader {
    override suspend fun name(uri: Uri): String = withContext(Dispatchers.IO) {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0)?.take(120) else null
        } ?: "Attachment"
    }

    override suspend fun read(uri: Uri, image: Boolean): ReadCoachAttachment = withContext(Dispatchers.IO) {
        val result = if (image) recognize(uri) else ReadCoachAttachment(readText(uri))
        check(result.text.isNotBlank()) { "No text found. Try a clearer screenshot or a text file." }
        result
    }

    private fun readText(uri: Uri): String {
        val limit = 1_048_576
        val bytes = context.contentResolver.openInputStream(uri)?.use { stream ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            while (true) {
                val count = stream.read(buffer, 0, minOf(buffer.size, limit + 1 - output.size()))
                if (count < 0) break
                output.write(buffer, 0, count)
                check(output.size() <= limit) { "Choose a text file smaller than 1 MB." }
            }
            output.toByteArray()
        } ?: error("Couldn't open the file.")
        check(bytes.none { it == 0.toByte() }) { "Choose a plain-text, CSV, or Markdown file." }
        return bytes.toString(Charsets.UTF_8).removePrefix("\uFEFF")
    }

    private suspend fun recognize(uri: Uri): ReadCoachAttachment {
        val bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
            val scale = minOf(1.0, 2048.0 / maxOf(info.size.width, info.size.height))
            decoder.setTargetSize(maxOf(1, (info.size.width * scale).toInt()), maxOf(1, (info.size.height * scale).toInt()))
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
        val thumbnailScale = 96.0 / maxOf(bitmap.width, bitmap.height)
        val thumbnail = android.graphics.Bitmap.createScaledBitmap(bitmap, maxOf(1, (bitmap.width * thumbnailScale).toInt()), maxOf(1, (bitmap.height * thumbnailScale).toInt()), true)
        val preview = ByteArrayOutputStream().use { output ->
            thumbnail.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, output)
            output.toByteArray()
        }
        if (thumbnail !== bitmap) thumbnail.recycle()
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        return suspendCancellableCoroutine { continuation ->
            recognizer.process(InputImage.fromBitmap(bitmap, 0)).addOnCompleteListener { task ->
                try {
                    if (continuation.isActive) {
                        if (task.isSuccessful) {
                            // Sort all lines together to retain table-like reading order across blocks.
                            val fragments = task.result.textBlocks.flatMap { it.lines }.mapNotNull { line ->
                                line.boundingBox?.let { box -> space.sgym.core.model.CoachTextFragment(line.text, box.left, box.top, box.height()) }
                            }
                            continuation.resume(ReadCoachAttachment(space.sgym.core.model.coachScreenshotRows(fragments), preview))
                        } else continuation.resumeWithException(task.exception ?: IllegalStateException("Couldn't read screenshot."))
                    }
                } finally { recognizer.close(); bitmap.recycle() }
            }
        }
    }
}

@dagger.Module
@dagger.hilt.InstallIn(dagger.hilt.components.SingletonComponent::class)
internal interface CoachAttachmentModule {
    @dagger.Binds fun bindReader(reader: OnDeviceCoachAttachmentReader): CoachAttachmentReader
}
