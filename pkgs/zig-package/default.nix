# A Zig program as a derivation, from its build.zig.zon and a package set.
#
# This is the convenience above `zigPackages`. The package set is still the
# caller's fixed-output derivation, so a dependency bump regenerates one hash,
# and the manifest is the source of the version. A build.zig that declares the
# `-Dversion` option sets `passVersion`, and the manifest version is what the
# binary reports.
{
  lib,
  stdenv,
}:
{
  pname,
  src,
  # The compiler. A toolchain set's `.zig` and a nixpkgs zig both work; the
  # setup hook comes from `.hook` when the package carries one.
  zig,
  # The `zigPackages { ... }` result for this package's dependencies.
  packageSet,
  # Overrides the `.version` field in `${src}/build.zig.zon`.
  version ? null,
  # True when build.zig declares `-Dversion` and should receive the version.
  passVersion ? false,
  zigBuildFlags ? [ ],
  nativeBuildInputs ? [ ],
  postInstall ? "",
  meta ? { },
}:
let
  manifestVersion = (import ../zig-toolchain/zon.nix { inherit lib; }).readField "version" (
    src + "/build.zig.zon"
  );
  finalVersion = if version != null then version else manifestVersion;
in
stdenv.mkDerivation (
  {
    inherit pname src;
    version = finalVersion;
    nativeBuildInputs = [ (zig.hook or zig) ] ++ nativeBuildInputs;
    zigBuildFlags =
      zigBuildFlags
      ++ lib.optionals passVersion [ "-Dversion=${finalVersion}" ]
      ++ [
        "--system"
        "${packageSet}"
      ];
    meta = {
      platforms = lib.platforms.unix;
    }
    // meta;
  }
  // lib.optionalAttrs (postInstall != "") { inherit postInstall; }
)
