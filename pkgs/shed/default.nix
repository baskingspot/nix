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
    rev = "d751c243be9e3e98fc572e89de25dca266d77a39";
    hash = "sha256-Fvn0k1ap6mIjlNVSMJKHrWMDUXoIcr2rNDLPgrnnTLQ=";
  };
in
zigPackage {
  pname = "shed";
  # The package version tracks the pinned revision; build.zig.zon says 0.0.0.
  version = "0.0.0-unstable-2026-12-29";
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
