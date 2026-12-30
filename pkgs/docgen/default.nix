{
  lib,
  fetchFromGitHub,
  zig_0_17,
  zigPackages,
  zigPackage,
}:
let
  src = fetchFromGitHub {
    owner = "baskingspot";
    repo = "docgen";
    rev = "d9aeebbe97354870555ac491556508ff9a143823";
    hash = "sha256-T3/QbdGT/nIws9ojNAWEHCdqWVcDoZr2KkENKODMu8E=";
  };
in
zigPackage {
  pname = "docgen";
  # The package version tracks the pinned revision; build.zig.zon says 0.0.0.
  version = "0.0.0-unstable-2026-12-29";
  inherit src;
  zig = zig_0_17;
  packageSet = zigPackages {
    zig = zig_0_17;
    inherit src;
    hash = "sha256-Q27nKdzt7wVickeLmJPOFRUf2CQpSQIuZIyAgO9faU0=";
  };
  meta = {
    description = "Static API reference generator for Zig packages";
    homepage = "https://github.com/baskingspot/docgen";
    license = lib.licenses.mit;
    mainProgram = "docgen";
    inherit (zig_0_17.meta) platforms;
  };
}
