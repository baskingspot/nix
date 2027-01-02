# shellcheck shell=bash
# baskingspot-docs: configure, build, and serve a docs site on the baskingspot theme.
#
#   baskingspot-docs init NAME    write wrangler.jsonc, docs/config.toml, and the .gitignore line
#   baskingspot-docs build SLUG   build docs/ into zig-out/site/SLUG/
#   baskingspot-docs serve SLUG   serve docs/ with live reload
#
# The site is served at https://baskingspot.dev/SLUG/, so it is built for that
# prefix. BASKINGSPOT_DOCS_THEME names the theme directory, and the devshell
# sets it. BASKINGSPOT_DOCS_ROOT (default docs) and BASKINGSPOT_DOCS_OUT
# (default zig-out/site) move the input and the output.

usage() {
	echo "usage: baskingspot-docs init NAME" >&2
	echo "       baskingspot-docs build|serve SLUG" >&2
	exit 2
}

# NAME is a repository name, a URL path segment, and the suffix of the Worker
# name baskingspot-dev-NAME. Cloudflare caps the Worker name at 63 characters,
# and the prefix is 16, so NAME is at most 47.
validate_name() {
	local name=$1
	case $name in
	'' | *[!abcdefghijklmnopqrstuvwxyz0123456789-]* | -* | *-) return 1 ;;
	esac
	[ "${#name}" -le 47 ]
}

# init NAME writes the files every docs repo shares. It validates everything
# before it writes, keeps identical files so a second run is a no-op, and
# refuses to replace a file that differs.
init() {
	local name=$1
	if ! validate_name "$name"; then
		echo "baskingspot-docs: invalid name '$name'; use lowercase letters, digits, and hyphens, at most 47 characters, with no leading or trailing hyphen" >&2
		exit 2
	fi
	(
		scratch=$(mktemp -d) || {
			echo "baskingspot-docs: cannot create a temporary directory" >&2
			exit 1
		}
		trap 'rm -rf -- "$scratch"' EXIT

		today=$(date +%F)

		cat >"$scratch/wrangler.jsonc" <<EOF
{
  // Schema lives on unpkg because this repo has no node_modules.
  "\$schema": "https://unpkg.com/wrangler/config-schema.json",
  "name": "baskingspot-dev-$name",
  // Set to the date of the last deploy-relevant config change.
  "compatibility_date": "$today",
  // Pure static site: no worker script, so no \`main\` and no \`binding\`.
  // Asset requests are free and served from cache without any invocation.
  "assets": {
    // The guide and the API reference under /$name/ (see justfile \`doc\`).
    // The router in baskingspot/site forwards /$name/... without stripping
    // the prefix, so the Worker sees the paths as built.
    "directory": "./zig-out/site",
    // Plain 404 for unknown paths (not an SPA, no 404.html).
    "not_found_handling": "none",
    "html_handling": "auto-trailing-slash",
  },
  // Deployed by CI after the Terraform in baskingspot/site creates this
  // Worker and attaches baskingspot.dev/$name/ to it. No routes here: the
  // router owns the domain and forwards the prefix, and the deploy token is
  // scoped to this Worker only. Keep the workers.dev subdomain and the
  // preview URLs off so the site has a single canonical origin.
  "workers_dev": false,
  "preview_urls": false,
}
EOF

		cat >"$scratch/config.toml" <<EOF
# The $name guide, served at baskingspot.dev/$name/. The theme and the site
# build come from baskingspot-docs; the router in baskingspot/site serves
# /$name/...
base_url = "https://baskingspot.dev/$name"
theme = "baskingspot"
title = "$name"
description = ""

generate_feeds = false
build_search_index = false

[markdown]
insert_anchor_links = "heading"

[markdown.highlighting]
# An unknown fence language is a build error, not an unhighlighted block.
error_on_missing_language = true
light_theme = "github-light"
dark_theme = "github-dark"

[extra]
repo = "baskingspot/$name"
api = true
EOF

		conflict=0
		for target in wrangler.jsonc docs/config.toml; do
			case $target in
			wrangler.jsonc) expected=$scratch/wrangler.jsonc ;;
			*) expected=$scratch/config.toml ;;
			esac
			if [ -L "$target" ] || { [ -e "$target" ] && [ ! -f "$target" ]; }; then
				echo "baskingspot-docs: $target exists and is not a regular file" >&2
				conflict=1
			elif [ -e "$target" ]; then
				# The wrangler file carries the creation date. Ignore that value
				# when comparing, so a run on another day stays a no-op.
				if [ "$target" = wrangler.jsonc ]; then
					awk '{ gsub(/"compatibility_date": "[^"]*"/, "\"compatibility_date\": \"DATE\"") } { print }' "$expected" >"$scratch/expected.normalized"
					awk '{ gsub(/"compatibility_date": "[^"]*"/, "\"compatibility_date\": \"DATE\"") } { print }' "$target" >"$scratch/existing.normalized"
					if ! cmp -s "$scratch/expected.normalized" "$scratch/existing.normalized"; then
						echo "baskingspot-docs: $target already exists and differs; refusing to overwrite" >&2
						conflict=1
					fi
				elif ! cmp -s "$expected" "$target"; then
					echo "baskingspot-docs: $target already exists and differs; refusing to overwrite" >&2
					conflict=1
				fi
			fi
		done
		if [ -L docs ] || { [ -e docs ] && [ ! -d docs ]; }; then
			echo "baskingspot-docs: docs exists and is not a directory" >&2
			conflict=1
		fi
		if [ -L .gitignore ] || { [ -e .gitignore ] && [ ! -f .gitignore ]; }; then
			echo "baskingspot-docs: .gitignore exists and is not a regular file" >&2
			conflict=1
		fi
		[ "$conflict" -eq 0 ] || exit 1

		if [ ! -e wrangler.jsonc ]; then
			cp "$scratch/wrangler.jsonc" wrangler.jsonc
		fi
		if [ ! -e docs/config.toml ]; then
			mkdir -p docs
			cp "$scratch/config.toml" docs/config.toml
		fi
		if [ -e .gitignore ]; then
			if ! grep -qxF 'docs/themes/' .gitignore; then
				if [ -s .gitignore ] && [ "$(tail -c 1 .gitignore | wc -l)" -eq 0 ]; then
					printf '\n' >>.gitignore
				fi
				printf 'docs/themes/\n' >>.gitignore
			fi
		else
			printf 'docs/themes/\n' >.gitignore
		fi
	)
}

