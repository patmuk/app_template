# The Apple toolchain: Xcode (pinned, through xcodes), the iOS deployment
# target, the device tools. Needed by every shell that runs
# on iOS.
#
# Returns what flake.nix merges into the dev shell: `packages`, `env`,
# `shellHook`.
{
  pkgs,
  pkgsUnstable,
  nixpkgs,
  # The xcconfig the Apple shells take as their base configuration.
  minimumOsFile,
}:
let
  # nixpkgs (25.11 and unstable) ships xcodes 1.6.2, which can no longer
  # sign in: Apple removed its olympus/v1/app/config endpoint in 2026-09
  # (XcodesOrg/xcodes "Sign-in fails with 404"). 2.1.0 fixes that; its
  # source build currently fails (-march=westmere), so this takes the
  # release's prebuilt universal binary. Drop it once nixpkgs has >= 2.1.0.
  # install xcode with
  # nix shell nixpkgs#aria2   # or old style: nix-shell -p aria2
  # xcodes install 27.1
  # xcodebuild -downloadPlatform iOS # for the latest iOS simulator
  # exit
  xcodesLatest = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "xcodes";
    version = "2.1.0";
    src = pkgs.fetchurl {
      url = "https://github.com/XcodesOrg/xcodes/releases/download/${version}/xcodes-${version}.macos.arm64.bottle.tar.gz";
      hash = "sha256-rCVMwfyhZ0MwJwnT2XQZtDRoGTBhPBa5dI1q92h/JDA=";
    };
    sourceRoot = ".";
    # Stripping would invalidate the binary's code signature.
    dontFixup = true;
    installPhase = ''
      install -Dm755 xcodes/${version}/bin/xcodes $out/bin/xcodes
    '';
  };
  xcodeenv = import (nixpkgs + "/pkgs/development/mobile/xcodeenv") { inherit (pkgs) callPackage; };
  # Full semver, as used by `xcodes install` and in the installed app name.
  xcode_version = "27.1.0";
  # `xcodes` installs the app with the full semver in the name, e.g. Xcode-16.2.0.app.
  xcode_app = "/Applications/Xcode-${xcode_version}.app";
  # `xcodebuild -version` reports the marketing version (e.g. 16.2) -> allowed by the wrapper.
  xcode_marketing_version = pkgs.lib.versions.majorMinor xcode_version;
  # The app's minimum iOS, taken from the xcconfig Xcode itself reads
  # (the projects' base configuration), so the Swift objects (Amboss's
  # Swift builds), the Rust bridge (rustc, `just xcframework`) and the
  # Xcode projects cannot drift. No fallback: without the file the
  # shell does not evaluate (a default once built the Rust side for
  # 27.1 under an app for 26.0).
  ios_deployment_target =
    let
      xcconfig = builtins.readFile minimumOsFile;
      matched = builtins.match "(.|\n)*IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+)(.|\n)*" xcconfig;
    in
    builtins.elemAt matched 1;
in
{
  packages = [
    (xcodeenv.composeXcodeWrapper {
      versions = [ xcode_marketing_version ];
      xcodeBaseDir = xcode_app;
    })
    xcodesLatest # installs versioned Xcode app, e.g. `xcodes install ${xcode_version}`
    pkgsUnstable.libimobiledevice # idevicesyslog / idevice_id for device test rounds (the general rules, LLM_GENERAL/LLM_USER_TESTING.md)
    # `swift format` (the justfile's `lint`, LLM_WAYS_OF_WORKING.md §4)
    # is the subcommand Xcode 27's Swift toolchain ships; nixpkgs'
    # standalone `swift-format` would pull a from-source Swift build
    # on darwin. Uncomment if a toolchain-independent one is wanted:
    # pkgs.swift-format
  ];
  env = { };
  shellHook = ''
    # Host Xcode setup, pinned to xcode_version (see nix/apple.nix).
    # Multiple Xcode-*.app may coexist and other projects pin other ones:
    # this shell picks its Xcode through DEVELOPER_DIR (xcodebuild, xcrun
    # and swift honour it) and leaves the system-wide xcode-select
    # alone – switching that would flip the Xcode of every other project too.
    # Auto-install ONLY when no Xcode exists at all; otherwise warn (no duplicate download).
    if [ ! -d "${xcode_app}" ] && [ -z "$(find /Applications -maxdepth 1 -name 'Xcode-*.app' 2>/dev/null)" ]; then
      echo "No Xcode installed -> installing ${xcode_version} via xcodes (may prompt for Apple ID + sudo)"
      xcodes install ${xcode_version}
    fi

    if [ -d "${xcode_app}" ]; then
      # Target present -> make it this shell's Xcode and finish first launch
      # (sudo, only when needed; sudo drops DEVELOPER_DIR, so it runs the
      # pinned Xcode's own xcodebuild).
      export DEVELOPER_DIR="${xcode_app}/Contents/Developer"
      if ! /usr/bin/xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
        echo "Xcode -> running first launch (needs sudo)"
        sudo "${xcode_app}/Contents/Developer/usr/bin/xcodebuild" -runFirstLaunch
      fi

      # setup iOS paths (needs DEVELOPER_DIR above)
      export IOS_DEVICE_SDKROOT="$(xcrun --sdk iphoneos --show-sdk-path)"
      export IOS_SIMULATOR_SDKROOT="$(xcrun --sdk iphonesimulator --show-sdk-path)"
      # The one deployment-target variable, and not ours to rename:
      # rustc, cc and Xcode all read this exact name, for every iOS
      # target, device, simulator and Catalyst alike.
      # Amboss's Swift builds (amboss_ffi_apple_build) read it too, so
      # swiftc compiles the Swift modules for the same minimum the
      # Rust bridge is linked for. Overridable for a one-off build;
      # shells/MinimumOS.xcconfig is the default.
      export IPHONEOS_DEPLOYMENT_TARGET="''${IPHONEOS_DEPLOYMENT_TARGET:-${ios_deployment_target}}"
    else
      # Other Xcode version(s) present but not the pinned one. Don't install a duplicate.
      echo "######################################################################"
      echo "# Xcode ${xcode_version} not found at ${xcode_app}"
      echo "# Installed instead:"
      find /Applications -maxdepth 1 -name 'Xcode-*.app' 2>/dev/null | while read -r a; do echo "#     $a"; done
      echo "# Pick one:"
      echo "#   - set xcode_version in nix/apple.nix to an installed version, or"
      echo "#   - add the pinned version (coexists):  xcodes install ${xcode_version}"
      echo "# iOS/macOS build env NOT configured until resolved."
      echo "######################################################################"
    fi
  '';
}
