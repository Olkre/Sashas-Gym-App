package space.sgym.feature.settings

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas as AndroidCanvas
import android.graphics.Color as AndroidColor
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.graphics.Rect
import android.net.Uri
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect as ComposeRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import java.io.ByteArrayOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import space.sgym.core.designsystem.FastIcons

internal const val PROFILE_CROP_MIN_ZOOM = 1f
internal const val PROFILE_CROP_MAX_ZOOM = 4f
internal const val PROFILE_CROP_MAX_OUTPUT_SIZE = 1024

internal data class NormalizedCropRect(
    val leftFrac: Float,
    val topFrac: Float,
    val sizeFracX: Float,
    val sizeFracY: Float,
)

internal data class PixelCropRect(
    val left: Int,
    val top: Int,
    val width: Int,
    val height: Int,
    val outputSize: Int,
)

internal object ProfilePhotoCropMath {
    fun baseScale(imageWidth: Int, imageHeight: Int, cropSidePx: Float): Float {
        if (imageWidth <= 0 || imageHeight <= 0 || cropSidePx <= 0f) return 1f
        return max(cropSidePx / imageWidth.toFloat(), cropSidePx / imageHeight.toFloat())
    }

    fun clampOffset(
        offsetX: Float,
        offsetY: Float,
        imageWidth: Int,
        imageHeight: Int,
        cropSidePx: Float,
        zoom: Float,
    ): Offset {
        val clampedZoom = zoom.coerceIn(PROFILE_CROP_MIN_ZOOM, PROFILE_CROP_MAX_ZOOM)
        val scale = baseScale(imageWidth, imageHeight, cropSidePx) * clampedZoom
        val maxX = max(0f, (imageWidth * scale - cropSidePx) / 2f)
        val maxY = max(0f, (imageHeight * scale - cropSidePx) / 2f)
        return Offset(
            x = offsetX.coerceIn(-maxX, maxX),
            y = offsetY.coerceIn(-maxY, maxY),
        )
    }

    fun scaleOffsetForZoom(
        offsetX: Float,
        offsetY: Float,
        oldZoom: Float,
        newZoom: Float,
        imageWidth: Int,
        imageHeight: Int,
        cropSidePx: Float,
    ): Offset {
        val clampedZoom = newZoom.coerceIn(PROFILE_CROP_MIN_ZOOM, PROFILE_CROP_MAX_ZOOM)
        val ratio = if (oldZoom > 0f) clampedZoom / oldZoom else 1f
        return clampOffset(
            offsetX = offsetX * ratio,
            offsetY = offsetY * ratio,
            imageWidth = imageWidth,
            imageHeight = imageHeight,
            cropSidePx = cropSidePx,
            zoom = clampedZoom,
        )
    }

    fun computeNormalizedCrop(
        imageWidth: Int,
        imageHeight: Int,
        cropSidePx: Float,
        zoom: Float,
        offsetX: Float,
        offsetY: Float,
    ): NormalizedCropRect {
        if (imageWidth <= 0 || imageHeight <= 0 || cropSidePx <= 0f) {
            return NormalizedCropRect(0f, 0f, 1f, 1f)
        }
        val clampedZoom = zoom.coerceIn(PROFILE_CROP_MIN_ZOOM, PROFILE_CROP_MAX_ZOOM)
        val scale = baseScale(imageWidth, imageHeight, cropSidePx) * clampedZoom
        val srcSize = min(min(imageWidth.toFloat(), imageHeight.toFloat()), cropSidePx / scale)
        val centerX = imageWidth / 2f - offsetX / scale
        val centerY = imageHeight / 2f - offsetY / scale
        val left = (centerX - srcSize / 2f).coerceIn(0f, max(0f, imageWidth - srcSize))
        val top = (centerY - srcSize / 2f).coerceIn(0f, max(0f, imageHeight - srcSize))
        return NormalizedCropRect(
            leftFrac = (left / imageWidth).coerceIn(0f, 1f),
            topFrac = (top / imageHeight).coerceIn(0f, 1f),
            sizeFracX = (srcSize / imageWidth).coerceIn(0f, 1f),
            sizeFracY = (srcSize / imageHeight).coerceIn(0f, 1f),
        )
    }

