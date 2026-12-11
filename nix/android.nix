# The Android toolchain: the SDK with its NDK and emulator, the JDK.
# Needed by every shell that runs on Android.
#
# Returns what flake.nix merges into the dev shell: `packages`, `env`,
# `shellHook`.
{
  pkgs,
  system,
  android-nixpkgs,
}:
let
  androidCustomPackage = android-nixpkgs.sdk.${system} (
    # show all potential values with
    # nix flake show github:tadfisher/android-nixpkgs
    sdkPkgs: with sdkPkgs; [
      cmdline-tools-latest
      cmake-3-22-1
      build-tools-33-0-1
      build-tools-34-0-0
      build-tools-35-0-0
      # AGP 9 compiles against build-tools 36; the Nix store is read-only,
      # so it cannot self-install the one it wants.
      build-tools-36-0-0
      ndk-28-2-13676358
      platform-tools
      emulator
      platforms-android-33
      platforms-android-34
      platforms-android-35
      platforms-android-36
      platforms-android-37-0
      # the emulator's image; others per need (each 2–8 GB):
      # nix flake show github:tadfisher/android-nixpkgs
      system-images-android-35-google-apis-playstore-arm64-v8a
    ]
  );
  pinnedJDK = pkgs.jdk17_headless;
in
{
  packages = [
    androidCustomPackage
    pinnedJDK
  ];
  env = {
    ANDROID_SDK_ROOT = "${androidCustomPackage}/share/android-sdk";
    ANDROID_NDK_ROOT = "${androidCustomPackage}/share/android-sdk/ndk/28.2.13676358";
    ANDROID_MIN_SDK = "24";
    # Use this to create an android emulator
    # to enable the hardware keyboard and the android buttons, go to
    # ~/.android/avd/<emu-name>/config.ini
    # and set `hw.keyboard = yes` and `hw.mainKeys = yes`
    # AVD_package = "system-images;android-35;google_apis_playstore;arm64-v8a";
    # avdmanager create avd --name android-34-pixel_8 --package '${AVD_package}' --device "pixel_8"
    JAVA_HOME = pinnedJDK;
  };
  shellHook = "";
}
