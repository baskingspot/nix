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
    rev = "fc85ed4855dda5023eff1cf95b188bb9d90543fd";
    hash = "sha256-7eCL8YCjqj8xU1BPJ1KBC7eSCykjAk3ozFR0vR2aZGc=";
  };
in
zigPackage {
  pname = "docgen";
  # The package version tracks the pinned revision; build.zig.zon says 0.0.0.
  version = "0.0.0-unstable-2026-12-21";
  inherit src;
  zig = zig_0_17;
  packageSet = zigPackages {
    zig = zig_0_17;
    inherit src;
    hash = "sha256-inhkXUu/YiyFIfEGDj28PBk3+dXSslJztDS/U37DlwY=";
  };
  meta = {
    description = "Static API reference generator for Zig packages";
    homepage = "https://github.com/baskingspot/docgen";
    license = lib.licenses.mit;
    mainProgram = "docgen";
    inherit (zig_0_17.meta) platforms;
  };
}
