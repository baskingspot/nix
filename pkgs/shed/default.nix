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
    repo = "shed";
    rev = "20f9b14ea89d3ff1f7fd9ac32bafc72fe642550f";
    hash = "sha256-cwv+y49lsm3ngaQhah87bwreiU5HrzIyXhDnkEAuo80=";
  };
in
zigPackage {
  pname = "shed";
  # The package version tracks the pinned revision; build.zig.zon says 0.0.0.
  version = "0.0.0-unstable-2026-12-28";
  inherit src;
  zig = zig_0_17;
  packageSet = zigPackages {
    zig = zig_0_17;
    inherit src;
    hash = "sha256-Q27nKdzt7wVickeLmJPOFRUf2CQpSQIuZIyAgO9faU0=";
  };
  passVersion = true;
  meta = {
    description = "Keep Zig's local build caches per checkout, deduplicated, and collected";
    homepage = "https://github.com/baskingspot/shed";
    license = lib.licenses.mit;
    mainProgram = "shed";
    inherit (zig_0_17.meta) platforms;
  };
}
