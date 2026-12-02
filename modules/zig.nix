{
  version ? null,
  zon ? null,
  fallback ? null,
}:
{ lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      toolchains = pkgs.callPackage ../pkgs/zig-toolchain { };

      # A version names a release line: "0.17" is the newest 0.17.x in the
      # toolchain data. A zon names the floor, and the floor decides the line.
      # A tree without the manifest yet, which is what a template is before
      # `zig init`, falls back to the release line named there.
      hasZon = zon != null && builtins.pathExists zon;

      toolchain =
        if hasZon then
          toolchains.fromBuildZon zon
        else if fallback != null then
          toolchains.${fallback}
        else if zon != null then
          throw "${toString zon} does not exist yet; pass a fallback release line"
        else
          toolchains.${version};

      # A dot in a devShell name breaks `nix develop .#name`: the attrpath
      # parser reads it as a separator, so `0.17` becomes `0-17`.
      dashed = builtins.replaceStrings [ "." ] [ "-" ] version;

      name = if zon != null then "zig" else "zig-${dashed}";
    in
    {
      # Ziglint reads the target std's doc comments for its deprecation rule.
      # A repo that imports several versions points the wrapper at the oldest,
      # so the newer std's deprecations stay quiet without an --ignore.
      packages = lib.optionalAttrs (version != null) {
        "ziglint-${dashed}" = pkgs.writeShellScriptBin "ziglint-${dashed}" ''
          exec ${toolchain.ziglint}/bin/ziglint --zig-lib-path ${toolchain.zig}/lib "$@"
        '';
      };

      # One version is one shell, so a tree can import more than one and pick
      # the toolchain per command.
      devShells.${name} = pkgs.mkShell {
        packages = [ toolchain.complete ];
      };
    };
}
