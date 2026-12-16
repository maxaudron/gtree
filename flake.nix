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

          # Common arguments can be set here to avoid repeating them later
          # Note: changes here will rebuild all dependency crates
          commonArgs = {
            src = craneLib.cleanCargoSource ./.;
            strictDeps = true;

            nativeBuildInputs = with pkgs; [
              pkg-config
            ];

            buildInputs = with pkgs; [
              libgit2
              openssl
              aws-lc
              file
            ];
          };

          cargoArtifacts = craneLib.buildDepsOnly commonArgs;

          fileSetForCrate = lib.fileset.toSource {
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

          gtree = craneLib.buildPackage (
            commonArgs
            // {
              inherit cargoArtifacts;
              src = fileSetForCrate;

              nativeBuildInputs =
                with pkgs;
                [
                  pkg-config

                  installShellFiles
                  asciidoctor
                  jq
                ]
                ++ lib.optional pkgs.stdenv.hostPlatform.isLinux [
                  pkgs.autoPatchelfHook
                ];

              postInstall = ''
                asciidoctor -b manpage -a docdate="$(date --iso)" $src/docs/cli.adoc -o $out/share/man/man1/gtree.1
                asciidoctor -b manpage -a docdate="$(date --iso)" $src/docs/config.adoc -o $out/share/man/man5/gtree.5

                export outDir=$(jq -r 'select(.reason == "build-script-executed" and (.package_id | contains("gtree"))) | .out_dir' "$cargoBuildLog" | head -n1)

                installShellCompletion --cmd gtree \
                  --bash $outDir/gtree.bash \
                  --zsh $outDir/_gtree \
                  --fish $outDir/gtree.fish
              '';
            }
          );
        in
        {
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
