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
    rev = "9d79d52a3c35aa1f2953c62d62ed1cee71a7da37"; # v0.2.0
    hash = "sha256-9GzisrDeKsMcp2ph9xrbk9EInvPDiq5UkT9iXt6ge+I=";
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
