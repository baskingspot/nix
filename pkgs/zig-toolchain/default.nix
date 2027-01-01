# Zig toolchains from the Zig Software Foundation's binary releases.
#
# One tarball holds the compiler, the standard library, and the docs, so a
# version and a platform are the whole identity; there are no components to
# assemble. What this file adds is the part Zig does not ship: the selection,
# the tools that belong beside the compiler, and enough data to make both
# without a network at evaluation time.
#
# A version string is the interface:
#
#   zig-bin."0.17.1"   exactly that release
#   zig-bin."0.17"     the newest 0.17.x release
#   zig-bin.latest     the newest release
#   zig-bin.fromBuildZon ./build.zig.zon
#
# Each is a toolchain set. `.zig` is the compiler, which is what a derivation
# wants in `nativeBuildInputs` because it carries the setup hook. `.minimal`
# is that same compiler, `.default` adds the language server, and `.complete`
# adds ziglint and zigdoc. A shell wants `.default` or `.complete`.
{
  lib,
  stdenv,
  stdenvNoCC,
  callPackage,
  coreutils,
  symlinkJoin,
  writeText,
  xcbuild,
}:
let
  fetch = callPackage ./fetch.nix { };
  zon = import ./zon.nix { inherit lib; };

  data = builtins.fromJSON (builtins.readFile ./data/releases.json);
  zlsData = builtins.fromJSON (builtins.readFile ./data/zls.json);
  programs = builtins.fromJSON (builtins.readFile ./data/programs.json);

  inherit (stdenvNoCC.hostPlatform) isLinux system;

  # The official compiler cannot detect the host libc in a sandbox, so the
  # build is told which target and interpreter to use. Naming a target stops
  # Zig emitting an rpath for each -L, which is why the setup hook tells a
  # project that links libraries to set each_lib_rpath.
  zigDefaultTargetFlag = lib.optionalString isLinux "-Dtarget=${system}-gnu.${stdenv.cc.libc.version}";
  zigDefaultLinkerFlag = lib.optionalString isLinux "-Ddynamic-linker=${stdenv.cc.bintools.dynamicLinker}";

  # The Zig Software Foundation's minisign key, from ziglang.org/download.
  # It is an independent check on the hash, not a replacement for it.
  zigPubkey = "RWSGOq2NVecA2UPNdBUZykf1CCb147pkmdtYxgb3Ti+JO/wCYvhbAb/U";

  # ZLS's key, from zigtools.org/zls/install.
  zlsPubkey = "RWR+9B91GBZ0zOjh6Lr17+zKf5BoSuFvrx2xSeDE57uIYvnKBGmMjOex";

  # Ascending, so `lib.last` is the newest release.
  sorted = builtins.sort lib.versionOlder (builtins.attrNames data);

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

  mkZig =
    version:
    let
      release = data.${version} or (throw "zig-toolchain: no release ${version}");
      artifact = release.${system} or (throw "zig-toolchain: no ${version} binary for ${system}");
      tarball = builtins.baseNameOf artifact.tarball;
    in
    stdenvNoCC.mkDerivation {
      pname = "zig";
      inherit version;

      src = fetch {
        name = tarball;
        # The org's mirror, then the publisher.
        urls = [
          "https://zig.baskingspot.dev/${tarball}"
          artifact.tarball
        ];
        inherit (artifact) hash;
        pubkey = zigPubkey;
      };

      # std/zig/system.zig inspects an ELF on the system to find the dynamic
      # linker a native build will use, and it reads it at run time. Nix has no
      # /usr/bin/env, so the path is patched to this coreutils. Coreutils is a
      # build input, not just a string in the patch, because the sandbox has to
      # contain the file the compiler opens. Without it the detection fails and
      # the official binary, which is built for musl, links musl into every
      # native build.
      nativeBuildInputs = [ coreutils ];

      postPatch = ''
        substituteInPlace lib/std/zig/system.zig \
          --replace-warn "/usr/bin/env" "${lib.getExe' coreutils "env"}"
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p $out/bin
        install -m755 zig $out/bin/zig
        cp -r lib $out/
        if [ -d doc ]; then cp -r doc $out/; fi
        runHook postInstall
      '';

      # The same build phases and the same knobs as nixpkgs' Zig, so a package
      # written against `zig_0_17` builds with this one unchanged.
      setupHook = writeText "zig-setup-hook.sh" (
        lib.replaceStrings
          [ "@zigDefaultTargetFlag@" "@zigDefaultLinkerFlag@" ]
          [ zigDefaultTargetFlag zigDefaultLinkerFlag ]
          (builtins.readFile ./setup-hook.sh)
      );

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

      passthru = { inherit tarball; };
    };

  # ZLS pairs with a Zig version, not with a line. A patch release keeps its
  # language server; a development build needs the server built against that
  # same build, so the pairing is data and not a rule.
  mkZls =
    zlsVersion:
    let
      artifact = zlsData.releases.${zlsVersion}.${system} or null;
    in
    if zlsVersion == null || artifact == null then
      null
    else
      stdenvNoCC.mkDerivation {
        pname = "zls";
        version = zlsVersion;

        src = fetch {
          name = builtins.baseNameOf artifact.tarball;
          # The org's mirror, then the publisher.
          urls = [
            "https://zig.baskingspot.dev/zls/${builtins.baseNameOf artifact.tarball}"
            artifact.tarball
          ];
          inherit (artifact) hash;
          pubkey = zlsPubkey;
        };

        # The tarball has no top-level directory to strip.
        sourceRoot = ".";

        installPhase = ''
          runHook preInstall
          install -Dm755 zls $out/bin/zls
          runHook postInstall
        '';

        meta = {
          description = "Zig language server";
          homepage = "https://zigtools.org/zls/";
          license = lib.licenses.mit;
          mainProgram = "zls";
        };
      };

  # The org's own programs that run beside the compiler. Their release
  # platform names are not the Nix ones, so the data holds the Nix name and
  # the tarball carries the rest. A platform without a release is null.
  mkProgram =
    name:
    let
      program = programs.${name};
      artifact = program.${system} or null;
    in
    if artifact == null then
      null
    else
      stdenvNoCC.mkDerivation {
        pname = name;
        inherit (program) version;

        src = fetch {
          name = builtins.baseNameOf artifact.tarball;
          # The org's mirror, then the publisher.
          urls = [
            "https://zig.baskingspot.dev/${name}/v${program.version}/${builtins.baseNameOf artifact.tarball}"
            artifact.tarball
          ];
          inherit (artifact) hash;
        };

        installPhase = ''
          runHook preInstall
          install -Dm755 ${name} $out/bin/${name}
          runHook postInstall
        '';

        meta = {
          description =
            {
              ziglint = "Opinionated linting for Zig";
              zigdoc = "Zig standard library documentation in the terminal";
            }
            .${name};
          homepage = "https://github.com/baskingspot/${name}";
          license = lib.licenses.mit;
          mainProgram = name;
        };
      };

  mkToolchain =
    version:
    let
      zig = mkZig version;
      zls = mkZls (zlsData.forZig.${version} or null);
      ziglint = mkProgram "ziglint";
      zigdoc = mkProgram "zigdoc";
      join =
        name: paths:
        symlinkJoin {
          inherit name;
          paths = builtins.filter (p: p != null) paths;
          meta = zig.meta // {
            mainProgram = "zig";
          };
        };
    in
    {
      inherit
        version
        zig
        zls
        ziglint
        zigdoc
        ;

      # `zig` again, under the name a profile uses.
      minimal = zig;

      # A shell with an editor that matches the compiler.
      default = join "zig-${version}" [
        zig
        zls
      ];

      # Everything the org runs beside Zig, where the platform has a release.
      complete = join "zig-${version}-complete" [
        zig
        zls
        ziglint
        zigdoc
      ];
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
