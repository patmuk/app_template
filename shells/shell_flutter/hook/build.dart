// Builds the shells' bridge crate (app_wiring/myapp_shell_bridge) for the
// target Flutter builds for, as the native asset `lib/core/native_shell.dart`
// binds its C functions in: native_toolchain_rust runs rustup's cargo with
// the crate's rust-toolchain.toml (the root's, linked) and hands Flutter the
// shared library to bundle.
import 'dart:io';

import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

/// The app's minimum iOS, read from the xcconfig every Apple shell reads.
String _iosDeploymentTarget(Uri packageRoot) {
  final xcconfig = File.fromUri(packageRoot.resolve('../MinimumOS.xcconfig'))
      .readAsStringSync();
  final match = RegExp(
    r'^IPHONEOS_DEPLOYMENT_TARGET\s*=\s*([0-9.]+)',
    multiLine: true,
  ).firstMatch(xcconfig);
  if (match == null) {
    throw StateError(
      'No IPHONEOS_DEPLOYMENT_TARGET in shells/MinimumOS.xcconfig',
    );
  }
  return match.group(1)!;
}

void main(List<String> args) async {
  await build(args, (input, output) async {
    await RustBuilder(
      cratePath: '../../app_wiring/myapp_shell_bridge',
      // The library whose `@Native` functions resolve in this asset.
      assetName: 'core/native_shell.dart',
      // The hook runs with a sanitized environment: the dev shell's
      // IPHONEOS_DEPLOYMENT_TARGET does not reach cargo, and rustc would
      // link for its own iOS default. Ignored for the non-Apple targets.
      extraCargoEnvironmentVariables: {
        'IPHONEOS_DEPLOYMENT_TARGET': _iosDeploymentTarget(input.packageRoot),
      },
    ).run(input: input, output: output);
  });
}
