package space.sgym.feature.settings

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ProfilePhotoCropTest {

    @Test
    fun baseScaleCoversSquareCropForLandscapeAndPortraitImages() {
        val cropSide = 300f
        assertEquals(0.5f, ProfilePhotoCropMath.baseScale(1200, 600, cropSide), 1e-4f)
        assertEquals(0.5f, ProfilePhotoCropMath.baseScale(600, 1200, cropSide), 1e-4f)
        assertEquals(1f, ProfilePhotoCropMath.baseScale(300, 300, cropSide), 1e-4f)
    }

    @Test
    fun centeredDefaultCropTakesCenterSquare() {
        val normalized = ProfilePhotoCropMath.computeNormalizedCrop(
            imageWidth = 1200,
            imageHeight = 600,
            cropSidePx = 300f,
            zoom = 1f,
            offsetX = 0f,
            offsetY = 0f,
        )
        val rect = ProfilePhotoCropMath.toPixelCropRect(normalized, targetWidth = 1200, targetHeight = 600)
        assertEquals(300, rect.left)
        assertEquals(0, rect.top)
        assertEquals(600, rect.width)
        assertEquals(600, rect.height)
        assertEquals(600, rect.outputSize)
    }

    @Test
    fun panOffsetClampsWithinImageEdgesAndScalesWithZoom() {
        val clamped = ProfilePhotoCropMath.clampOffset(
            offsetX = 999f,
            offsetY = -999f,
            imageWidth = 1200,
            imageHeight = 600,
            cropSidePx = 300f,
            zoom = 1f,
        )
        // Rendered width at zoom 1 is 600px, crop is 300px -> maxX is 150px; height is 300px -> maxY is 0px.
        assertEquals(150f, clamped.x, 1e-3f)
        assertEquals(0f, clamped.y, 1e-3f)

        val scaled = ProfilePhotoCropMath.scaleOffsetForZoom(
            offsetX = 100f,
            offsetY = 0f,
            oldZoom = 2f,
            newZoom = 1f,
            imageWidth = 1200,
            imageHeight = 600,
            cropSidePx = 300f,
        )
        assertEquals(50f, scaled.x, 1e-3f)
        assertEquals(0f, scaled.y, 1e-3f)
    }

    @Test
    fun zoomedCropCapsOutputAtMaxSize() {
        val normalized = ProfilePhotoCropMath.computeNormalizedCrop(
            imageWidth = 4000,
            imageHeight = 4000,
            cropSidePx = 300f,
            zoom = 2f,
            offsetX = 0f,
            offsetY = 0f,
        )
        val rect = ProfilePhotoCropMath.toPixelCropRect(normalized, targetWidth = 4000, targetHeight = 4000)
        assertEquals(1000, rect.left)
        assertEquals(1000, rect.top)
        assertEquals(2000, rect.width)
        assertEquals(PROFILE_CROP_MAX_OUTPUT_SIZE, rect.outputSize)
        assertTrue(rect.left + rect.width <= 4000)
    }
}
