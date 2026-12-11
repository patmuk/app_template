package app.myapp.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.myapp.core.CoreClient
import app.myapp.schema.AppConstants
import app.myapp.schema.Swatch

// Every design value the screens use, from the scales of
// UI_DESIGN_PRINCIPLES.md, named as in the Swift shell's Theme.swift. A
// screen reads a token by name; a new one snaps to those scales, and an
// existing one is reused first. A token only this platform needs says so.
// The tokens every shell shares come from the core (CoreTheme).

object Spacing {
    /** Icon and label, title and subtitle. */
    val detail = 4.dp

    /** Related items glued together. */
    val related = 8.dp
}

object Sizes {
    /** The smallest a tap target is. */
    val touch = 48.dp

    /** An icon beside a line of text. */
    val icon = 24.dp
}

object Texts {
    /** The top bar's title. Compose only: SwiftUI's navigation bar sets its own. */
    val title = TextStyle(fontSize = 24.sp)

    /** The lines of a list, a field's text, a message. */
    val body = TextStyle(fontSize = 17.sp)

    /** What a line says about itself: when, how many. */
    val caption = TextStyle(fontSize = 13.sp)
}

object Colors {
    /** What stands forward: an open item. */
    val primary: Color
        @Composable get() = MaterialTheme.colorScheme.onSurface

    /** What stands back: a caption, a finished item. */
    val secondary: Color
        @Composable get() = MaterialTheme.colorScheme.onSurfaceVariant

    /** Behind a bar at the screen's edge. */
    val bar: Color
        @Composable get() = MaterialTheme.colorScheme.surfaceContainer
}

/**
 * The tokens the core hands every shell with the open's answer – the app's
 * constants (`AppConstants`, `app_core/presentation`), a failed open's too –,
 * the same in every shell and kept by none: a screen reads them from its
 * client ([CoreClient.theme]), the start-failed screen from the failed
 * open's answer.
 */
class CoreTheme(constants: AppConstants) {
    /** The screen's padding, unrelated lines. */
    val screen: Dp = constants.screenSpacing.toInt().dp

    /** A refusal the user can answer. */
    val refusal: Color = constants.palette.refusal.color()
}

/** The core's tokens, as the open's answer handed them. */
val CoreClient.theme: CoreTheme get() = CoreTheme(constants)

/** The core's colour (a byte per sRGB channel), opaque. */
private fun Swatch.color(): Color = Color(red.toInt(), green.toInt(), blue.toInt())

/** The app's Material theme: the system's light or dark scheme. */
@Composable
fun MyAppTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme(), content = content)
}
