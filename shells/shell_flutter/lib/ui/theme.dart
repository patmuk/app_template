import 'package:flutter/material.dart';

import '../core/core_client.dart';
import '../schema/app.dart';

// Every design value the screens use, from the scales of
// UI_DESIGN_PRINCIPLES.md, named as in the Compose shell's Theme.kt and the
// Swift shell's Theme.swift. A screen reads a token by name; a new one snaps
// to those scales, and an existing one is reused first. A token only this
// platform needs says so. The tokens every shell shares come from the core
// (CoreTheme).

abstract final class Spacing {
  /// Icon and label, title and subtitle.
  static const double detail = 4;

  /// Related items glued together.
  static const double related = 8;
}

abstract final class Sizes {
  /// The smallest a tap target is (Material's).
  static const double touch = 48;

  /// An icon beside a line of text.
  static const double icon = 24;
}

abstract final class Texts {
  /// The top bar's title.
  static const TextStyle title = TextStyle(fontSize: 24);

  /// The lines of a list, a field's text, a message.
  static const TextStyle body = TextStyle(fontSize: 17);

  /// What a line says about itself: when, how many.
  static const TextStyle caption = TextStyle(fontSize: 13);
}

/// `Colors` in the other shells; Flutter's material library has a class of
/// that name.
abstract final class AppColors {
  /// What stands forward: an open item.
  static Color primary(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface;

  /// What stands back: a caption, a finished item.
  static Color secondary(BuildContext context) =>
      Theme.of(context).colorScheme.onSurfaceVariant;

  /// Behind a bar at the screen's edge.
  static Color bar(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainer;
}

/// The tokens the core hands every shell with the open's answer – the app's
/// constants (`AppConstants`, `app_core/presentation`), a failed open's too
/// –, the same in every shell and kept by none: a screen reads them from
/// its client (`client.theme`), the start-failed screen from the failed
/// open's answer.
final class CoreTheme {
  CoreTheme(AppConstants constants)
    // The spacing is whole logical pixels; Flutter's insets take a double.
    : screen = 1.0 * constants.screenSpacing,
      refusal = _color(constants.palette.refusal),
      seed = _color(constants.palette.seed);

  /// The screen's padding, unrelated lines.
  final double screen;

  /// A refusal the user can answer.
  final Color refusal;

  /// The colour Material's scheme is made from. Flutter only: the other
  /// shells keep their platform's scheme.
  final Color seed;
}

/// The core's tokens, as the open's answer handed them.
extension CoreClientTheme on CoreClient {
  CoreTheme get theme => CoreTheme(constants);
}

/// The core's colour (a byte per sRGB channel), opaque.
Color _color(Swatch swatch) =>
    Color.fromARGB(0xFF, swatch.red, swatch.green, swatch.blue);

/// The app's Material theme for the system's light or dark mode: the scheme
/// made from the core's seed colour; without the app's constants (an open
/// not made), Material 3's baseline.
ThemeData myAppTheme(Brightness brightness, AppConstants? constants) =>
    ThemeData(
      brightness: brightness,
      colorScheme: constants == null
          ? null
          : ColorScheme.fromSeed(
              seedColor: CoreTheme(constants).seed,
              brightness: brightness,
            ),
    );
