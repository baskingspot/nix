# baskingspot/nix: shared flake-parts modules. README.md says what is in it.
# AGENTS.md holds the working conventions.

[private]
default:
    @just --list

[doc("Check Nix, shell, the theme's CSS and JS, Markdown, the justfile, and the workflows")]
[group("lint")]
lint:
    nix fmt -- --ci
    shfmt -d modules/docs-cli.sh pkgs/baskingspot-lint/baskingspot-lint.sh pkgs/baskingspot-lint/tests/run.sh scripts/*.sh
    shellcheck modules/docs-cli.sh pkgs/baskingspot-lint/baskingspot-lint.sh pkgs/baskingspot-lint/tests/run.sh scripts/*.sh
    oxfmt --check README.md AGENTS.md docs/README.md docs/theme/static/style.css docs/theme/static/api.css docs/theme/static/api.js docs/theme/static/quickstart.js .github
    oxlint --deny-warnings docs/theme/static/*.js
    actionlint
    zizmor .
    just --fmt --check

[doc("Format everything lint checks, and apply the nib fixes")]
[group("lint")]
fmt:
    nix fmt
    shfmt -w modules/docs-cli.sh pkgs/baskingspot-lint/baskingspot-lint.sh pkgs/baskingspot-lint/tests/run.sh scripts/*.sh
    oxfmt README.md AGENTS.md docs/README.md docs/theme/static/style.css docs/theme/static/api.css docs/theme/static/api.js docs/theme/static/quickstart.js .github
    just --fmt

[doc("Evaluate every flake output, build every devshell, and run the Nix lint as a flake check")]
[group("test")]
check:
    nix flake check

[doc("Test the shared ast-grep rules against their valid and invalid cases")]
[group("test")]
test-rules:
    cd pkgs/ast-grep-rules && ast-grep test --skip-snapshot-tests

[doc("Test the shared lint's changelog rules against their fixture changelogs")]
[group("test")]
test-lint:
    #!/usr/bin/env bash
    set -euo pipefail
    lint=$(nix build .#baskingspot-lint --no-link --print-out-paths)/bin/baskingspot-lint
    bash pkgs/baskingspot-lint/tests/run.sh "$lint"

[doc("Build the fixture site on the docs theme and check its output, the way a library's doc recipe does")]
[group("test")]
test-docs:
    #!/usr/bin/env bash
    set -euo pipefail
    out=$(mktemp -d)
    alt=$(mktemp -d)
    trap 'rm -rf "$out" "$alt"' EXIT
    # Run the command from the checkout with the theme beside it, not the store
    # copy the devshell pins: a theme edit, including a new template, has to be
    # what the fixture builds on.
    BASKINGSPOT_DOCS_ROOT=docs/fixture BASKINGSPOT_DOCS_OUT="$out" \
        BASKINGSPOT_DOCS_THEME="$PWD/docs/theme" bash modules/docs-cli.sh build fixture
    test "$(readlink docs/fixture/themes/baskingspot)" = "$PWD/docs/theme"
    # Byte for byte, so the CSS the fixture serves is the checkout's theme file.
    cmp -s docs/theme/static/style.css "$out/fixture/style.css"
    cmp -s docs/theme/static/api.css "$out/fixture/api.css"
    cmp -s docs/theme/static/api.js "$out/fixture/api.js"
    for f in index.html style.css api.css api.js badge.svg logo.svg social.png; do test -s "$out/fixture/$f"; done
    grep -q 'href="https://baskingspot.dev/fixture/style.css"' "$out/fixture/index.html"
    grep -q 'View on GitHub' "$out/fixture/index.html"
    grep -q 'class="layout has-toc"' "$out/fixture/index.html"
    # The API page: the theme template, the data, and the CSS all have to be in
    # the output. A root-absolute link would break under /fixture/.
    api="$out/fixture/api/index.html"
    test -s "$api"
    grep -q 'dx-title">API reference' "$api"
    grep -q 'id="fixture.widget"' "$api"
    grep -q 'href="#fixture.widget"' "$api"
    grep -q 'Widget.append' "$api"
    # The fixture interleaves types and values. Both views must agree on order and aliases.
    for group in Modules:1 Functions:1 Types:2 Values:2; do
        grep -Fq "<summary>${group%:*} <span>${group#*:}</span>" "$api"
    done
    expected='widget render Error Mode allocator VERSION'
    test "$(sed -nE 's/.*<li><a href="#fixture\.([^."]+)".*/\1/p' "$api" | paste -sd ' ' -)" = "$expected"
    test "$(sed -nE 's/^<section class="dx-[^"]+" id="fixture\.([^."]+)".*/\1/p' "$api" | paste -sd ' ' -)" = "$expected"
    test "$(sed -nE 's/^<h2 class="dx-category" id="api-([a-z]+)".*/\1/p' "$api" | paste -sd ' ' -)" = 'modules functions types values'
    grep -Fq 'href="#fixture.Mode.compact">compact</a> = format.compact</code>' "$api"
    grep -q 'https://github.com/baskingspot/nix/blob/main/src/widget.zig#L21' "$api"
    ! grep -Eq '(href|src|srcset)="/[^/]' "$api"
    grep -q 'href="https://baskingspot.dev/fixture/style.css"' "$api"
    grep -q 'dx-nav' "$out/fixture/api.css"
    grep -q 'src="https://baskingspot.dev/fixture/api.js"' "$api"
    # data/ is a Zola input, not a published path.
    test ! -e "$out/fixture/data/api.json"
    # The markdown twin: an H1 from the title, no TOML frontmatter, and the
    # load_data example expanded, since a copy cannot render a shortcode.
    test -s "$out/fixture/index.md"
    head -1 "$out/fixture/index.md" | grep -qx '# fixture'
    ! grep -q '^+++$' "$out/fixture/index.md"
    grep -q 'pub const hello = "world";' "$out/fixture/index.md"
    ! grep -q 'load_data' "$out/fixture/index.md"
    # The API page's only hand-written text is the paragraph the twin keeps.
    test -s "$out/fixture/api/index.md"
    grep -q 'generated from' "$out/fixture/api/index.md"
    # The per-site llms.txt: same shape as the root file, with the guide first
    # and the API page second.
    llms="$out/fixture/llms.txt"
    test -s "$llms"
    grep -qx '# fixture' "$llms"
    grep -qx '> A site the theme builds in CI.' "$llms"
    grep -Fq '`/fixture/` is `/fixture/index.md`' "$llms"
    grep -Fq 'Accept: text/markdown' "$llms"
    grep -qx '## Guide' "$llms"
    grep -Fxq -- '- [fixture](https://baskingspot.dev/fixture/)' "$llms"
    grep -qx '## API reference' "$llms"
    grep -Fxq -- '- [API reference](https://baskingspot.dev/fixture/api/)' "$llms"
    ! grep -q '^## Pages$' "$llms"
    grep -qx '## Optional' "$llms"
    grep -Fxq -- '- [fixture on GitHub](https://github.com/baskingspot/nix): the source.' "$llms"
    # A site with no API page still gets a file, and its sections are listed.
    mkdir -p "$alt/fixture/content/rules"
    cp docs/fixture/config.toml "$alt/fixture/"
    cp -r docs/fixture/content docs/fixture/data docs/fixture/static docs/fixture/examples "$alt/fixture/"
    rm "$alt/fixture/content/api.md"
    printf '+++\ntitle = "Rules"\n+++\n\n# Rules\n' >"$alt/fixture/content/rules/_index.md"
    printf '+++\ntitle = "Z001: Example"\n+++\n\n# Z001: Example\n' >"$alt/fixture/content/rules/z001.md"
    printf '# Changelog\n\n## [0.1.0] - 2026-01-01\n\n- Added.\n' >"$alt/CHANGELOG.md"
    BASKINGSPOT_DOCS_ROOT="$alt/fixture" BASKINGSPOT_DOCS_OUT="$alt/out" \
        BASKINGSPOT_DOCS_THEME="$PWD/docs/theme" bash modules/docs-cli.sh build fixture
    alt_llms="$alt/out/fixture/llms.txt"
    test -s "$alt_llms"
    grep -qx '## Guide' "$alt_llms"
    grep -Fxq -- '- [fixture](https://baskingspot.dev/fixture/)' "$alt_llms"
    ! grep -q '^## API reference$' "$alt_llms"
    ! grep -Fq '/fixture/api/' "$alt_llms"
    grep -qx '## Pages' "$alt_llms"
    grep -Fxq -- '- [Changelog](https://baskingspot.dev/fixture/changelog/)' "$alt_llms"
    grep -Fxq -- '- [Rules](https://baskingspot.dev/fixture/rules/)' "$alt_llms"
    grep -Fxq -- '- [Z001: Example](https://baskingspot.dev/fixture/rules/z001/)' "$alt_llms"

    # A split site opts in with content alone. Keep both paths under the slug.
    cp docs/fixture/content/api.md "$alt/fixture/content/"
    mkdir "$alt/fixture/content/guide"
    printf '+++\ntitle = "Guide"\ntemplate = "index.html"\n+++\n\n# Getting started\n' >"$alt/fixture/content/guide/_index.md"
    printf '+++\ntitle = "Quickstart"\ntemplate = "quickstart.html"\n+++\n\n# Hello\n\n## Install\n' >"$alt/fixture/content/_index.md"
    BASKINGSPOT_DOCS_ROOT="$alt/fixture" BASKINGSPOT_DOCS_OUT="$alt/out" \
        BASKINGSPOT_DOCS_THEME="$PWD/docs/theme" bash modules/docs-cli.sh build fixture
    split="$alt/out/fixture"
    ! grep -q 'class="split"' "$out/fixture/index.html"
    grep -q 'class="layout has-toc"' "$split/guide/index.html"
    grep -q 'class="quickstart"' "$split/index.html"
    grep -q 'src="https://baskingspot.dev/fixture/quickstart.js"' "$split/index.html"
    cmp docs/theme/static/quickstart.js "$split/quickstart.js"
    for path in '' guide/ api/ changelog/; do
        html="$split/${path}index.html"
        grep -q 'href="https://baskingspot.dev/fixture/guide/"' "$html"
        test "$(grep -c 'aria-current="page"' "$html")" = 1
    done
    grep -q 'aria-current="page">Guide' "$split/guide/index.html"
    grep -qx '# Getting started' "$split/guide/index.md"
    grep -Fxq -- '- [Quickstart](https://baskingspot.dev/fixture/)' "$alt_llms"
    test "$(grep -Fc 'https://baskingspot.dev/fixture/guide/' "$alt_llms")" = 1