    fun toPixelCropRect(
        normalized: NormalizedCropRect,
        targetWidth: Int,
        targetHeight: Int,
        maxOutputSize: Int = PROFILE_CROP_MAX_OUTPUT_SIZE,
    ): PixelCropRect {
        val safeW = targetWidth.coerceAtLeast(1)
        val safeH = targetHeight.coerceAtLeast(1)
        val rawW = (normalized.sizeFracX * safeW).roundToInt().coerceIn(1, safeW)
        val rawH = (normalized.sizeFracY * safeH).roundToInt().coerceIn(1, safeH)
        val side = min(rawW, rawH).coerceAtLeast(1)
        val left = (normalized.leftFrac * safeW).roundToInt().coerceIn(0, max(0, safeW - side))
        val top = (normalized.topFrac * safeH).roundToInt().coerceIn(0, max(0, safeH - side))
        val out = min(maxOutputSize, side).coerceAtLeast(1)
        return PixelCropRect(left = left, top = top, width = side, height = side, outputSize = out)
    }
}

private fun decodeScaledBitmap(context: Context, uri: Uri, maxSide: Int): Bitmap {
    val source = ImageDecoder.createSource(context.contentResolver, uri)
    return ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
        val longest = maxOf(info.size.width, info.size.height)
        if (longest > maxSide) {
            val scale = maxSide.toFloat() / longest.toFloat()
            decoder.setTargetSize(
                (info.size.width * scale).toInt().coerceAtLeast(1),
                (info.size.height * scale).toInt().coerceAtLeast(1),
            )
        }
        decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
    }
}

private fun encodeCroppedJpeg(
    context: Context,
    uri: Uri,
    normalized: NormalizedCropRect,
): ByteArray {
    val sourceBitmap = decodeScaledBitmap(context, uri, maxSide = 3072)
    var outBitmap: Bitmap? = null
    return try {
        val rect = ProfilePhotoCropMath.toPixelCropRect(
            normalized = normalized,
            targetWidth = sourceBitmap.width,
            targetHeight = sourceBitmap.height,
        )
        outBitmap = Bitmap.createBitmap(rect.outputSize, rect.outputSize, Bitmap.Config.ARGB_8888)
        val canvas = AndroidCanvas(outBitmap)
        canvas.drawColor(AndroidColor.WHITE)
        val srcRect = Rect(rect.left, rect.top, rect.left + rect.width, rect.top + rect.height)
        val dstRect = Rect(0, 0, rect.outputSize, rect.outputSize)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawBitmap(sourceBitmap, srcRect, dstRect, paint)
        ByteArrayOutputStream().use { output ->
            check(outBitmap.compress(Bitmap.CompressFormat.JPEG, 85, output))
            output.toByteArray()
        }
    } finally {
        outBitmap?.recycle()
        sourceBitmap.recycle()
    }
}

