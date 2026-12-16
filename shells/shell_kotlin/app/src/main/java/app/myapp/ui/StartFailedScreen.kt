package app.myapp.ui

import android.content.ClipData
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import app.myapp.core.NotSetAsideShown
import app.myapp.core.StartFailure
import app.myapp.core.phrase
import app.myapp.schema.ShellPhrase_Cancel
import app.myapp.schema.ShellPhrase_CopyError
import app.myapp.schema.ShellPhrase_NotSetAside
import app.myapp.schema.ShellPhrase_StartFresh
import app.myapp.schema.ShellPhrase_StartFreshConfirm
import app.myapp.schema.ShellPhrase_StartFreshConfirmTitle
import app.myapp.schema.ShellPhrase_TryAgain
import app.myapp.schema.StartAction
import app.myapp.schema.text
import kotlinx.coroutines.launch

/**
 * The screen of a start that failed: what to do, the core's text of the
 * error, and the actions the failure offers, scrolled when they do not fit,
 * inside the system bars. Padded by the app's constants of a failed open's
 * answer; without them (an open not made), no padding.
 *
 * @param notSetAside why "Start fresh" did not set the state aside; none before it was asked, or when it was.
 */
@Composable
fun StartFailedScreen(failure: StartFailure, notSetAside: NotSetAsideShown?, tryAgain: () -> Unit, startFresh: () -> Unit) {
    val context = LocalContext.current
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()
    var confirmingStartFresh by remember { mutableStateOf(false) }
    val core = failure.constants?.let(::CoreTheme)
    // "Start fresh" not once a refused rename may have left files renamed.
    val actions = failure.help?.actions.orEmpty().filter { it != StartAction.StartFresh || notSetAside?.mayStartFresh ?: true }
    val copied = listOfNotNull(failure.message, notSetAside?.reason).joinToString("\n")
    Column(
        Modifier
            .fillMaxSize()
            .safeDrawingPadding()
            .verticalScroll(rememberScrollState())
            .then(core?.let { Modifier.padding(it.screen) } ?: Modifier),
        verticalArrangement = Arrangement.spacedBy(Spacing.related),
    ) {
        failure.help?.let { Text(it.instruction.phrase.text(context), style = Texts.body) }
        SelectionContainer {
            Text(failure.errorLine.text(context), style = Texts.caption, color = Colors.secondary)
        }
        notSetAside?.let {
            SelectionContainer {
                Text(
                    ShellPhrase_NotSetAside(it.reason).text(context),
                    style = Texts.caption,
                    color = core?.refusal ?: Colors.secondary,
                )
            }
        }
        actions.forEach { action ->
            when (action) {
                StartAction.TryAgain -> TextButton(onClick = tryAgain, modifier = Modifier.heightIn(min = Sizes.touch)) {
                    Text(ShellPhrase_TryAgain.text(context))
                }
                StartAction.StartFresh -> TextButton(
                    onClick = { confirmingStartFresh = true },
                    modifier = Modifier.heightIn(min = Sizes.touch),
                ) { Text(ShellPhrase_StartFresh.text(context)) }
            }
        }
        TextButton(
            onClick = { scope.launch { clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(null, copied))) } },
            modifier = Modifier.heightIn(min = Sizes.touch),
        ) { Text(ShellPhrase_CopyError.text(context)) }
    }
    if (confirmingStartFresh) {
        AlertDialog(
            onDismissRequest = { confirmingStartFresh = false },
            title = { Text(ShellPhrase_StartFreshConfirmTitle.text(context)) },
            text = { Text(ShellPhrase_StartFreshConfirm.text(context)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmingStartFresh = false
                    startFresh()
                }) { Text(ShellPhrase_StartFresh.text(context)) }
            },
            dismissButton = { TextButton(onClick = { confirmingStartFresh = false }) { Text(ShellPhrase_Cancel.text(context)) } },
        )
    }
}
