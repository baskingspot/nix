# AGENTS.md

Working notes for AI coding agents in baskingspot/nix.

## What this is

Shared flake-parts modules for every baskingspot repo. A module here is copied into the flake of each library, so it has to be a pattern worth copying.

## Environment

The flake is the tool contract. Direnv loads the dev shell from `.envrc`, which provides every tool. The shell is already in it, so run commands directly. For another directory's dev shell, use `direnv exec <dir> <command>`. The justfile is the command interface. Run `just fmt` before you commit, and `just ci` to run what CI runs.

## Layout

- `flake.nix` exports `flakeModules` and `templates`, and owns this repo's own devshell.
- `modules/<name>.nix` is one module. Each adds one `devShells.<name>`.
- `pkgs/<name>/` is a package the overlay exports. `zigPackages` is the primitive; `zigPackage` is the derivation built on it.
- `templates/<name>/` is the flake a new Zig library starts from: `zig-library`.

## Writing a module

- A module that needs one of this flake's inputs, such as `treefmt-nix`, takes it as a first argument: `{ treefmt-nix }: { ... }: { ... }`. Export it with `importApply`. Without it, `inputs` inside the module means the consumer's inputs. A module that needs a file here, like `pkgs/zig-toolchain`, names the path instead and takes no argument.
- A module that needs only nixpkgs is exported as a plain path.
- A toolchain is a version namespace: `zig."0.16"`. The module takes `version` as a release line, resolves it through `pkgs/zig-toolchain`, and sets `devShells."zig-0-16"`. A consumer imports every version it supports; the names do not collide. Adding a version means adding an entry to the namespace in `flake.nix` and its release to the toolchain data.
- A version's shell carries `zig`, `zls`, `ziglint`, and `zigdoc` from `toolchain.complete`. `ziglint` reads the standard library from the `zig` on `PATH`, so it matches the shell's version without a wrapper.
- A language gets its own module, named for the language: `zig`, `terraform`, `shell`, `docker`. It supplies that language's formatter and linter, from the table in the `.github` repo's `docs/TOOLING.md`. A repo imports the language modules it has, and composes their shells with `inputsFrom`. `base` stays small: only what every repo needs.
- `docs` is the one module that is not a language. It carries the docs theme in `docs/theme/`, and `just test-docs` builds a fixture site on it in CI. A change to the theme changes every library's site on its next lock update, so look at the fixture and at stdx before you push one.
- A module carries only the tools of its own language or concern. `oxfmt` is the exception: every repo's lint runs it, so `base` has it, and a repo does not list it in its own `packages`.
- A tool that lives in a language ecosystem runs through that ecosystem's own toolchain when the repo has its manifest: `uvx` with a `pyproject.toml`, `bunx` or `npx` with a `package.json`. The manifest pins the version. A module never ships `ruff`, `ty`, or JavaScript tooling for that case. The flake carries such a tool only when the repo has no manifest for it.
- `nix fmt` is for Nix files only. `base` imports the treefmt-nix module and enables `nixfmt` and `nib`, and nothing else. `nib` runs with the shared policy in `pkgs/nib/nib.toml` and fixes only safe diagnostics; the strict treefmt wrapper forces `NIB_EVAL=0` and unsets `NIX_PATH`. No module adds a treefmt program for another language. Every other language is formatted and linted by its own toolchain, from the repo's justfile, so a module only supplies the tools.
- Only `base` sets `systems`, with `lib.mkDefault`. A consumer can narrow it.
- Put options under `baskingspot.<name>.*`, and give every option that interpolates `${system}` a `defaultText`.
- `inputsFrom` concatenates the inputs' `shellHook` into the consumer's shell. It does not carry `env`; a tool that needs an environment variable gets its own shell, or an option the consumer applies. The opt-in `shed` module uses `shellHook` to put its Nix-built shim first on PATH when composed into a Zig shell.
- Consumers pin their own `nixpkgs`. Never make a consumer follow this flake's nixpkgs for them.

## Conventions

- Recipes carry a `[doc("...")]` directive and a `[group("...")]`. Format Nix with `nix fmt`, never `nixfmt` directly.
- Commit messages are one line, `area: summary`. Every commit is signed. Do not rewrite pushed history.
- Pin every `uses:` by SHA with a version comment. `just pin` pins a new one and `just update` moves them all. The runner label is pinned too, in any workflow that sets one.
- The maintenance job in `gh-actions` runs `nix flake update` here every week. Do not bump inputs by hand without a reason.
- Public text follows the voice guide in the `.github` repo, `docs/VOICE.md`.
- The shared nib policy is `pkgs/nib/nib.toml`, loaded as `NIB_USER_CONFIG` by the `nib` wrapper. Do not add a project `.nib.toml` or `.nib/config.toml`: a project file overrides the shared policy and breaks CI and LSP parity.
