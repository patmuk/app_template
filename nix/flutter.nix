# The Flutter toolchain: the Flutter SDK (pinned); flatc, which writes the
# Dart readers of the app's schema, is the base dev shell's (flake.nix), the
# Swift shell takes it too. Needed by the Flutter shell. Building for iOS and
# Android takes nix/apple.nix and nix/android.nix beside it.
#
# Returns what flake.nix merges into the dev shell: `packages`, `env`,
# `shellHook`.
{
  pkgs,
  # Where the SDK is unpacked: writable, outside the tree. The nix store is
  # read-only, and Flutter writes into its own folder (the engine's
  # artifacts, `flutter precache`). Inside the tree it would be copied into
  # the store with the flake.
  toolchainPath,
}:
let
  # A new version: its zip from https://docs.flutter.dev/release/archive
  # (macOS, arm64), `hash = ""`, run `nix develop`, paste the hash nix
  # reports.
  flutterVersion = "3.47.2";
  flutterZip = pkgs.fetchurl {
    url = "https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_arm64_${flutterVersion}-stable.zip";
    hash = "sha256-9Fb9ZzMFPZMBgooucC1svshykjEmgJqoxI6wppbWzAE=";
  };
  # Each version in a folder of its own: switching back and forth unpacks
  # nothing twice, and no version overwrites another.
  flutterPath = "${toolchainPath}/flutter-${flutterVersion}";
  unpackFlutter = pkgs.writeShellApplication {
    name = "unpack_flutter";
    runtimeInputs = [ pkgs.unzip ];
    text = ''
      flutter="${flutterPath}/flutter/bin/flutter"
      if [ -x "$flutter" ] && [ -d "${flutterPath}/flutter/.git" ]; then
        exit 0
      fi
      echo "Flutter ${flutterVersion} -> unpacking into ${flutterPath} (once)"
      rm -rf "${flutterPath}"
      mkdir -p "${flutterPath}"
      unzip -q "${flutterZip}" -d "${flutterPath}"
    '';
  };

in
{
  packages = [ ];
  env = { };
  shellHook = ''
    ${unpackFlutter}/bin/unpack_flutter
    export PATH="${flutterPath}/flutter/bin:$PATH"
  '';
}