# The markdown twin of a page: Zola's TOML frontmatter becomes an H1, and the
# body follows. Pages are written as markdown and built into HTML, so the twin
# is the source, not a conversion of the page. `load_data` is expanded, because
# the code it pulls in is most of what an example reader is after. A Tera raw
# block is an escape, not a shortcode: the two tag lines come out here, so the
# reader gets the sample and not Zola's syntax. That also makes the H1 inside
# the block the page's H1, instead of a second one after the title.
twin() {
	awk -v root="$root" '
		FNR == 1 && $0 == "+++" { front = 1; next }
		front && $0 == "+++" { front = 0; next }
		front {
			if ($0 ~ /^[ \t]*title[ \t]*=/) {
				title = $0
				sub(/^[ \t]*title[ \t]*=[ \t]*/, "", title)
				sub(/[ \t]+#.*$/, "", title)
				gsub(/^"|"$/, "", title)
			}
			next
		}
		$0 ~ /^[ \t]*\{%[ \t]*raw[ \t]*%\}[ \t]*$/ { next }
		$0 ~ /^[ \t]*\{%[ \t]*endraw[ \t]*%\}[ \t]*$/ { next }
		{
			if (!started) {
				if ($0 == "") next
				started = 1
				if (title != "" && $0 !~ /^# /) printf "# %s\n\n", title
			}
			if ($0 ~ /^[ \t]*\{\{[ \t]*load_data\(path="/) {
				file = $0
				sub(/^[ \t]*\{\{[ \t]*load_data\(path="/, "", file)
				sub(/".*$/, "", file)
				found = 0
				while ((getline line < (root "/" file)) > 0) {
					print line
					found = 1
				}
				close(root "/" file)
				if (!found) {
					printf "warning: %s cannot be read\n", root "/" file > "/dev/stderr"
					print
				}
				next
			}
			print
		}
		END {
			if (!started && title != "") printf "# %s\n", title
		}
	' "$1"
}

# The repository's CHANGELOG.md is one file, and the site shows it as a page.
# Zola reads only its content root, so the file is copied in for the build and
# removed after; a failed build leaves it behind, and the trap clears it.
changelog() {
	src=$(dirname "$root")/CHANGELOG.md
	[ -f "$src" ] || return 0
	dst=$root/content/changelog.md
	{
		printf '+++\ntitle = "Changelog"\ntemplate = "page.html"\n+++\n\n# Changelog\n\n'
		awk '
			function flush() {
				if (in_unreleased && buffer ~ /[^[:space:]]/) {
					print "## Unreleased"
					printf "%s", buffer
				}
				in_unreleased = 0
				buffer = ""
			}
			/^## \[/ {
				flush()
				started = 1
				if ($0 ~ /^## \[Unreleased\]/) { in_unreleased = 1; next }
				if (match($0, /^## \[[0-9]+\.[0-9]+\.[0-9]+\]/)) {
					version = substr($0, 5, RLENGTH - 5)
					printf "## %s%s\n", version, substr($0, RLENGTH + 1)
					versions++
					next
				}
			}
			{ if (!started) next; if (in_unreleased) buffer = buffer $0 "\n"; else print }
			END { flush(); if (versions == 0) print "No releases yet." }
		' "$src"
	} >"$dst"
	trap 'rm -f "$dst"' EXIT
}

# The text a shortcode check should look at: everything outside a whole-line
# Tera raw block. The twin keeps the block's contents, because they are literal
# markdown, but a `{{` inside one is not a shortcode and must not warn. Only a
# whole-line tag opens a block here, matching what twin drops; an inline tag is
# left in place and keeps its warning, because the twin cannot render it.
strip_raw_blocks() {
	awk '
		/^[ \t]*\{%[ \t]*raw[ \t]*%\}[ \t]*$/ { block = 1; next }
		/^[ \t]*\{%[ \t]*endraw[ \t]*%\}[ \t]*$/ { block = 0; next }
		!block
	' "$1"
}

# Zola builds HTML only, so every page is copied to the path of its URL with
# index.md in place of index.html. The router serves that file when a request
# asks for markdown. A shortcode is not expanded in a copy, so it is a warning
# rather than a silent lie in the twin. A raw block is not a shortcode: the twin
# drops its tags, so its contents do not count here.
twins() {
	src_root=$root/content
	[ -d "$src_root" ] || return 0
	find "$src_root" -type f -name '*.md' | sort | while IFS= read -r src; do
		rel=${src#"$src_root"/}
		case $rel in
		*_index.md) rel_out=${rel%_index.md}index.md ;;
		*) rel_out=${rel%.md}/index.md ;;
		esac
		dst=$out/$rel_out
		mkdir -p "$(dirname "$dst")"
		twin "$src" >"$dst"
		if strip_raw_blocks "$src" | grep -v 'load_data' | grep -q '{{'; then
			echo "warning: $src uses a shortcode, which the markdown twin cannot render" >&2
		fi
	done
}

# One string from config.toml: a top-level key, or a key in a named table.
config_value() {
	awk -v key="$1" -v section="${2:-}" '
		/^[ \t]*\[/ {
			current = $0
			sub(/^[ \t]*\[/, "", current)
			sub(/\].*$/, "", current)
			gsub(/[ \t]/, "", current)
			next
		}
		current == section && $0 ~ "^[ \t]*" key "[ \t]*=" {
			value = $0
			sub("^[ \t]*" key "[ \t]*=[ \t]*", "", value)
			sub(/[ \t]+#.*$/, "", value)
			gsub(/^"|"$/, "", value)
			gsub(/^'\''|'\''$/, "", value)
			print value
			exit
		}
	' "$root/config.toml"
}

# The title of a page, from its TOML frontmatter.
frontmatter_value() {
	awk -v key="$2" '
		FNR == 1 && $0 == "+++" { front = 1; next }
		front && $0 == "+++" { exit }
		front && $0 ~ "^[ \t]*" key "[ \t]*=" {
			value = $0
			sub("^[ \t]*" key "[ \t]*=[ \t]*", "", value)
			sub(/[ \t]+#.*$/, "", value)
			gsub(/^"|"$/, "", value)
			gsub(/^'\''|'\''$/, "", value)
			print value
			exit
		}
	' "$1"
}

# The site's llms.txt, in the same shape as the root file: an H1, a summary
# blockquote, the markdown twin prose, and one H2 list per kind of page. The
# quickstart, guide and API page come first when the site has them; every other page
# follows in path order. The router serves this at /SLUG/llms.txt.
llms() {
	name=$(config_value title)
	description=$(config_value description)
	repo=$(config_value repo extra)
	origin="https://baskingspot.dev/$slug"
	{
		printf '# %s\n\n' "$name"
		if [ -n "$description" ]; then
			printf '> %s\n\n' "$description"
		fi
		printf 'Every page here is written as markdown and built into HTML, so the markdown\n'
		printf 'is the source rather than a conversion of the page. Each page has a markdown\n'
		printf "copy at the same path with \`index.md\` in place of the trailing slash:\n"
		printf "\`/%s/\` is \`/%s/index.md\`. Ask for any page with \`Accept: text/markdown\`\n" "$slug" "$slug"
		printf 'and this site sends the copy instead of the HTML.\n\n'
		if [ -f "$root/content/guide/_index.md" ]; then
			printf '## Quickstart\n\n- [Quickstart](%s/)\n\n' "$origin"
			printf '## Guide\n\n- [Guide](%s/guide/)\n\n' "$origin"
		elif [ -f "$root/content/_index.md" ]; then
			guide=$(frontmatter_value "$root/content/_index.md" title)
			printf '## Guide\n\n- [%s](%s/)\n\n' "${guide:-$name}" "$origin"
		fi
		if [ -f "$root/content/api.md" ]; then
			api=$(frontmatter_value "$root/content/api.md" title)
			printf '## API reference\n\n- [%s](%s/api/)\n\n' "${api:-API reference}" "$origin"
		fi
		pages=$(
			find "$root/content" -type f -name '*.md' | LC_ALL=C sort | while IFS= read -r src; do
				rel=${src#"$root/content"/}
				case $rel in
				_index.md | guide/_index.md | api.md) continue ;;
				esac
				case $rel in
				*/_index.md) path=${rel%_index.md} ;;
				*) path=${rel%.md}/ ;;
				esac
				page=$(frontmatter_value "$src" title)
				printf '%s\n' "- [${page:-${path%/}}]($origin/$path)"
			done
		)
		if [ -n "$pages" ]; then
			printf '## Pages\n\n%s\n\n' "$pages"
		fi
		if [ -n "$repo" ]; then
			printf '## Optional\n\n- [%s on GitHub](https://github.com/%s): the source.\n' "$name" "$repo"
		fi
	} >"$out/llms.txt"
}

case ${1:-} in
init)
	[ "$#" -eq 2 ] || usage
	init "$2"
	exit "$?"
	;;
build | serve)
	[ "$#" -eq 2 ] || usage
	;;
*)
	usage
	;;
esac

command=$1
slug=$2
root=${BASKINGSPOT_DOCS_ROOT:-docs}
out=${BASKINGSPOT_DOCS_OUT:-zig-out/site}/$slug

# Zola finds a theme in <root>/themes/<name>. The link is a build product, so
# a repo ignores docs/themes/.
mkdir -p "$root/themes"
ln -sfn "$BASKINGSPOT_DOCS_THEME" "$root/themes/baskingspot"

case $command in
build)
	changelog
	zola --root "$root" build --base-url "https://baskingspot.dev/$slug" --output-dir "$out" --force
	twins
	llms
	# A page that links to /style.css works at the domain root and breaks under
	# /SLUG/. Zola's own links honor base_url, so a hit here is a hand-written
	# root-absolute path.
	if hits=$(grep -rEo --include='*.html' '(href|src|srcset)="/[^/"][^"]*"' "$out"); then
		echo "root-absolute links break under /$slug/. Use relative links:" >&2
		echo "$hits" >&2
		exit 1
	fi
	;;
serve)
	zola --root "$root" serve
	;;
*)
	usage
	;;
esac
