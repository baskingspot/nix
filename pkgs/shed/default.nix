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
    rev = "5ec762893521e8aaef6c21945b781c66faa8f5b4";
    hash = "sha256-q/foGuObgpLzSw/IynJV2/3Z1lrocl8TLN8kv1JKsAE=";
  };
in
zigPackage {
  pname = "shed";
  # The package version tracks the pinned revision; build.zig.zon says 0.0.0.
  version = "0.0.0-unstable-2026-12-30";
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