[doc("Refresh the Zig, ZLS, and program data from their publishers. The maintenance job runs this; a wrong hash fails a build, not a checkout")]
[group("toolchain")]
update-toolchain:
    bash scripts/update-toolchain-data.sh

[doc("Test baskingspot-docs init offline: writes the config files, stays idempotent, and refuses conflicts")]
[group("test")]
test-docs-cli:
    bash scripts/test-docs-cli.sh

[doc("Test the toolchain data updater offline with a fake curl")]
[group("test")]
test-toolchain:
    bash scripts/test-update-toolchain-data.sh

[doc("Everything CI runs")]
[group("ci")]
ci: lint check test-docs test-docs-cli test-toolchain

[doc("Pin every Action to a commit SHA, leaving versions as they are. Needs GITHUB_TOKEN")]
[group("actions")]
pin:
    pinact run

# Three days of trailing age for other people's actions, so a hijacked tag has
# time to be caught. Our own org's actions skip the age rule, so a release in
# baskingspot/gh-actions reaches every repo at once.
[doc("Pin every Action to its newest release. Outside baskingspot, at least three days old. Needs GITHUB_TOKEN")]
[group("actions")]
update:
    pinact run --update --min-age 3 --exclude '^baskingspot/'
    pinact run --update --include '^baskingspot/'
