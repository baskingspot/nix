<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/static/logo-dark.svg">
    <img src="docs/static/logo.svg" alt="nix" height="48">
  </picture>
</h1>

Shared flake-parts modules for baskingspot development environments.

Every baskingspot repo needs the same flake skeleton and the same tools. This repo exports them as flake-parts modules. Each module adds one `devShells.<name>`, and a repo composes the ones it wants with `inputsFrom`.

## Modules

- `base`: the three supported systems, and `nix fmt` through treefmt, for Nix files only. It formats with `nixfmt` and fixes with `statix` and `deadnix`. The devshell has `treefmt`, `just`, `fd`, `gh`, `oxfmt` (it formats the Markdown and the workflows in every repo's lint), and the workflow tools `actionlint`, `zizmor`, and `pinact`, because every repo is a GitHub repo. It also has `ast-grep` and `baskingspot-lint`, which runs the house rules.
- `terraform`: OpenTofu and `tflint`. `tofu fmt` formats, and `tflint` and `tofu validate` check.
- `shell`: `shellcheck` and `shfmt`. Shell scripts are always checked.
- `docker`: the Docker CLI with buildx, and `hadolint`. Dockerfiles are always checked. The daemon is not in the shell.
- `docs`: a docs site on the baskingspot theme: Zola, a pinned `wrangler`, and the command `baskingspot-docs`. It is not a language. See `docs/README.md`.
- `zig`: Zig, the matching `zls`, `ziglint`, and `zigdoc`. A version's shell is `devShells."zig-0-16"` or `devShells."zig-0-17"`, and a repo imports the versions it supports. The dot becomes a hyphen because `nix develop .#zig-0.16` reads the dot as an attrpath separator. Each version also exposes `ziglint-0-16` or `ziglint-0-17`, which runs ziglint against that version's standard library; a repo that supports two versions lints with the oldest, so the newer version's deprecations do not fire. The module also reads the project's floor with `zig.fromBuildZon`.

## Lint

Nix has no `nix lint`. The closest standard is `nix fmt`, so `base` puts the Nix linters behind it with [treefmt-nix](https://github.com/numtide/treefmt-nix).

- `nix fmt` formats Nix files and applies the `statix` and `deadnix` fixes.
- `nix fmt -- --ci` changes nothing and fails if a Nix file would change.
- `nix flake check` runs the same check.

`nix fmt` touches `*.nix` and nothing else. Every other language stays with its own toolchain, run from the repo's justfile: `zig fmt` and `ziglint`, `oxfmt` for Markdown, `actionlint` and `zizmor` for workflows, and `just --fmt`.

The house rules are ast-grep rules under `pkgs/ast-grep-rules/rules/`, one directory per language. `baskingspot-lint src` runs all of them, then any in the repo's own `.ast-grep/rules/`. A rule that applies to every repo is added here once; a repo runs the same command with no other change. Each rule carries valid and invalid Zig cases in `pkgs/ast-grep-rules/tests/`; `just test-rules` runs them, and `nix flake check` runs the same test in CI.

## Use

Start a new library from the template:

```sh
nix flake init -t github:baskingspot/nix#zig-library
```

Or add the modules to an existing flake:

```nix
imports = with inputs.baskingspot.flakeModules; [
  base
  zig."0.16"
];

perSystem = { pkgs, config, ... }: {
  devShells.default = pkgs.mkShell {
    inputsFrom = with config.devShells; [ base zig ];
    packages = with pkgs; [ ];
  };
};
```

The `imports` list and the `inputsFrom` list mirror each other. Pick the Zig version once, in the import.

## Zig

A repo with a `build.zig.zon` does not name a Zig version at all:

```nix
imports = with inputs.baskingspot.flakeModules; [
  base
  (zig.fromBuildZon ./build.zig.zon)
];
```

`minimum_zig_version` names the release line, and the newest patch in that line is the toolchain. A floor of `0.17.0` gives 0.17.1 today and 0.17.2 when it ships, and it never crosses into 0.18, because a Zig minor does not keep the previous one's API. The shell is `devShells.zig`.

A repo that supports more than one version imports each one it wants. The names do not collide:

```nix
imports = with inputs.baskingspot.flakeModules; [
  base
  zig."0.16"
  zig."0.17"
];
```

Zig is not TOML, so the field is read off its line rather than parsed. A commented-out value does not win, and a file without the field is an evaluation error.

### Without the modules

A flake that does not use these modules takes the overlay:

```nix
inputs.baskingspot = {
  url = "github:baskingspot/nix";
  inputs.nixpkgs.follows = "nixpkgs";
};

# ...
pkgs = import nixpkgs {
  inherit system;
  overlays = [ baskingspot.overlays.default ];
};
```

Then `pkgs.zig-bin` answers in four shapes:

```nix
pkgs.zig-bin."0.17.1"                     # exactly that release
pkgs.zig-bin."0.17"                       # the newest 0.17.x
pkgs.zig-bin.latest                       # the newest release
pkgs.zig-bin.fromBuildZon ./build.zig.zon # the floor's line, newest patch
```

Each one is a toolchain set:

| Attribute          | What it is                                                                     |
| ------------------ | ------------------------------------------------------------------------------ |
| `.zig`             | the compiler, with the setup hook, so a derivation puts this in `nativeBuildInputs` |
| `.zls`             | the language server built for that Zig, or `null` when there is no pairing     |
| `.ziglint`         | ziglint, or `null` on a system without a release                               |
| `.zigdoc`          | zigdoc, or `null` on a system without a release                                |
| `.minimal`         | the compiler again                                                             |
| `.default`         | zig and zls                                                                    |
| `.complete`        | zig, zls, ziglint, and zigdoc                                                  |

`.default` and `.complete` are joins, so they are for shells. They do not carry the setup hook. A derivation wants `.zig`.

### Where the binaries come from

`pkgs/zig-toolchain/data/` holds every version and hash, and the fetch tries `zig.baskingspot.dev` first and the publisher second. The Zig tarball is checked against the Zig Software Foundation's minisign key and the file name in the trusted comment; zls is checked against the zigtools key. A mirror can serve other bytes; it cannot sign them.

The release line is `0.16` and `0.17` today. The supported systems are `x86_64-linux`, `aarch64-linux`, and `aarch64-darwin`.

### A limit worth knowing

The official Zig binary finds the host libc by reading `/usr/bin/env` at run time. A Nix build sandbox has no `/usr`, so that detection fails and the compiler falls back to musl. A `zig build` in the sandbox therefore links musl rather than the stdenv's glibc, which is fine for a library and often fine for a program, but it is not the artifact nixpkgs' Zig would produce. A package that must link the stdenv's glibc keeps `pkgs.zig_<version>.hook` until this is solved. `z53`'s flake does exactly that, and uses the toolchain for its shell.

The flake sets no `nixConfig`, so a repo does not ask you to trust a cache when you enter it. To use the org's caches, add them to your own Nix configuration:

```
extra-substituters = https://baskingspot.cachix.org https://mattrobenolt.cachix.org
extra-trusted-public-keys = baskingspot.cachix.org-1:4KDZc1xfJdL8VGAOZo1SkOgZlqMNH+thBzux9J66EjU= mattrobenolt.cachix.org-1:sn1IDSC4OxQvWaOVD4RRcqyKlket5wgb11nd1QII6i8=
```

The Zig compiler, `zls`, `ziglint`, and `zigdoc` come from this flake's own `pkgs/zig-toolchain`, which pins every hash and checks the Zig Software Foundation's signature. Your `nixpkgs` stays your own pin, and it no longer decides which Zig you get.

## Work on it

`nix develop` provides the tools, and `direnv allow` loads them. `just` lists the recipes, and `just ci` runs what CI runs.

## License

MIT. See `LICENSE`. The logo files in `docs/static/` are baskingspot marks and are not covered by it. See `docs/static/LICENSE`.

## How it's made

Built with LLM assistance. [How, in detail](https://github.com/baskingspot/.github/blob/main/docs/AI.md).

<a href="https://github.com/baskingspot"><img src="https://raw.githubusercontent.com/baskingspot/.github/main/brand/assets/badge.svg" alt="baskingspot" height="24"></a>
