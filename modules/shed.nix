_: {
  perSystem =
    { pkgs, ... }:
    let
      zigPackages = pkgs.callPackage ../pkgs/zig-packages { };
      zigPackage = pkgs.callPackage ../pkgs/zig-package { };
      shed = pkgs.callPackage ../pkgs/shed { inherit zigPackages zigPackage; };

      # A `zig` name that runs shed. Shed finds the selected compiler by
      # scanning PATH past its own executable, so the Zig devshell's toolchain
      # stays the real compiler behind the shim.
      shim = pkgs.runCommand "shed-zig-shim" { } ''
        mkdir -p $out/bin
        ln -s ${shed}/bin/shed $out/bin/zig
      '';
    in
    {
      packages.shed = shed;

      # Opt-in Zig devshell layer: add this module and include
      # `config.devShells.shed` in the consumer shell's inputsFrom.
      devShells.shed = pkgs.mkShell {
        packages = [ shed ];
        shellHook = ''
          if [ "''${SHED_DISABLE:-}" != "1" ] && [ "''${SHED_DISABLE:-}" != "true" ]; then
            case "$PATH" in
              "${shim}/bin"|"${shim}/bin:"*) ;;
              *) export PATH="${shim}/bin:$PATH" ;;
            esac
          fi
          case "''${ZIG_LOCAL_CACHE_DIR:-}" in
            "$HOME/.cache/zig"|"''${XDG_CACHE_HOME:-$HOME/.cache}/zig") unset ZIG_LOCAL_CACHE_DIR ;;
          esac
        '';
        meta.description = "The Nix-built shed CLI and opt-in Zig shim";
      };
    };
}
