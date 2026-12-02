# Zig toolchains from the Zig Software Foundation's binary releases.
#
# One tarball holds the compiler, the standard library, and the docs, so a
# version and a platform are the whole identity; there are no components to
# assemble. What this file adds is the part Zig does not ship: the selection,
# and enough data to make it without a network at evaluation time.
#
# A version string is the interface:
#
#   zig-bin."0.17.1"   exactly that release
#   zig-bin."0.17"     the newest 0.17.x release
#   zig-bin.latest     the newest release
#   zig-bin.fromBuildZon ./build.zig.zon
#
# Each is a toolchain set: `.zig` is the compiler, `.default` is everything a
# shell wants. Today those are the same derivation; the language server joins
# them without changing the path.
{
  lib,
  stdenvNoCC,
  coreutils,
  curl,
  minisign,
  xcbuild,
}:
let
  data = builtins.fromJSON (builtins.readFile ./data/releases.json);
  zon = import ./zon.nix { inherit lib; };

  # The Zig Software Foundation's minisign key, from ziglang.org/download.
  # It is an independent check on the hash, not a replacement for it: a
  # mirror can serve other bytes, and a bad commit can pin them, but neither
  # can sign the wrong tarball with this key.
  zigPubkey = "RWSGOq2NVecA2UPNdBUZykf1CCb147pkmdtYxgb3Ti+JO/wCYvhbAb/U";

  # Ascending, so `lib.last` is the newest release.
  sorted = builtins.sort (a: b: lib.versionOlder a b) (builtins.attrNames data);

  # The release line a version belongs to. "0.17.1" and a development build
  # "0.17.0-dev.1234+abc" are both line 0.17.
  line = v: lib.concatStringsSep "." (lib.take 2 (lib.splitVersion v));

  # The newest release in each line, by construction of the fold.
  newestPerLine = lib.foldl' (acc: v: acc // { ${line v} = v; }) { } sorted;

  # The rule: the floor's line selects the series, and the newest patch in
  # that series is the answer. A patch never adds API, so this is the safe
  # direction for a toolchain to move on its own. Nothing crosses a line.
  resolve =
    floor:
    let
      known = builtins.filter (v: line v == line floor) sorted;
    in
    if known == [ ] then
      throw ''
        build.zig.zon declares minimum_zig_version = "${floor}", which needs
        Zig ${line floor}.x. The toolchain data has no ${line floor} release.
        Known releases: ${lib.concatStringsSep ", " sorted}.''
    else
      lib.last known;

  # The tarball, as a fixed-output derivation. `buildCommand` fetches from the
  # org's mirror, zig.baskingspot.dev, and falls back to ziglang.org, verifying
  # the signature of whichever answered before the hash is even considered.
  download =
    { tarball, hash }:
    stdenvNoCC.mkDerivation {
      name = builtins.baseNameOf tarball;
      inherit tarball hash;

      nativeBuildInputs = [
        curl
        minisign
      ];

      buildCommand = ''
        set -eu

        filename=$(basename "$tarball")
        verified=

        for url in "https://zig.baskingspot.dev/$filename" "$tarball"; do
          if ! curl -fsSL --retry 3 --connect-timeout 20 "$url" -o "$TMPDIR/zig.tar.xz"; then
            echo "zig-toolchain: $url did not answer" >&2
            continue
          fi
          if ! curl -fsSL --retry 3 --connect-timeout 20 "$url.minisig" -o "$TMPDIR/zig.minisig"; then
            echo "zig-toolchain: $url.minisig did not answer" >&2
            continue
          fi
          if ! minisign -V -P "${zigPubkey}" -x "$TMPDIR/zig.minisig" -m "$TMPDIR/zig.tar.xz" > "$TMPDIR/comment" 2>&1; then
            echo "zig-toolchain: $url is not signed by the Zig Software Foundation" >&2
            continue
          fi
          # The trusted comment names the file, so a mirror cannot answer with
          # a different build signed by the same key.
          if ! grep -qF "file:$filename" "$TMPDIR/comment"; then
            echo "zig-toolchain: $url signed a different file" >&2
            continue
          fi
          mv "$TMPDIR/zig.tar.xz" "$out"
          verified=1
          break
        done

        if [ -z "$verified" ]; then
          echo "zig-toolchain: no source produced $filename" >&2
          exit 1
        fi
      '';

      outputHash = hash;
      outputHashAlgo = "sha256";
      outputHashMode = "flat";
      preferLocalBuild = true;
    };

  mkZig =
    version:
    let
      release = data.${version} or (throw "zig-toolchain: no release ${version}");
      system = stdenvNoCC.hostPlatform.system;
      artifact = release.${system} or (throw "zig-toolchain: no ${version} binary for ${system}");
    in
    stdenvNoCC.mkDerivation {
      pname = "zig";
      inherit version;

      src = download artifact;

      postPatch = ''
        # std/zig/system.zig inspects /usr/bin/env to find the dynamic linker a
        # native build will use. In the sandbox that is the host's env, not
        # the one this derivation ships.
        substituteInPlace lib/std/zig/system.zig \
          --replace-warn "/usr/bin/env" "${lib.getExe' coreutils "env"}"
      '';

      installPhase = ''
        mkdir -p $out/bin
        install -m755 zig $out/bin/zig
        cp -r lib $out/
        if [ -d doc ]; then cp -r doc $out/; fi
      '';

      # The same build phases and the same knobs as nixpkgs' Zig, so a package
      # written against `zig_0_17` builds with this one unchanged.
      setupHook = ./setup-hook.sh;

      # Zig shells out to xcode-select to find the macOS SDK.
      propagatedNativeBuildInputs = lib.optional stdenvNoCC.hostPlatform.isDarwin xcbuild;

      meta = {
        description = "General-purpose programming language and toolchain";
        homepage = "https://ziglang.org/";
        changelog = "https://ziglang.org/download/${version}/release-notes.html";
        license = lib.licenses.mit;
        mainProgram = "zig";
        inherit (release) date;
      };

      passthru = { inherit (artifact) tarball; };
    };

  mkToolchain =
    version:
    let
      zig = mkZig version;
    in
    {
      inherit version zig;
      default = zig;
    };

  exact = builtins.listToAttrs (
    map (v: {
      name = v;
      value = mkToolchain v;
    }) sorted
  );
in
exact
// builtins.mapAttrs (_: mkToolchain) newestPerLine
// {
  latest = mkToolchain (lib.last sorted);

  # The floor's line picks the series and the newest patch in it. A development
  # version in the floor is not a release, so today it resolves only when its
  # own release line has shipped.
  fromBuildZon =
    file:
    let
      floor = zon.readField "minimum_zig_version" file;
    in
    (mkToolchain (resolve floor)) // { inherit floor; };
}
