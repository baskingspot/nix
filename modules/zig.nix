{ version }:
_: {
  perSystem =
    { pkgs, ... }:
    let
      # A dot in a devShell name breaks `nix develop .#name`: the attrpath
      # parser reads it as a separator, so `0.17` becomes `0-17`.
      dashed = builtins.replaceStrings [ "." ] [ "-" ] version;
      name = "zig-${dashed}";

      # The namespace names a release line: "0.17" is the newest 0.17.x in the
      # toolchain data. The compiler, its signature, and the language server
      # that pairs with it all come from pkgs/zig-toolchain, so a consumer's
      # nixpkgs never decides which Zig it gets.
      toolchain = (pkgs.callPackage ../pkgs/zig-toolchain { }).${version};
    in
    {
      # Ziglint reads the target std's doc comments for its deprecation rule.
      # Point it at this version's std so a dual-version repo can lint against
      # the oldest supported API surface from any shell.
      packages."ziglint-${dashed}" = pkgs.writeShellScriptBin "ziglint-${dashed}" ''
        exec ${toolchain.ziglint}/bin/ziglint --zig-lib-path ${toolchain.zig}/lib "$@"
      '';

      # Every supported version is its own shell, so a tree can import more
      # than one and pick the toolchain per command.
      devShells.${name} = pkgs.mkShell {
        packages = [ toolchain.complete ];
      };
    };
}
