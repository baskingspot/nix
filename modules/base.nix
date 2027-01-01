{ treefmt-nix }:
{ lib, ... }:
{
  imports = [ treefmt-nix.flakeModule ];

  systems = lib.mkDefault [
    "x86_64-linux"
    "aarch64-linux"
    "aarch64-darwin"
  ];

  perSystem =
    { pkgs, config, ... }:
    let
      astGrepRules = pkgs.callPackage ../pkgs/ast-grep-rules { };
      baskingspotLint = pkgs.callPackage ../pkgs/baskingspot-lint {
        rules = astGrepRules;
      };
      nib = pkgs.callPackage ../pkgs/nib { };
      nibPolicy = pkgs.writeText "baskingspot-nib.toml" (builtins.readFile ../pkgs/nib/nib.toml);

      # The shared policy is the user layer for interactive nib and editor use.
      # Project files still override it, so a repo must not carry a .nib.toml.
      nibWithPolicy = pkgs.writeShellApplication {
        name = "nib";
        text = ''
          export NIB_USER_CONFIG=${lib.escapeShellArg "${nibPolicy}"}
          exec ${nib}/bin/nib "$@"
        '';
      };

      # CI must not see a caller's NIB_EVAL or NIX_PATH. Force the static
      # builtins and the offline lookup path in treefmt.
      nibTreefmt = pkgs.writeShellApplication {
        name = "nib-treefmt";
        text = ''
          export NIB_USER_CONFIG=${lib.escapeShellArg "${nibPolicy}"}
          export NIB_EVAL=0
          unset NIX_PATH
          exec ${nib}/bin/nib "$@"
        '';
      };
    in
    {
      # `nix fmt` handles Nix files and nothing else. Every other language is
      # formatted and linted by its own toolchain, through the repo's justfile.
      # `nix fmt -- --ci` fails when a Nix file would change, and on an
      # unfixable nib diagnostic; `nix flake check` runs the same check.
      treefmt = {
        projectRootFile = lib.mkDefault "flake.nix";
        programs = {
          nixfmt.enable = true;
        };
        settings.formatter.nib = {
          command = lib.getExe nibTreefmt;
          options = [
            "check"
            "--fix"
          ];
          includes = [ "*.nix" ];
        };
      };

      # Every repo is a GitHub repo, so the workflow tools are here too. The
      # repo's justfile runs actionlint and zizmor, verifies an actions.lock
      # with gh-actions-lock, and pins with pinact.
      # oxfmt formats the Markdown and the workflow YAML in every repo's lint.
      # `baskingspot-lint` carries the shared ast-grep house rules; a repo runs
      # it on its sources and keeps only its own opinions in .ast-grep/rules.
      packages.ast-grep-rules = astGrepRules;
      packages.baskingspot-lint = baskingspotLint;
      devShells.base = pkgs.mkShell {
        packages = with pkgs; [
          actionlint
          ast-grep
          baskingspotLint
          fd
          gh
          gh-actions-lock
          just
          nibWithPolicy
          nixfmt
          oxfmt
          pinact
          ripgrep
          zizmor
          config.treefmt.build.wrapper
        ];
      };
    };
}
