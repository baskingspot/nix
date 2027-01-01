# nib, pinned to an upstream commit. The upstream package.nix builds with the
# consumer's nixpkgs, so rustc and the ShellCheck fallback come from this
# flake's toolchain. builtins.fetchTarball keeps evaluation free of
# import-from-derivation.
{ callPackage }:
let
  src = builtins.fetchTarball {
    url = "https://github.com/manic-systems/nib/archive/ff9ea4b36355346de9dcb79230b1b3e6d4da8e7f.tar.gz";
    sha256 = "sha256-sGDnkh/JjAXDIOkSdQntqQguYUyWejXZvtviqskubug=";
  };
in
callPackage "${src}/nix/package.nix" { }
