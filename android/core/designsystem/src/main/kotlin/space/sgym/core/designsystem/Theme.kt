package space.sgym.core.designsystem

import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext

val DashboardSurface: Color
    @Composable get() = if (isSystemInDarkTheme()) Color(0xFF1E1F22) else Color.White

val DefaultAccent = Color(0xFF30A32E)

fun parseHexColor(hex: String, fallback: Color = DefaultAccent): Color {
    val clean = hex.removePrefix("#").trim()
    return try {
        if (clean.length == 6) {
            Color(android.graphics.Color.parseColor("#$clean"))
        } else fallback
    } catch (_: Exception) {
        fallback
    }
}

@Composable
fun SGymTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    accentColor: Color? = null,
    dynamicColor: Boolean = false,
    content: @Composable () -> Unit,
) {
    val accent = accentColor ?: DefaultAccent
    val colors = when {
        dynamicColor && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> {
            val context = LocalContext.current
            if (darkTheme) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
        }
        darkTheme -> darkColorScheme(
            primary = accent,
            onPrimary = Color.Black,
            background = Color(0xFF0B0B0C),
            surface = Color(0xFF151517),
        )
        else -> lightColorScheme(
            primary = accent,
            onPrimary = Color.White,
            background = Color(0xFFF7F7F8),
            surface = Color(0xFFF7F7F8),
        )
    }
    MaterialTheme(colorScheme = colors, typography = SGymTypography) {
        // Text without a typography style (bare `Text`, canvas labels) also gets Inter.
        androidx.compose.runtime.CompositionLocalProvider(
            androidx.compose.material3.LocalTextStyle provides androidx.compose.material3.LocalTextStyle.current.copy(fontFamily = InternFontFamily),
            content = content,
        )
    }
}
