import OSLog
import SwiftUI
import UIKit

/// Why the core did not start, as the open's answer says it – why and
/// whether opening again may work are the answer's, never the shell's
/// guess –, or as the platform said it when the open was not made; and
/// what the screen tells and offers for it, the core's start-failed rule
/// (`help`).
struct StartFailure {
    /// Why, as Amboss read it off what failed; `nil` for an open not made
    /// at all (a bug: the core was not reached).
    let reason: OpenFailure?
    /// Whether opening again may work, as the answer says it.
    let mayOpenAgain: Bool
    /// The core's text of the error, or why the open was not made: shown
    /// and copied for a report.
    let message: String
    /// The app's constants of a failed open's answer; none for an open not
    /// made.
    let constants: AppConstants?
    /// What the screen tells and offers: the core's start-failed rule,
    /// asked through its shell function – no runtime is needed –; `nil`
    /// (logged) where it could not be asked, the screen then tells the
    /// error's line alone.
    let help: StartHelp?

    /// The failure, its help asked of the core through `fns`.
    init(
        reason: OpenFailure?, mayOpenAgain: Bool, message: String, constants: AppConstants?,
        fns: ShellFns = ShellFns(call: AmbossShellRuntime.call)
    ) {
        self.reason = reason
        self.mayOpenAgain = mayOpenAgain
        self.message = message
        self.constants = constants
        do {
            help = try fns.startHelp(reason: reason, mayOpenAgain: mayOpenAgain)
        } catch {
            Logger(subsystem: "app.myapp", category: "app").error(
                "The start-failed rule could not be asked: \(error, privacy: .public)")
            help = nil
        }
    }

    /// An open not made at all, and why.
    static func notMade(_ reason: String, fns: ShellFns = ShellFns(call: AmbossShellRuntime.call)) -> StartFailure {
        StartFailure(reason: nil, mayOpenAgain: false, message: reason, constants: nil, fns: fns)
    }

    /// The line under the instruction – the only line where the rule could
    /// not be asked –: the core's text of the error.
    var errorLine: CorePhrase { .startFailed(reason: message) }
}

extension StartInstruction {
    /// The phrase the screen words it with: the catalog's
    /// `start-failed-<instruction>`.
    var phrase: CorePhrase {
        switch self {
        case .storageFull: .startFailedStorageFull
        case .noAccess: .startFailedNoAccess
        case .unreadable: .startFailedUnreadable
        case .newerVersion: .startFailedNewerVersion
        case .bug: .startFailedBug
        case .other: .startFailedOther
        }
    }
}

/// Why "Start fresh" did not set the state aside, as the screen shows it.
nonisolated struct NotSetAsideShown: Sendable, Equatable {
    /// The text: why, and – for a rename refused – the files that may lie
    /// under their new names.
    let reason: String
    /// Whether "Start fresh" stays offered: not after a rename was refused,
    /// which may have left files renamed.
    let mayStartFresh: Bool
}

/// The screen of a start that failed: what to do, the core's text of the
/// error, and the actions the failure offers, scrolled when they do not
/// fit. Padded by the app's constants of a failed open's answer; without
/// them (an open not made), the platform's padding.
struct StartFailedScreen: View {
    let failure: StartFailure
    /// Why "Start fresh" did not set the state aside; none before it was
    /// asked, or when it was.
    let notSetAside: NotSetAsideShown?
    let tryAgain: () -> Void
    let startFresh: () -> Void

    @State private var confirmingStartFresh = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.related) {
                if let help = failure.help {
                    Text(help.instruction.phrase.text)
                        .font(Theme.Text.body)
                }
                Text(failure.errorLine.text)
                    .font(Theme.Text.caption)
                    .foregroundStyle(Theme.Colors.secondary)
                    .textSelection(.enabled)
                if let notSetAside {
                    Text(ShellPhrase.notSetAside(reason: notSetAside.reason).text)
                        .font(Theme.Text.caption)
                        .foregroundStyle(failure.constants.map { Theme.Core($0).refusal } ?? Theme.Colors.secondary)
                        .textSelection(.enabled)
                }
                ForEach(actions, id: \.self) { action in
                    switch action {
                    case .tryAgain:
                        Button(ShellPhrase.tryAgain.text, action: tryAgain)
                            .frame(minHeight: Theme.Size.touch)
                    case .startFresh:
                        Button(ShellPhrase.startFresh.text) { confirmingStartFresh = true }
                            .frame(minHeight: Theme.Size.touch)
                    }
                }
                Button(ShellPhrase.copyError.text) { UIPasteboard.general.string = copied }
                    .frame(minHeight: Theme.Size.touch)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.all, failure.constants.map { Theme.Core($0).screen })
        }
        .alert(ShellPhrase.startFreshConfirmTitle.text, isPresented: $confirmingStartFresh) {
            Button(ShellPhrase.startFresh.text, action: startFresh)
            Button(ShellPhrase.cancel.text, role: .cancel) {}
        } message: {
            Text(ShellPhrase.startFreshConfirm.text)
        }
    }

    /// The failure's actions; "Start fresh" not once a refused rename may
    /// have left files renamed.
    private var actions: [StartAction] {
        (failure.help?.actions ?? []).filter { $0 != .startFresh || notSetAside?.mayStartFresh ?? true }
    }

    /// What "Copy the error text" copies: the core's text, and why the
    /// state was not set aside where it was not.
    private var copied: String {
        [failure.message, notSetAside?.reason].compactMap { $0 }.joined(separator: "\n")
    }
}
