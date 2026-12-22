{
  lib,
  stdenv,
  callPackage,
  fetchFromGitHub,
  zig_0_17,
}:

let
  zig = zig_0_17;
in
stdenv.mkDerivation (finalAttrs: {
  pname = "docgen";
  version = "0.0.0-unstable-2026-12-21";

  src = fetchFromGitHub {
    owner = "baskingspot";
    repo = "docgen";
    rev = "fc85ed4855dda5023eff1cf95b188bb9d90543fd";
    hash = "sha256-7eCL8YCjqj8xU1BPJ1KBC7eSCykjAk3ozFR0vR2aZGc=";
  };

  deps = callPackage ./build.zig.zon.nix { };

  nativeBuildInputs = [ zig ];

  # The zon2nix linkFarm is a real directory of Zig packages, not symlinks.
  # Zig can resolve the dependency hashes from it without network access.
  zigBuildFlags = [
    "--system"
    "${finalAttrs.deps}"
  ];

  strictDeps = true;

  __structuredAttrs = true;

  meta = {
    description = "Static API reference generator for Zig packages";
    homepage = "https://github.com/baskingspot/docgen";
    license = lib.licenses.mit;
    mainProgram = "docgen";
    inherit (zig.meta) platforms;
  };
})
