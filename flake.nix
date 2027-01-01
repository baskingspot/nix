{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    let
      inherit (flake-parts.lib) importApply;
      # Not named `base`: the `with config.devShells` below would not see through it.
      baseModule = importApply ./modules/base.nix { inherit (inputs) treefmt-nix; };
      zig = version: importApply ./modules/zig.nix { inherit version; };
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      # base.nix sets the same three with mkDefault. Stated here as well so this
      # flake's own outputs do not quietly widen if it stops importing base.
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      flake = {
        templates.zig-library = {
          path = ./templates/zig-library;
          description = "A Zig library with the baskingspot devshell";
        };

        # The one thing here that is not a module: the Zig toolchain set, as an
        # overlay. It reads its own data and needs nothing from a consumer but a
        # nixpkgs.
        overlays.default = final: _: {
          zig-bin = final.callPackage ./pkgs/zig-toolchain { };
          # The fixed-output derivation that turns a package's build.zig and
          # build.zig.zon into the directory `zig build --system` reads.
          zigPackages = final.callPackage ./pkgs/zig-packages { };
          # The derivation built from a manifest and a package set.
          zigPackage = final.callPackage ./pkgs/zig-package { };
        };

        flakeModules = {
          base = baseModule;
          docker = ./modules/docker.nix;
          docs = ./modules/docs.nix;
          shell = ./modules/shell.nix;
          shed = ./modules/shed.nix;
          terraform = ./modules/terraform.nix;
          # A version namespace: import every version the repo supports. Each
          # one adds devShells."zig-0-16", so the names do not collide.
          # `fromBuildZon` instead lets the project's build.zig.zon pick:
          # minimum_zig_version names the release line, and the newest patch in
          # it is the toolchain.
          zig = {
            "0.16" = zig "0.16";
            "0.17" = zig "0.17";
            # A path, or `{ file = ...; fallback = "0.17"; }`. The fallback is
            # for a template, which is copied before `zig init` writes the file.
            fromBuildZon =
              args:
              if builtins.isAttrs args then
                importApply ./modules/zig.nix {
                  zon = args.file or null;
                  fallback = args.fallback or null;
                }
              else
                importApply ./modules/zig.nix { zon = args; };
          };
        };
      };

      imports = [
        baseModule
        ./modules/docker.nix
        ./modules/docs.nix
        ./modules/shed.nix
        ./modules/shell.nix
        ./modules/terraform.nix
      ];

      perSystem =
        { pkgs, config, ... }:
        let
          zigBin = pkgs.callPackage ./pkgs/zig-toolchain { };
        in
        {
          devShells.default = pkgs.mkShell {
            inputsFrom = with config.devShells; [
              base
              docs
              shell
            ];
            # The docs theme ships one script. Consumers serve it as a static
            # file; only this repo lints it.
            packages = [ pkgs.oxlint ];
          };

          # The toolchain is the org's Zig, so this repo is its first user:
          # `nix build .#zig` gets the newest release without a nixpkgs bump.
          packages.zig = zigBin.latest.zig;

          checks = {
            # A toolchain is only worth having if every part of it runs, and if
            # the floor rule resolves the way it is written.
            zig-toolchain =
              pkgs.runCommand "check-zig-toolchain"
                {
                  nativeBuildInputs = [ zigBin.latest.complete ];
                }
                ''
                  test "$(zig version)" = "${zigBin.latest.version}"
                  test "$(zls --version)" = "${zigBin.latest.zls.version}"
                  test "$(ziglint --version 2>&1)" = "ziglint ${zigBin.latest.ziglint.version}"
                  touch $out
                '';

            zig-toolchain-floor =
              let
                fromZon = zigBin.fromBuildZon ./pkgs/zig-toolchain/fixture/build.zig.zon;
              in
              pkgs.runCommand "check-zig-toolchain-floor" { } ''
                # The fixture declares 0.17.0 behind a commented-out 0.16.0. The
                # floor picks the series; the newest patch in it is the answer.
                test "${fromZon.floor}" = "0.17.0"
                test "${fromZon.version}" = "${zigBin."0.17".version}"
                test "${zigBin."0.17".version}" = "${zigBin.latest.version}"
                touch $out
              '';

            # Every shared rule carries valid and invalid cases. The check runs
            # them from a writable copy, because ast-grep test wants a checkout.
            ast-grep-rules =
              pkgs.runCommand "check-ast-grep-rules"
                {
                  nativeBuildInputs = [ pkgs.ast-grep ];
                }
                ''
                  cp -r ${./pkgs/ast-grep-rules} src
                  cd src
                  ast-grep test --skip-snapshot-tests
                  touch $out
                '';

            # The changelog rules ride in baskingspot-lint, so every repo runs
            # them. The fixtures name the exact count per case; a rule that stops
            # firing or starts firing twice fails here. The same script runs from
            # the checkout with `just test-lint`.
            baskingspot-lint =
              pkgs.runCommand "check-baskingspot-lint"
                {
                  nativeBuildInputs = [ config.packages.baskingspot-lint ];
                }
                ''
                  cp -r ${./pkgs/baskingspot-lint/tests} tests
                  bash tests/run.sh baskingspot-lint
                  touch $out
                '';
          };
        };
    };
}
