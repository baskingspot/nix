<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/static/logo-dark.svg">
    <img src="docs/static/logo.svg" alt="nix" height="48">
  </picture>
</h1>

Shared flake-parts modules for baskingspot development environments.

Every baskingspot repo needs the same flake skeleton and the same tools. This repo exports them as flake-parts modules. Each module adds one `devShells.<name>`, and a repo composes the ones it wants with `inputsFrom`.

## Modules

- `base`: the three supported systems, and `nix fmt` through treefmt, for Nix files only. It formats with `nixfmt` and fixes and lints with `nib`. The devshell has `nib`, `nixfmt`, `treefmt`, `just`, `fd`, `gh`, `oxfmt` (it formats the Markdown and the workflows in every repo's lint), and the workflow tools `actionlint`, `zizmor`, `pinact`, and `gh-actions-lock`, because every repo is a GitHub repo. `gh-actions-lock` is the standalone command (`gh-actions-lock --verify-local`); there is no `gh actions-lock` subcommand. It also has `ast-grep` and `baskingspot-lint`, which runs the house rules.
- `shed`: opt-in Zig cache wrapper. It builds a pinned `baskingspot/shed` with Nix and provides `devShells.shed` with a `zig` shim in front of the shell's selected Zig compiler. Compose it with `inputsFrom = [ config.devShells.base config.devShells.zig config.devShells.shed ]`. It removes an inherited `ZIG_LOCAL_CACHE_DIR` that points at `$HOME/.cache/zig`, leaves `ZIG_LOCAL_PKG_DIR` alone, and uses the selected `zig` behind the shim. Set `SHED_DISABLE=1` to bypass it completely; no `shed setup` or home-directory shim is needed.
- `terraform`: OpenTofu and `tflint`. `tofu fmt` formats, and `tflint` and `tofu validate` check.
- `shell`: `shellcheck` and `shfmt`. Shell scripts are always checked.
- `docker`: the Docker CLI with buildx, and `hadolint`. Dockerfiles are always checked. The daemon is not in the shell.
- `docs`: a docs site on the baskingspot theme: Zola, a pinned `wrangler`, and the command `baskingspot-docs`. It is not a language. See `docs/README.md`.
- `zig`: Zig, the matching `zls`, `ziglint`, and `zigdoc`. A version's shell is `devShells."zig-0-16"` or `devShells."zig-0-17"`, and a repo imports the versions it supports. The dot becomes a hyphen because `nix develop .#zig-0.16` reads the dot as an attrpath separator. `ziglint` reads the standard library from the `zig` on `PATH`, so the shell's toolchain is the one it checks against. The module also reads the project's floor with `zig.fromBuildZon`.

## Lint

Nix has no `nix lint`. The closest standard is `nix fmt`, so `base` puts the Nix formatter and linter behind it with [treefmt-nix](https://github.com/numtide/treefmt-nix).

- `nix fmt` formats Nix files with `nixfmt` and applies the safe `nib` fixes.
- `nix fmt -- --ci` fails on a formatting change or a `nib` warning or error; `nib` hints do not fail. The run can leave a safe fix in the working tree before it fails.
- `nix flake check` runs the same check.

The shared policy is `pkgs/nib/nib.toml`, loaded by the `nib` wrapper on the devshell `PATH`. The policy selects every nib rule except `unimported-file` and `unqualified-lib-function`. The first cannot see NixOS modules loaded by an OpenTofu template rather than a Nix import. The second asks for full `lib.strings.optionalString` paths where the org uses short `lib.*` aliases. The opt-in statix rules `bool-comparison`, `eta-reduction`, `empty-pattern`, `redundant-pattern-bind`, and `repeated-keys` are enabled.

Treefmt runs `nib` through a strict wrapper that sets `NIB_EVAL=0` and unsets `NIX_PATH`. Those static checks read only the shared policy and the repo: no user config, no Nix evaluation, no network fetch. Other CI steps, such as Nix fetching flake inputs, still use the network. The `nib` on `PATH` loads the same policy and keeps your `NIX_PATH`; set `NIB_EVAL=1` to enable evaluation. Do not add `.nib.toml` or `.nib/config.toml` to a repo: a project file overrides the shared policy. Use `nib check --only` only for one-off debugging; it bypasses the policy and context.

For editor diagnostics, run `nib lsp` from the devshell. It uses the same wrapper and policy, and `nixfmt` is on `PATH` for document formatting. The language server evaluates workspace names by default, so `nib check --eval` matches its diagnostics; `NIB_EVAL=0 nib check` matches the CI run.

`nix fmt` touches `*.nix` and nothing else. Every other language stays with its own toolchain, run from the repo's justfile: `ziglint fmt` and `ziglint`, `oxfmt` for Markdown, `actionlint` and `zizmor` for workflows, and `just --fmt`.

The house rules are ast-grep rules under `pkgs/ast-grep-rules/rules/`, one directory per language. `baskingspot-lint src` runs all of them, then any in the repo's own `.ast-grep/rules/`. A rule that applies to every repo is added here once; a repo runs the same command with no other change. Each rule carries valid and invalid Zig cases in `pkgs/ast-grep-rules/tests/`; `just test-rules` runs them, and `nix flake check` runs the same test in CI.

## Use

Start a new library from the template:

```sh
nix flake init -t github:baskingspot/nix#zig-library
```

The template enables shed in the default development shell. Set `SHED_DISABLE=1` before shell entry to run Zig directly.

The template carries `.envrc`, `.gitignore`, and a `.ziglint.zon` that sets the house line limit of 100 bytes for `Z024`. Its paths are the two `zig init` writes, `build.zig` and `src`, because a path ziglint cannot open is an error; add the others when the directories exist.

Or add the modules to an existing flake:

```nix
imports = with inputs.baskingspot.flakeModules; [
  base
  zig."0.16"
];

perSystem = { pkgs, config, ... }: {
  devShells.default = pkgs.mkShell {
    inputsFrom = with config.devShells; [ base zig ];
    packages = [ ];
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

The template is copied before `zig init` writes the manifest, so it passes a fallback:

```nix
(zig.fromBuildZon { file = ./build.zig.zon; fallback = "0.17"; })
```

A tree with no `build.zig.zon` yet gets that release line, and the floor takes over as soon as the file exists.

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

| Attribute   | What it is                                                                          |
| ----------- | ----------------------------------------------------------------------------------- |
| `.zig`      | the compiler, with the setup hook, so a derivation puts this in `nativeBuildInputs` |
| `.zls`      | the language server built for that Zig, or `null` when there is no pairing          |
| `.ziglint`  | ziglint, or `null` on a system without a release                                    |
| `.zigdoc`   | zigdoc, or `null` on a system without a release                                     |
| `.minimal`  | the compiler again                                                                  |
| `.default`  | zig and zls                                                                         |
| `.complete` | zig, zls, ziglint, and zigdoc                                                       |

`.default` and `.complete` are joins, so they are for shells. They do not carry the setup hook. A derivation wants `.zig`.

The overlay also adds `pkgs.zigPackages`. It builds the one directory that `zig build --system` reads, as a fixed-output derivation:

```nix
pkgs.zigPackages {
  zig = pkgs.zig-bin."0.17".zig;
  src = ./.;
  hash = "sha256-...";
}
```

`src` must contain `build.zig` and `build.zig.zon`, and any file `build.zig` reads while it declares steps. The derivation runs `zig build --fetch=all --pkg-dir` to fetch every dependency, lazy ones included. One hash covers the whole directory; recompute it with `nix hash path` on a direct fetch.

`pkgs.zigPackage` is the convenience above it. It reads the version from `build.zig.zon`, adds the `--system` flag, and returns the program's derivation:

```nix
pkgs.zigPackage {
  pname = "example";
  src = ./.;
  zig = pkgs.zig-bin."0.17".zig;
  packageSet = pkgs.zigPackages {
    zig = pkgs.zig-bin."0.17".zig;
    src = ./.;
    hash = "sha256-...";
  };
  passVersion = true; # when build.zig declares the -Dversion option
  meta = {
    description = "Example";
    homepage = "https://github.com/baskingspot/example";
    license = pkgs.lib.licenses.mit;
    mainProgram = "example";
  };
}
```

`src` must contain `build.zig.zon`; pass `version` to override its `.version` field. A package with its own build steps can drop a level and use `zigPackages` directly.

### Where the binaries come from

`pkgs/zig-toolchain/data/` holds every version and hash, and the fetch tries `zig.baskingspot.dev` first and the publisher second. The Zig tarball is checked against the Zig Software Foundation's minisign key and the file name in the trusted comment; zls is checked against the zigtools key. A mirror can serve other bytes; it cannot sign them.

The release line is `0.16` and `0.17` today. The supported systems are `x86_64-linux`, `aarch64-linux`, and `aarch64-darwin`.

### The target is named, not detected

The official Zig binary finds the host libc by reading `/usr/bin/env` at run time. A Nix build sandbox has no `/usr`, so that detection fails and the compiler falls back to musl. Zig tracks the problem as [ziglang/zig#15898](https://github.com/ziglang/zig/issues/15898), and a prebuilt Zig cannot fix it from the inside: nixpkgs' Zig works only because it is compiled from source after that path is patched.

So the setup hook names the target and the interpreter on Linux, the same way nixpkgs' hook names the CPU baseline:

```
-Dtarget=aarch64-linux-gnu.2.44
-Ddynamic-linker=/nix/store/.../ld-linux-aarch64.so.1
```

Naming a target stops Zig emitting an rpath for each `-L` path. A project that links libraries from nixpkgs sets one line on its compile step:

```zig
executable.each_lib_rpath = true;
```

`z53` does that, and its package builds with the toolchain like any other. A project that sets `dontSetZigDefaultFlags` takes over all four flags.

## Work on it

Direnv loads the dev shell from `.envrc`, which provides the tools. `just` lists the recipes, and `just ci` runs what CI runs.

## License

MIT. See `LICENSE`. The logo files in `docs/static/` are baskingspot marks and are not covered by it. See `docs/static/LICENSE`.

## How it's made

Built with LLM assistance. [How, in detail](https://github.com/baskingspot/.github/blob/main/docs/AI.md).

<a href="https://github.com/baskingspot"><img src="https://raw.githubusercontent.com/baskingspot/.github/main/brand/assets/badge.svg" alt="baskingspot" height="24"></a>
