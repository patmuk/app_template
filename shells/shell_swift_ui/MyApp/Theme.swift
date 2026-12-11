import SwiftUI

/// Every design value the screens use, from the scales of
/// `UI_DESIGN_PRINCIPLES.md`, named as in the Compose shell's `Theme.kt`.
/// A screen reads a token by name; a new one snaps to those scales, and an
/// existing one is reused first. A token only this platform needs says so.
/// The tokens every shell shares come from the core (`Theme.Core`).
enum Theme {
    enum Spacing {
        /// Icon and label, title and subtitle.
        static let detail: CGFloat = 4
        /// Related items glued together.
        static let related: CGFloat = 8
    }

    enum Size {
        /// The smallest a tap target is.
        static let touch: CGFloat = 44
        /// An icon beside a line of text.
        static let icon: CGFloat = 24
    }

    enum Radius {
        /// A text field, a button. SwiftUI only: Material's controls draw
        /// their own.
        static let control: CGFloat = 8
    }

    enum Text {
        /// The lines of a list, a field's text, a message.
        static let body = Font.system(size: 17)
        /// What a line says about itself: when, how many.
        static let caption = Font.system(size: 13)
    }

    enum Colors {
        /// What stands forward: an open item.
        static let primary = Color.primary
        /// What stands back: a caption, a finished item.
        static let secondary = Color.secondary
        /// Behind a text field. SwiftUI only: Material's fields draw their
        /// own.
        static let field = Color(uiColor: .secondarySystemBackground)
        /// Behind a bar at the screen's edge.
        static let bar = Material.bar
    }

    /// The tokens the core hands every shell with the open's answer – the
    /// app's constants (`AppConstants`, `app_core/presentation`), a failed
    /// open's too –, the same in every shell and kept by none: a screen
    /// reads them from its client (`CoreClient.theme`), the start-failed
    /// screen from the failed open's answer.
    struct Core {
        /// The screen's padding, unrelated lines.
        let screen: CGFloat
        /// A refusal the user can answer.
        let refusal: Color

        init(_ constants: AppConstants) {
            screen = CGFloat(constants.screenSpacing)
            refusal = Color(constants.palette.refusal)
        }
    }
}

extension Color {
    /// The core's colour (`Swatch`, a byte per sRGB channel), opaque.
    init(_ swatch: Swatch) {
        self.init(
            .sRGB, red: Double(swatch.red) / 255, green: Double(swatch.green) / 255,
            blue: Double(swatch.blue) / 255)
    }
}

extension CoreClient {
    /// The core's tokens, as the open's answer handed them.
    var theme: Theme.Core { Theme.Core(constants) }
}
