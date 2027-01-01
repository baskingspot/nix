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
    rev = "5346b02b41dbac187c4b84e44c6f719fe489e39f"; # v0.1.1
    hash = "sha256-/E2tmt8NrPaGMTjd2cjOcmpNmJRUP/YB3EDWd7rPQ5g=";
  };
in
zigPackage {
  pname = "shed";
  inherit src;
  zig = zig_0_17;
  packageSet = zigPackages {
    zig = zig_0_17;
    inherit src;
    hash = "sha256-Q27nKdzt7wVickeLmJPOFRUf2CQpSQIuZIyAgO9faU0=";
  };
  passVersion = true;
  meta = {
    description = "Keep Zig's local build caches per checkout and its dependency pins current";
    homepage = "https://github.com/baskingspot/shed";
    license = lib.licenses.mit;
    mainProgram = "shed";
    inherit (zig_0_17.meta) platforms;
  };
}
