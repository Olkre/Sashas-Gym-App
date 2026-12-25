package space.sgym.core.designsystem.bodymap

import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import space.sgym.core.model.BodyMapGender

internal interface BodyMapSvgData {
    val bounds: Size
    val heads: List<Path>
    val musclePaths: Map<Int, List<Path>>
}

object BodyMapRegistry {
    internal fun dataFor(gender: BodyMapGender): BodyMapSvgData = when (gender) {
        BodyMapGender.MALE -> MaleBodyMapSvg
        BodyMapGender.FEMALE -> FemaleBodyMapSvg
    }
}
