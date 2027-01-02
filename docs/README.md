# The docs module

`flakeModules.docs` gives a library's repo a docs site on the baskingspot theme, served at `baskingspot.dev/NAME/`. The module adds a `docs` devshell with Zola, wrangler, and the command `baskingspot-docs`. The theme is in `theme/`.

## Start a site

Run `baskingspot-docs init NAME` in the repo root.

The command writes `wrangler.jsonc` and `docs/config.toml`. It adds `docs/themes/` to `.gitignore`. It refuses to overwrite an existing file that differs. Set `description` in `docs/config.toml` to the repository About text.

NAME uses lowercase letters, digits, and hyphens. NAME does not start or end with a hyphen and has at most 47 characters.

## Use it

Import the module, and compose its shell into the default shell:

```nix
imports = with inputs.baskingspot.flakeModules; [ base docs ];

devShells.default = pkgs.mkShell {
  inputsFrom = with config.devShells; [ base docs ];
};
```

The repo owns its content and its marks:

| Path                     | Content                                                                                |
| ------------------------ | -------------------------------------------------------------------------------------- |
| `docs/config.toml`       | `theme = "baskingspot"`, the title and description, and `[extra]` (below)              |
| `docs/content/_index.md` | The guide or quickstart. The guide has a contents sidebar                              |
| `docs/content/api.md`    | The API page entry: `template = "api.html"`, a title, and a short body                 |
| `docs/data/api.json`     | The docgen document for that page, schema version 1                                    |
| `docs/static/`           | `logo.svg`, `logo-dark.svg`, `favicon.svg`, `social.png`, and anything the guide links |
| `wrangler.jsonc`         | The Worker `baskingspot-dev-NAME`, assets `./zig-out/site`, no routes                  |

### Split a long guide

Keep one page by default. If the first example gets lost among the chapters, move the guide to `docs/content/guide/_index.md`. Set its frontmatter:

```toml
+++
title = "Guide"
template = "index.html"
+++
```

Create `docs/content/_index.md` with this frontmatter:

```toml
+++
title = "Quickstart"
template = "quickstart.html"
+++
```

Start with one `#` headline and a short description of the result. Use `##` for each step. Put commands in `sh` fences. Keep the install command in the quickstart for `release-prep.py`. Link to a chapter with `guide/#chapter` and back to the install step with `../#install`.

The theme detects the guide directory. It adds both destinations to the header and `llms.txt`. The quickstart numbers the steps and adds a copy button to each shell example. Old root fragments that do not match a quickstart heading go to the guide. Keep the old chapter IDs.

### Site options

The theme owns `style.css`, `badge.svg`, and the templates. A file of the same name in the repo wins, so a repo can override a template. Don't copy the theme's CSS.

`[extra]` in `docs/config.toml` takes `repo = "baskingspot/NAME"` for the GitHub and license links, `api = true` for an "API reference" link to `api/`, `third_party = true` for a link to `THIRD_PARTY.md`, `license = "Apache-2.0"` when the repo is not MIT, and `changelog = false` to hide the changelog link. The footer defaults to MIT.

The repository's root `CHANGELOG.md` is copied into the site as `/NAME/changelog/` for the build and removed afterwards, so the changelog is written once and the site shows it. The copy drops the Keep a Changelog preamble, drops an `Unreleased` section with no entries, and turns each `## [X.Y.Z] - DATE` heading into `## X.Y.Z - DATE`, which the theme makes an anchored heading.

Add `docs/themes/` to `.gitignore`. It holds a link the command makes.

## An API reference

`api = true` in `[extra]` adds the header link. The page itself is the theme's
`api.html`, rendered from `docs/data/api.json`:

- `docs/data/api.json` is the document docgen writes, schema version 1. Zola
  reads `data/` at build time and does not publish it, so the JSON is never
  served next to the page. A schema version other than 1 renders a visible
  warning, not a build failure.
- `docs/content/api.md` is the page entry. It needs frontmatter with a `title`
  and `template = "api.html"`, plus a short body. The template renders the
  whole reference from the JSON and never reads `page.content`, so the body
  exists only for the markdown twin (see below).

The `baskingspot` flake's `docs` devshell provides `docgen` and
`baskingspot-docs`. Generate the JSON first; `--out` is the directory that
receives `api.json`:

```sh
docgen \
  --root src/root.zig \
  --out docs/data \
  --format json \
  --title NAME \
  --repo-url https://github.com/baskingspot/NAME \
  --rev main
```

The repo's `just doc` recipe runs that command and then
`baskingspot-docs build NAME`. The reference and sidebar list root symbols in
alphabetical order within Modules, Functions, Types and Values. Empty groups do
not appear. Types include functions that return a type. Modules and types start
closed. Each group inside a module or type keeps its source order.

If docgen reports a root type alias as a constant, add its name to
`extra.api_type_aliases` in `docs/config.toml`.

The anchor is `package.name + "." + fqn` (`#stdx.base32`). Source links require
`repo_url`. Headings in doc comments sit below the symbol's own heading.

Press `/` to search all symbols, including nested fields and methods.
Lists with more than 20 fields start closed. A direct link opens the parent
sections and highlights the symbol. Doc comments stay raw markdown in the JSON.

The body in `content/api.md` is the only text the markdown twin has. Keep it a
short summary, not a second reference. If it is empty, the twin is just the H1
from the title, which advertises nothing.

## The markdown copy

`baskingspot-docs build` writes a markdown copy of every page next to the HTML,
at the path of the page with `index.md` in place of `index.html`. Zola does not
copy its input, so the command copies `content/` itself, with three changes:

- the TOML frontmatter becomes an H1 from the `title`,
- `load_data` is replaced by the file it names, since a copy cannot render a
  shortcode and the code is most of what a reader came for,
- any other shortcode is left as it is, with a warning on stderr.

`baskingspot-docs build` also writes `llms.txt` in the site directory, in the
same shape as the root file: an H1, a summary blockquote, the markdown copy
prose, and one H2 list per kind of page. The quickstart, guide and API reference
come first when present. Other pages follow. The router serves
it at `baskingspot.dev/NAME/llms.txt` and names it in the `describedby` link
for that site's responses.

The router at baskingspot.dev serves the copy when a request asks for markdown.
See `baskingspot/site`'s README.

## Recipes

```just
doc:
    baskingspot-docs build NAME

guide:
    baskingspot-docs serve NAME

doc-deploy: doc
    wrangler deploy
```

`build` writes `zig-out/site/NAME/` and fails if the HTML has a root-absolute `href` or `src`. Under `/NAME/`, a link to `/style.css` is a 404. Write relative links, such as `api/#symbol`. A library with an API reference runs `zig build docs` first, and its `build.zig` installs the viewer under `docs/static/api`.

Then register the site in `baskingspot/site`. See its README.
