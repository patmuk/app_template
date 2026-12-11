//! The app's constants: what every shell takes from the core before it
//! shows anything – the app's name, its colours, the screen's spacing –,
//! the value of the function marked `#[amboss::shell_start]`. The open's
//! answer carries it, a failed open's too, so a shell shows even its
//! failure in the app's look. No shell keeps a copy of a constant.

/// An opaque colour, a byte per channel (sRGB). Fixed-size fields only:
/// it crosses inline, as a FlatBuffers struct.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Swatch {
    pub red: u8,
    pub green: u8,
    pub blue: u8,
}

/// The colours every shell's theme takes from the core, each by its use –
/// a field per colour, so none can be missing. Inline, as its swatches.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Palette {
    /// A refusal the user can answer.
    pub refusal: Swatch,
    /// What a shell's Material colour scheme is made from (Material 3's
    /// baseline: Compose's default schemes are made from it too).
    pub seed: Swatch,
}

/// What every shell takes from the core before it shows anything.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AppConstants {
    /// The app's name, as a shell names the app where no phrase of the
    /// catalog does (a CLI's banner).
    pub app_name: String,
    pub palette: Palette,
    /// The screen's padding and the space between unrelated lines, in the
    /// platform's density-independent unit (points, dp, logical pixels).
    pub screen_spacing: u16,
}

/// The app's constants, handed with every open's answer.
#[amboss::shell_start]
pub fn constants() -> AppConstants {
    AppConstants {
        app_name: "MyApp".to_string(),
        palette: Palette {
            refusal: Swatch {
                red: 0xB3,
                green: 0x26,
                blue: 0x1E,
            },
            seed: Swatch {
                red: 0x67,
                green: 0x50,
                blue: 0xA4,
            },
        },
        screen_spacing: 16,
    }
}
