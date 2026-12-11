package app.myapp.core

import android.util.Log
import app.myapp.schema.AppConstants
import app.myapp.schema.OpenFailure
import app.myapp.schema.ShellFns
import app.myapp.schema.StartHelp
import app.myapp.schema.StartInstruction
import app.myapp.schema.TextPhrase
import app.myapp.schema.TextPhrase_StartFailed
import app.myapp.schema.TextPhrase_StartFailedBug
import app.myapp.schema.TextPhrase_StartFailedNewerVersion
import app.myapp.schema.TextPhrase_StartFailedNoAccess
import app.myapp.schema.TextPhrase_StartFailedOther
import app.myapp.schema.TextPhrase_StartFailedStorageFull
import app.myapp.schema.TextPhrase_StartFailedUnreadable
import ch.smithery.amboss.shell.ShellFailure

/**
 * Why the core did not start, as the open's answer says it – why and whether
 * opening again may work are the answer's, never the shell's guess –, or as
 * the platform said it when the open was not made; and what the screen tells
 * and offers for it, the core's start-failed rule ([help]).
 *
 * @property reason why, as Amboss read it off what failed; `null` for an open not made at all (a bug: the core was not reached).
 * @property mayOpenAgain whether opening again may work, as the answer says it.
 * @property message the core's text of the error, or why the open was not made: shown and copied for a report.
 * @property constants the app's constants of a failed open's answer; none for an open not made.
 * @property help what the screen tells and offers, the core's rule; `null` where it could not be asked – the app's library not loaded, the call failed (logged) –: the screen then tells the error's line alone.
 */
data class StartFailure(
    val reason: OpenFailure?,
    val mayOpenAgain: Boolean,
    val message: String,
    val constants: AppConstants?,
    val help: StartHelp?,
) {
    /** The line under the instruction – the only line where the rule could not be asked –: the core's text of the error. */
    val errorLine: TextPhrase get() = TextPhrase_StartFailed(message)

    companion object {
        /**
         * The failure, its help asked of the core's start-failed rule through
         * [fns] – its shell function, which needs no runtime –; none asked
         * where [fns] is `null` (the app's library did not load).
         */
        fun of(reason: OpenFailure?, mayOpenAgain: Boolean, message: String, constants: AppConstants?, fns: ShellFns?) =
            StartFailure(reason, mayOpenAgain, message, constants, fns?.let { help(it, reason, mayOpenAgain) })

        /** An open not made at all, and why. */
        fun notMade(reason: String, fns: ShellFns?) =
            of(reason = null, mayOpenAgain = false, message = reason, constants = null, fns = fns)

        private fun help(fns: ShellFns, reason: OpenFailure?, mayOpenAgain: Boolean): StartHelp? =
            try {
                fns.startHelp(reason, mayOpenAgain)
            } catch (failure: ShellFailure) {
                Log.e("myapp", "the start-failed rule: ${CoreError.of(failure).message}")
                null
            } catch (unreadable: RuntimeException) {
                Log.e("myapp", "the start-failed rule's answer is unreadable", unreadable)
                null
            }
    }
}

/** The phrase the screen words it with: the catalog's `start-failed-<instruction>`. */
val StartInstruction.phrase: TextPhrase
    get() = when (this) {
        StartInstruction.StorageFull -> TextPhrase_StartFailedStorageFull
        StartInstruction.NoAccess -> TextPhrase_StartFailedNoAccess
        StartInstruction.Unreadable -> TextPhrase_StartFailedUnreadable
        StartInstruction.NewerVersion -> TextPhrase_StartFailedNewerVersion
        StartInstruction.Bug -> TextPhrase_StartFailedBug
        StartInstruction.Other -> TextPhrase_StartFailedOther
    }

/**
 * Why "Start fresh" did not set the state aside, as the screen shows it.
 *
 * @property reason why, and – for a rename refused – the files that may lie under their new names.
 * @property mayStartFresh whether "Start fresh" stays offered: not after a rename was refused, which may have left files renamed.
 */
data class NotSetAsideShown(val reason: String, val mayStartFresh: Boolean)
