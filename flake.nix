{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    parts.url = "github:hercules-ci/flake-parts";
    parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    crane.url = "github:ipetkov/crane";

    fenix = {
      url = "github:nix-community/fenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      parts,
      crane,
      fenix,
      ...
    }:
    parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      perSystem =
        {
          self',
          pkgs,
          config,
          lib,
          system,
          ...
        }:
        let
          toolchain = fenix.packages.${system}.stable;
          craneLib = (crane.mkLib pkgs).overrideToolchain toolchain.toolchain;

          src = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./Cargo.toml
              ./Cargo.lock
              ./build.rs
              (craneLib.fileset.commonCargoSources ./src)
              ./graphql
              ./docs
            ];
          };

          commonArgs = rec {
            inherit src;

            env = {
              # ensure we use system libgit2 instead of the vendored one
              LIBGIT2_NO_VENDOR = "1";

              # fixes the test env not having dependencies
              LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath buildInputs;
            };

            nativeBuildInputs = [
              pkgs.pkg-config
            ]
            ++ (lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.autoPatchelfHook);

            buildInputs = [
              pkgs.libgit2
              pkgs.openssl
              pkgs.aws-lc
              pkgs.file
            ];
          };

          cargoArtifacts = craneLib.buildDepsOnly commonArgs;

          gtree = craneLib.buildPackage (
            commonArgs
            // {
              inherit cargoArtifacts;

              nativeBuildInputs = commonArgs.nativeBuildInputs ++ [
                pkgs.installShellFiles
                pkgs.asciidoctor
                pkgs.jq
              ];

              postInstall = ''
                asciidoctor -b manpage -a docdate="$(date --iso)" $src/docs/cli.adoc -o $out/share/man/man1/gtree.1
                asciidoctor -b manpage -a docdate="$(date --iso)" $src/docs/config.adoc -o $out/share/man/man5/gtree.5

                # export outDir=$(jq -r 'select(.reason == "build-script-executed" and (.package_id | contains("gtree"))) | .out_dir' "$cargoBuildLog" | head -n1)
                export outDir="$sourceRoot/target/release/build/gtree-*/out"

                installShellCompletion --cmd gtree \
                  --bash $outDir/gtree.bash \
                  --zsh $outDir/_gtree \
                  --fish $outDir/gtree.fish
              '';
            }
          );
        in
        {
          checks = {
            inherit gtree;
            gtree-clippy = craneLib.cargoClippy (
              commonArgs
              // {
                inherit cargoArtifacts;
                cargoClippyExtraArgs = "--all-targets -- --deny warnings";
              }
            );

            gtree-doc = craneLib.cargoDoc (
              commonArgs
              // {
                inherit cargoArtifacts;
                env.RUSTDOCFLAGS = "--deny warnings";
              }
            );

            # Check formatting
            gtree-fmt = craneLib.cargoFmt {
              inherit src;
            };

            gtree-toml-fmt = craneLib.taploFmt {
              src = pkgs.lib.sources.sourceFilesBySuffices src [ ".toml" ];
            };
          };

          devShells.default = craneLib.devShell {
            checks = self.checks;

            inputsFrom = [ gtree ];
            packages = [
              toolchain.rust-analyzer
              pkgs.graphql-client
            ];
          };

          packages = {
            default = gtree;
          };
        };
    };
}
