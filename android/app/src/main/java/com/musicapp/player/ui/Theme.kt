package com.musicapp.player.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

/** Same palette as the iOS app's `Theme`. */
object AppColors {
    val Accent = Color(0xFFFA2F62)
    val AccentSecondary = Color(0xFFFF7A45)
    val Background = Color(0xFF0A0A0D)
    val Card = Color(0xFF1C1C1E)
    val Stroke = Color(0x1AFFFFFF)
    val Secondary = Color(0x99EBEBF5)
    val AccentGradient = Brush.linearGradient(listOf(Accent, AccentSecondary))
}

private val colors = darkColorScheme(
    primary = AppColors.Accent,
    onPrimary = Color.White,
    secondary = AppColors.AccentSecondary,
    background = AppColors.Background,
    onBackground = Color.White,
    surface = AppColors.Background,
    onSurface = Color.White,
    surfaceVariant = AppColors.Card,
    onSurfaceVariant = AppColors.Secondary,
    surfaceContainer = Color(0xFF141417),
    surfaceContainerHigh = AppColors.Card,
    outline = AppColors.Stroke,
)

private val typography = Typography().run {
    copy(
        displaySmall = displaySmall.copy(fontWeight = FontWeight.Black, letterSpacing = (-0.5).sp),
        headlineMedium = headlineMedium.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = (-0.5).sp),
        headlineSmall = headlineSmall.copy(fontWeight = FontWeight.ExtraBold),
        titleLarge = titleLarge.copy(fontWeight = FontWeight.Bold),
        titleMedium = titleMedium.copy(fontWeight = FontWeight.SemiBold),
    )
}

val CapsLabel = TextStyle(fontSize = 11.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp)

@Composable
fun MusicAppTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = colors, typography = typography, content = content)
}
