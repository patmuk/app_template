{
  description = "MyApp toolchain: Rust (fenix), and per shell its own in nix/. Tested on Apple Silicon.";
  inputs = {
    # Pinned (branch nixos-25.11); the other inputs follow it. Apps made from
    # this template that keep the same revision share what it builds in the
    # nix store (the SDKs and their images).
    nixpkgs.url = "github:NixOS/nixpkgs/b6018f87da91d19d0ab4cf979885689b469cdd41";
    # >>> shell:swift_ui,flutter
    # Only used for libimobiledevice. nixos-25.11 has no aarch64-darwin
    # binary of its libplist 2.7.0 dependency, and building it locally fails:
    # 8 of its 41 tests segfault (exit 139). Unstable ships the same version
    # prebuilt with a green test suite. Drop this input once 25.11 (or its
    # successor) has a cached libplist for aarch64-darwin.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs?ref=nixpkgs-unstable";
    # <<< shell:swift_ui,flutter
    flake-utils.url = "github:numtide/flake-utils";
    fenix = {
      url = "github:nix-community/fenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # >>> shell:kotlin,flutter
    android-nixpkgs = {
      # Pinned: the 2026-09 revs ship a cmdline-tools whose sdkmanager shim
      # fails to build android-sdk-env in the read-only nix store. This rev
      # is the newest checked one that packages platform 37 and still builds.
      url = "github:tadfisher/android-nixpkgs/9d0b5742899b991550d5e2d177a7d8a6b732363d";
      inputs = {
        flake-utils.follows = "flake-utils";
        nixpkgs.follows = "nixpkgs";
      };
    };
    # <<< shell:kotlin,flutter
  };
  outputs =
    inputs@{
      self,
      nixpkgs,
      nixpkgs-unstable, # shell:swift_ui,flutter
      flake-utils,
      fenix,
      ...
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config = {
            allowUnfree = true;
            android_sdk.accept_license = true; # shell:kotlin,flutter
          };
          overlays = [ ];
        };
        # >>> shell:swift_ui,flutter
        pkgsUnstable = import nixpkgs-unstable {
          inherit system;
          config.allowUnfree = true;
        };
        # <<< shell:swift_ui,flutter
        rustToolchainFenix = fenix.packages.${system}.fromToolchainFile {
          file = ./rust-toolchain.toml;
          # The hash of the channel manifest (channel-rust-<version>.toml)
          # fenix downloads: it changes with `channel` in rust-toolchain.toml,
          # not with its components or targets. A new channel: set
          # `pkgs.lib.fakeSha256`, run `nix develop`, paste the hash nix
          # reports ("hash mismatch … got: sha256-…").
          sha256 = "sha256-P30Tm3O7vQAE725YtDCDHGjNrSsfZO4us11UwJGZSJo=";
        };
        rustHostTarget = pkgs.stdenv.hostPlatform.rust.rustcTarget;
        # llvm-tools puts libLLVM.dylib into lib/rustlib/<host>/lib, where
        # rust-objcopy looks for it (see rust-toolchain.toml), but fenix
        # keeps rust-objcopy itself a symlink into the rustc component's own
        # store path — and dyld resolves that symlink before expanding
        # @loader_path, landing back in the component that has no such
        # directory. Three files therefore have to be real copies here, since
        # rustc's sysroot detection resolves symlinks too: rustc (dyld loads
        # its librustc_driver relative to the resolved binary), that driver
        # (rustc takes the sysroot from the dylib's own resolved path) and
        # rust-objcopy. lndir provides the rest of the tree as symlinks.
        rustToolchain =
          pkgs.runCommand "rust-toolchain-myapp"
            {
              nativeBuildInputs = [ pkgs.xorg.lndir ];
            }
            ''
              mkdir -p $out
              lndir -silent ${rustToolchainFenix} $out
              driver=$(basename ${rustToolchainFenix}/lib/librustc_driver-*.dylib)
              for real in bin/rustc lib/$driver \
                lib/rustlib/${rustHostTarget}/bin/rust-objcopy; do
                rm $out/$real
                cp ${rustToolchainFenix}/$real $out/$real
              done
            '';
        # The toolchains of the shells, one file each in nix/: what a shell
        # needs beyond Rust and just.
        # >>> remove-shell
        # `xtask/remove_shell.sh` removes a file no remaining shell needs,
        # with its lines here: the `shell:` marks name the shells that need
        # them.
        # <<< remove-shell
        toolchains = [
          # >>> shell:swift_ui,flutter
          (import ./nix/apple.nix {
            inherit pkgs pkgsUnstable nixpkgs;
            minimumOsFile = ./shells/MinimumOS.xcconfig;
          })
          # <<< shell:swift_ui,flutter
          # >>> shell:kotlin,flutter
          (import ./nix/android.nix {
            inherit pkgs system;
            inherit (inputs) android-nixpkgs;
          })
          # <<< shell:kotlin,flutter
          # >>> shell:flutter
          (import ./nix/flutter.nix {
            inherit pkgs;
            toolchainPath = "$HOME/.cache/myapp/toolchain";
          })
          # <<< shell:flutter
        ];
      in
      {
        devShells.default = pkgs.mkShellNoCC (
          {
            strictDeps = true;
            packages = [
              rustToolchain
              pkgs.just
              # >>> shell:swift_ui,flutter
              # flatc 25.9.23 (nixpkgs' at the pinned revision): it writes the
              # readers of the app's schema under the Swift and the Dart typed
              # layers – the version Amboss's writers and readers and those
              # shells' FlatBuffers runtimes are of.
              pkgs.flatbuffers
              # <<< shell:swift_ui,flutter
            ]
            ++ pkgs.lib.concatMap (toolchain: toolchain.packages) toolchains;
            shellHook = ''
              unset SDKROOT
            ''
            + pkgs.lib.concatMapStrings (toolchain: toolchain.shellHook) toolchains;
          }
          // pkgs.lib.foldl' (env: toolchain: env // toolchain.env) { } toolchains
        );
      }
    );
}