@Composable
internal fun ProfilePhotoCropDialog(
    uri: Uri,
    onDismiss: () -> Unit,
    onConfirm: (ByteArray) -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current

    var previewBitmap by remember(uri) { mutableStateOf<ImageBitmap?>(null) }
    var loadError by remember(uri) { mutableStateOf<String?>(null) }
    var zoom by remember(uri) { mutableFloatStateOf(PROFILE_CROP_MIN_ZOOM) }
    var offset by remember(uri) { mutableStateOf(Offset.Zero) }
    var stageSizePx by remember { mutableStateOf(IntSize.Zero) }
    var saving by remember { mutableStateOf(false) }

    val insetPx = with(density) { 20.dp.toPx() }
    val cropSidePx = max(1f, min(stageSizePx.width, stageSizePx.height).toFloat() - insetPx * 2f)

    LaunchedEffect(uri) {
        loadError = null
        previewBitmap = null
        try {
            val decoded = withContext(Dispatchers.IO) {
                decodeScaledBitmap(context.applicationContext, uri, maxSide = 1440)
            }
            previewBitmap = decoded.asImageBitmap()
        } catch (_: Exception) {
            loadError = "Couldn't read that photo. Please choose another."
        }
    }

    val currentBitmap by rememberUpdatedState(previewBitmap)
    val currentZoom by rememberUpdatedState(zoom)
    val currentOffset by rememberUpdatedState(offset)
    val currentCropSide by rememberUpdatedState(cropSidePx)

    val applyZoom: (Float) -> Unit = { target ->
        val bmp = currentBitmap
        val nextZoom = target.coerceIn(PROFILE_CROP_MIN_ZOOM, PROFILE_CROP_MAX_ZOOM)
        if (bmp != null && currentCropSide > 1f) {
            offset = ProfilePhotoCropMath.scaleOffsetForZoom(
                offsetX = currentOffset.x,
                offsetY = currentOffset.y,
                oldZoom = currentZoom,
                newZoom = nextZoom,
                imageWidth = bmp.width,
                imageHeight = bmp.height,
                cropSidePx = currentCropSide,
            )
        }
        zoom = nextZoom
    }

    val isAdjusted = zoom > 1.001f || offset.getDistance() > 0.5f

    Dialog(
        onDismissRequest = { if (!saving) onDismiss() },
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Surface(
            modifier = Modifier.fillMaxSize(),
            color = Color(0xFF0B0B0D),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .statusBarsPadding()
                    .navigationBarsPadding()
                    .padding(horizontal = 16.dp, vertical = 12.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    TextButton(enabled = !saving, onClick = onDismiss) {
                        Text("Cancel", color = Color.White.copy(alpha = 0.85f))
                    }
                    Text(
                        "Crop photo",
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = Color.White,
                    )
                    TextButton(
                        enabled = !saving && isAdjusted,
                        onClick = {
                            zoom = PROFILE_CROP_MIN_ZOOM
                            offset = Offset.Zero
                        },
                    ) {
                        Text(
                            "Reset",
                            color = if (isAdjusted) Color.White else Color.White.copy(alpha = 0.3f),
                        )
                    }
                }

                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth(),
                    contentAlignment = Alignment.Center,
                ) {
                    val bmp = previewBitmap
                    when {
                        loadError != null -> {
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(12.dp),
                                modifier = Modifier.padding(24.dp),
                            ) {
                                Text(loadError!!, color = Color.White.copy(alpha = 0.85f))
                                Button(onClick = onDismiss) { Text("Close") }
                            }
                        }
                        bmp == null -> {
                            CircularProgressIndicator(color = Color.White)
                        }
                        else -> {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .aspectRatio(1f)
                                    .clipToBounds()
                                    .background(Color.Black)
                                    .onSizeChanged { newSize ->
                                        stageSizePx = newSize
                                        val nextCropSide = max(
                                            1f,
                                            min(newSize.width, newSize.height).toFloat() - insetPx * 2f,
                                        )
                                        offset = ProfilePhotoCropMath.clampOffset(
                                            offsetX = offset.x,
                                            offsetY = offset.y,
                                            imageWidth = bmp.width,
                                            imageHeight = bmp.height,
                                            cropSidePx = nextCropSide,
                                            zoom = zoom,
                                        )
                                    }
                                    .pointerInput(bmp) {
                                        detectTransformGestures { _, pan, gestureZoom, _ ->
                                            if (saving || currentCropSide <= 1f) return@detectTransformGestures
                                            val nextZoom = (currentZoom * gestureZoom)
                                                .coerceIn(PROFILE_CROP_MIN_ZOOM, PROFILE_CROP_MAX_ZOOM)
                                            val scaled = ProfilePhotoCropMath.scaleOffsetForZoom(
                                                offsetX = currentOffset.x,
                                                offsetY = currentOffset.y,
                                                oldZoom = currentZoom,
                                                newZoom = nextZoom,
                                                imageWidth = bmp.width,
                                                imageHeight = bmp.height,
                                                cropSidePx = currentCropSide,
                                            )
                                            offset = ProfilePhotoCropMath.clampOffset(
                                                offsetX = scaled.x + pan.x,
                                                offsetY = scaled.y + pan.y,
                                                imageWidth = bmp.width,
                                                imageHeight = bmp.height,
                                                cropSidePx = currentCropSide,
                                                zoom = nextZoom,
                                            )
                                            zoom = nextZoom
                                        }
                                    }
                                    .pointerInput(bmp) {
                                        detectTapGestures(
                                            onDoubleTap = {
                                                if (saving) return@detectTapGestures
                                                if (currentZoom > 1.2f) {
                                                    zoom = PROFILE_CROP_MIN_ZOOM
                                                    offset = Offset.Zero
                                                } else {
                                                    applyZoom(2f)
                                                }
                                            },
                                        )
                                    },
                            ) {
                                Canvas(Modifier.fillMaxSize()) {
                                    val side = max(1f, min(size.width, size.height) - insetPx * 2f)
                                    val scale = ProfilePhotoCropMath.baseScale(bmp.width, bmp.height, side) * zoom
                                    val drawW = bmp.width * scale
                                    val drawH = bmp.height * scale
                                    val left = (size.width / 2f + offset.x - drawW / 2f).roundToInt()
                                    val top = (size.height / 2f + offset.y - drawH / 2f).roundToInt()

                                    drawImage(
                                        image = bmp,
                                        dstOffset = IntOffset(left, top),
                                        dstSize = IntSize(drawW.roundToInt().coerceAtLeast(1), drawH.roundToInt().coerceAtLeast(1)),
                                        filterQuality = FilterQuality.Medium,
                                    )

                                    val stagePath = Path().apply {
                                        addRect(ComposeRect(0f, 0f, size.width, size.height))
                                    }
                                    val circleLeft = (size.width - side) / 2f
                                    val circleTop = (size.height - side) / 2f
                                    val circlePath = Path().apply {
                                        addOval(ComposeRect(circleLeft, circleTop, circleLeft + side, circleTop + side))
                                    }
                                    val scrimPath = Path().apply {
                                        op(stagePath, circlePath, PathOperation.Difference)
                                    }
                                    drawPath(scrimPath, color = Color.Black.copy(alpha = 0.6f))
                                    drawCircle(
                                        color = Color.White.copy(alpha = 0.85f),
                                        radius = side / 2f,
                                        center = Offset(size.width / 2f, size.height / 2f),
                                        style = Stroke(width = 1.5.dp.toPx()),
                                    )
                                }
                            }
                        }
                    }
                }

                if (previewBitmap != null && loadError == null) {
                    Column(
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                        modifier = Modifier.padding(top = 12.dp, bottom = 8.dp),
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            IconButton(
                                enabled = !saving && zoom > PROFILE_CROP_MIN_ZOOM,
                                onClick = { applyZoom(zoom - 0.25f) },
                            ) {
                                Icon(
                                    FastIcons.Minus,
                                    contentDescription = "Zoom out",
                                    tint = Color.White.copy(alpha = if (zoom > PROFILE_CROP_MIN_ZOOM) 0.9f else 0.35f),
                                    modifier = Modifier.size(18.dp),
                                )
                            }
                            Slider(
                                value = zoom,
                                onValueChange = applyZoom,
                                valueRange = PROFILE_CROP_MIN_ZOOM..PROFILE_CROP_MAX_ZOOM,
                                enabled = !saving,
                                colors = SliderDefaults.colors(
                                    thumbColor = Color.White,
                                    activeTrackColor = MaterialTheme.colorScheme.primary,
                                    inactiveTrackColor = Color.White.copy(alpha = 0.24f),
                                ),
                                modifier = Modifier.weight(1f),
                            )
                            IconButton(
                                enabled = !saving && zoom < PROFILE_CROP_MAX_ZOOM,
                                onClick = { applyZoom(zoom + 0.25f) },
                            ) {
                                Icon(
                                    FastIcons.Plus,
                                    contentDescription = "Zoom in",
                                    tint = Color.White.copy(alpha = if (zoom < PROFILE_CROP_MAX_ZOOM) 0.9f else 0.35f),
                                    modifier = Modifier.size(18.dp),
                                )
                            }
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                "Drag or pinch to adjust",
                                style = MaterialTheme.typography.bodySmall,
                                color = Color.White.copy(alpha = 0.65f),
                            )
                            Spacer(Modifier.size(8.dp))
                            Button(
                                enabled = !saving && stageSizePx.width > 0,
                                shape = CircleShape,
                                onClick = {
                                    val bmp = previewBitmap ?: return@Button
                                    saving = true
                                    val normalized = ProfilePhotoCropMath.computeNormalizedCrop(
                                        imageWidth = bmp.width,
                                        imageHeight = bmp.height,
                                        cropSidePx = cropSidePx,
                                        zoom = zoom,
                                        offsetX = offset.x,
                                        offsetY = offset.y,
                                    )
                                    scope.launch {
                                        try {
                                            val bytes = withContext(Dispatchers.IO) {
                                                encodeCroppedJpeg(context.applicationContext, uri, normalized)
                                            }
                                            onConfirm(bytes)
                                        } catch (_: Exception) {
                                            loadError = "Couldn't crop that photo. Please try again."
                                            saving = false
                                        }
                                    }
                                },
                            ) {
                                if (saving) {
                                    CircularProgressIndicator(
                                        modifier = Modifier.size(16.dp),
                                        strokeWidth = 2.dp,
                                        color = MaterialTheme.colorScheme.onPrimary,
                                    )
                                    Spacer(Modifier.size(8.dp))
                                    Text("Saving…")
                                } else {
                                    Text("Save photo")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
