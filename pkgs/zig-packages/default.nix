# A package's Zig dependencies as one directory, for `zig build --system`.
#
# Zig knows how to assemble the directory. `zig build --fetch=all` fetches
# every dependency, lazy ones included, into `--pkg-dir`, filtered by each
# manifest's `.paths` and checked against its hash. One Nix fixed-output hash
# covers the whole set: the output of `nix hash path` on a direct fetch.
#
# The hash changes when any reachable dependency pin changes. Recompute it by
# repeating the fetch into a fresh directory and running `nix hash path` on it.
{
  lib,
  stdenvNoCC,
}:
{
  name ? "zig-packages",
  # A Zig compiler, which may be a toolchain set's `.zig` or a nixpkgs zig.
  zig,
  # The package tree. It must contain build.zig and build.zig.zon, and any
  # file build.zig reads while it declares its steps.
  src,
  # The `nix hash path` of the directory this derivation produces.
  hash,
}:
stdenvNoCC.mkDerivation {
  inherit name src;

  nativeBuildInputs = [ zig ];

  # No phases: the output is the fetched tree itself, with no fixup pass to
  # change modes or strip files.
  buildCommand = ''
    set -eu

    export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global-cache"
    export ZIG_LOCAL_CACHE_DIR="$TMPDIR/zig-local-cache"
    mkdir -p "$ZIG_GLOBAL_CACHE_DIR" "$ZIG_LOCAL_CACHE_DIR" "$TMPDIR/src"
    cp -a "$src/." "$TMPDIR/src/"
    cd "$TMPDIR/src"

    zig build --fetch=all --pkg-dir "$TMPDIR/p"

    # An empty dependency graph leaves no directory behind.
    mkdir -p "$TMPDIR/p"
    mv "$TMPDIR/p" "$out"
  '';

  outputHash = hash;
  outputHashAlgo = "sha256";
  outputHashMode = "recursive";

  meta = {
    description = "A package's Zig dependency directory, fetched by the pinned compiler";
    platforms = lib.platforms.unix;
  };
}
