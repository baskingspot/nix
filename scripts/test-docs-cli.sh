#!/usr/bin/env bash
# Offline tests for `baskingspot-docs init`. It writes the docs configuration,
# stays idempotent, and refuses conflicts without changing the tree.

set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cli="${root}/modules/docs-cli.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT

fail() {
	echo "test-docs-cli: $*" >&2
	exit 1
}

fresh() {
	mktemp -d "${tmp}/case.XXXXXX"
}

run_init() {
	local dir=$1
	shift
	(cd "${dir}" && bash "${cli}" "$@")
}

expect_file() {
	local path=$1
	local expected=$2
	printf '%s' "${expected}" >"${tmp}/expected"
	cmp -s "${tmp}/expected" "${path}" || fail "${path} does not match the expected content"
}

# A fresh repo gets both files and the .gitignore line, and nothing else.
case_dir=$(fresh)
run_init "${case_dir}" init example || fail "init example failed"
[ -f "${case_dir}/wrangler.jsonc" ] || fail "wrangler.jsonc missing"
[ -f "${case_dir}/docs/config.toml" ] || fail "docs/config.toml missing"
grep -Fq "\"\$schema\": \"https://unpkg.com/wrangler/config-schema.json\"" "${case_dir}/wrangler.jsonc" ||
	fail "wrangler schema missing"
grep -Fq '"name": "baskingspot-dev-example"' "${case_dir}/wrangler.jsonc" ||
	fail "wrangler worker name missing"
grep -Eq '"compatibility_date": "[0-9]{4}-[0-9]{2}-[0-9]{2}"' "${case_dir}/wrangler.jsonc" ||
	fail "wrangler compatibility date missing"
grep -Fq '"directory": "./zig-out/site"' "${case_dir}/wrangler.jsonc" ||
	fail "wrangler assets directory missing"
grep -Fq 'baskingspot.dev/example/' "${case_dir}/wrangler.jsonc" ||
	fail "wrangler comment does not name the site"
grep -Fxq 'base_url = "https://baskingspot.dev/example"' "${case_dir}/docs/config.toml" ||
	fail "config base_url missing"
grep -Fxq 'theme = "baskingspot"' "${case_dir}/docs/config.toml" ||
	fail "config theme missing"
grep -Fxq 'title = "example"' "${case_dir}/docs/config.toml" ||
	fail "config title missing"
grep -Fxq 'repo = "baskingspot/example"' "${case_dir}/docs/config.toml" ||
	fail "config repo missing"
grep -Fxq 'docs/themes/' "${case_dir}/.gitignore" ||
	fail "docs/themes/ missing from .gitignore"
[ "$(grep -Fxc 'docs/themes/' "${case_dir}/.gitignore")" = 1 ] ||
	fail ".gitignore has duplicate docs/themes/ lines"
[ ! -e "${case_dir}/docs/themes" ] || fail "init created docs/themes"

# Strict flags and a custom TMPDIR clean the scratch directory and leave an
# inherited tmp variable alone.
strict_dir=$(fresh)
scratch="${tmp}/scratch-strict"
mkdir "${scratch}"
sentinel="${tmp}/sentinel"
mkdir "${sentinel}"
printf 'keep\n' >"${sentinel}/keep"
(
	cd "${strict_dir}"
	TMPDIR="${scratch}" env -u tmp bash -eu "${cli}" init strict
) || fail "init failed under bash -eu"
[ -f "${strict_dir}/wrangler.jsonc" ] || fail "strict init did not write wrangler.jsonc"
[ -z "$(find "${scratch}" -mindepth 1 -print -quit)" ] || fail "init leaked a temporary directory under bash -eu"

sentinel_dir=$(fresh)
scratch="${tmp}/scratch-sentinel"
mkdir "${scratch}"
(
	cd "${sentinel_dir}"
	TMPDIR="${scratch}" env tmp="${sentinel}" bash -eu "${cli}" init strict
) || fail "init failed with an inherited tmp variable"
[ -d "${sentinel}" ] || fail "init removed the inherited tmp directory"
expect_file "${sentinel}/keep" $'keep\n'
[ -z "$(find "${scratch}" -mindepth 1 -print -quit)" ] || fail "init leaked a temporary directory with inherited tmp"

# A failed init also removes its temporary directory under strict flags.
conflict_dir=$(fresh)
printf 'custom\n' >"${conflict_dir}/wrangler.jsonc"
scratch="${tmp}/scratch-conflict"
mkdir "${scratch}"
if (
	cd "${conflict_dir}"
	TMPDIR="${scratch}" env -u tmp bash -eu "${cli}" init example
) 2>/dev/null; then
	fail "init succeeded with a conflicting wrangler.jsonc under bash -eu"
fi
[ -z "$(find "${scratch}" -mindepth 1 -print -quit)" ] || fail "failed init leaked a temporary directory under bash -eu"

# The second run keeps the files and the .gitignore line unchanged.
cp "${case_dir}/wrangler.jsonc" "${tmp}/wrangler.before"
cp "${case_dir}/docs/config.toml" "${tmp}/config.before"
cp "${case_dir}/.gitignore" "${tmp}/gitignore.before"
run_init "${case_dir}" init example || fail "second init example failed"
cmp -s "${tmp}/wrangler.before" "${case_dir}/wrangler.jsonc" ||
	fail "second run changed wrangler.jsonc"
cmp -s "${tmp}/config.before" "${case_dir}/docs/config.toml" ||
	fail "second run changed docs/config.toml"
cmp -s "${tmp}/gitignore.before" "${case_dir}/.gitignore" ||
	fail "second run changed .gitignore"
[ "$(grep -Fxc 'docs/themes/' "${case_dir}/.gitignore")" = 1 ] ||
	fail "second run duplicated the .gitignore line"

# A generated wrangler.jsonc with an older compatibility date is still a no-op.
awk '{ gsub(/"compatibility_date": "[^"]*"/, "\"compatibility_date\": \"2000-01-01\"") } { print }' \
	"${case_dir}/wrangler.jsonc" >"${tmp}/old-date" &&
	mv "${tmp}/old-date" "${case_dir}/wrangler.jsonc"
cp "${case_dir}/wrangler.jsonc" "${tmp}/old-date.before"
run_init "${case_dir}" init example || fail "init with an older compatibility date failed"
cmp -s "${tmp}/old-date.before" "${case_dir}/wrangler.jsonc" ||
	fail "init changed an existing compatibility date"

# An existing .gitignore keeps its bytes and gets one newline before the line.
case_dir=$(fresh)
printf 'zig-out/\n.envrc.local' >"${case_dir}/.gitignore"
run_init "${case_dir}" init example-b2 || fail "init with existing .gitignore failed"
expect_file "${case_dir}/.gitignore" $'zig-out/\n.envrc.local\ndocs/themes/\n'
run_init "${case_dir}" init example-b2 || fail "idempotent init with existing .gitignore failed"
expect_file "${case_dir}/.gitignore" $'zig-out/\n.envrc.local\ndocs/themes/\n'
[ "$(grep -Fxc 'docs/themes/' "${case_dir}/.gitignore")" = 1 ] ||
	fail "existing .gitignore got duplicate lines"

# An existing .gitignore that already names docs/themes/ stays byte-identical.
case_dir=$(fresh)
printf 'zig-out/\ndocs/themes/\n' >"${case_dir}/.gitignore"
run_init "${case_dir}" init example-b2 || fail "init with docs/themes/ already present failed"
expect_file "${case_dir}/.gitignore" $'zig-out/\ndocs/themes/\n'

# A conflicting wrangler.jsonc is left alone and no other file is created.
case_dir=$(fresh)
printf '{\n  "name": "custom"\n}\n' >"${case_dir}/wrangler.jsonc"
if run_init "${case_dir}" init example 2>"${tmp}/conflict.err"; then
	fail "init overwrote a conflicting wrangler.jsonc"
fi
grep -q 'wrangler.jsonc' "${tmp}/conflict.err" || fail "conflict error does not name wrangler.jsonc"
expect_file "${case_dir}/wrangler.jsonc" $'{\n  "name": "custom"\n}\n'
[ ! -e "${case_dir}/docs" ] || fail "wrangler conflict created docs/"
[ ! -e "${case_dir}/.gitignore" ] || fail "wrangler conflict created .gitignore"

# A conflicting docs/config.toml is left alone and no other file is created.
case_dir=$(fresh)
mkdir -p "${case_dir}/docs"
printf 'base_url = "https://example.com"\n' >"${case_dir}/docs/config.toml"
if run_init "${case_dir}" init example 2>"${tmp}/conflict.err"; then
	fail "init overwrote a conflicting docs/config.toml"
fi
grep -q 'docs/config.toml' "${tmp}/conflict.err" || fail "conflict error does not name docs/config.toml"
expect_file "${case_dir}/docs/config.toml" $'base_url = "https://example.com"\n'
[ ! -e "${case_dir}/wrangler.jsonc" ] || fail "config conflict created wrangler.jsonc"
[ ! -e "${case_dir}/.gitignore" ] || fail "config conflict created .gitignore"

# A non-regular .gitignore is a conflict and nothing else is written.
case_dir=$(fresh)
mkdir "${case_dir}/.gitignore"
if run_init "${case_dir}" init example 2>"${tmp}/conflict.err"; then
	fail "init wrote through a .gitignore directory"
fi
grep -q '.gitignore' "${tmp}/conflict.err" || fail "conflict error does not name .gitignore"
[ -d "${case_dir}/.gitignore" ] || fail "init replaced the .gitignore directory"
[ ! -e "${case_dir}/wrangler.jsonc" ] || fail ".gitignore conflict created wrangler.jsonc"
[ ! -e "${case_dir}/docs" ] || fail ".gitignore conflict created docs/"

# A symlink target is a conflict, even when it points at a regular file.
case_dir=$(fresh)
printf 'target\n' >"${tmp}/link-target"
ln -s "${tmp}/link-target" "${case_dir}/wrangler.jsonc"
if run_init "${case_dir}" init example 2>"${tmp}/conflict.err"; then
	fail "init treated a wrangler.jsonc symlink as a regular file"
fi
[ -L "${case_dir}/wrangler.jsonc" ] || fail "init replaced the wrangler.jsonc symlink"
expect_file "${tmp}/link-target" $'target\n'
[ ! -e "${case_dir}/docs" ] || fail "symlink conflict created docs/"
[ ! -e "${case_dir}/.gitignore" ] || fail "symlink conflict created .gitignore"

# Malformed names and extra arguments fail with exit 2 and write nothing.
case_dir=$(fresh)
long_name=$(printf 'a%.0s' {1..48})
for name in Upper "has space" a/b ../escape -lead trail- "" under_score dot.name "${long_name}"; do
	if run_init "${case_dir}" init "${name}" 2>/dev/null; then
		fail "accepted invalid name: '${name}'"
	else
		status=$?
		[ "${status}" -eq 2 ] || fail "invalid name '${name}' exited ${status}, not 2"
	fi
done
if run_init "${case_dir}" init 2>/dev/null; then
	fail "accepted init without a name"
else
	status=$?
	[ "${status}" -eq 2 ] || fail "init without a name exited ${status}, not 2"
fi
if run_init "${case_dir}" init example extra 2>/dev/null; then
	fail "accepted init with two arguments"
else
	status=$?
	[ "${status}" -eq 2 ] || fail "init with two arguments exited ${status}, not 2"
fi
if run_init "${case_dir}" 2>/dev/null; then
	fail "accepted an empty command line"
else
	status=$?
	[ "${status}" -eq 2 ] || fail "empty command line exited ${status}, not 2"
fi
if run_init "${case_dir}" frobnicate example 2>/dev/null; then
	fail "accepted an unknown subcommand"
else
	status=$?
	[ "${status}" -eq 2 ] || fail "unknown subcommand exited ${status}, not 2"
fi
[ ! -e "${case_dir}/wrangler.jsonc" ] || fail "malformed input wrote wrangler.jsonc"
[ ! -e "${case_dir}/docs" ] || fail "malformed input wrote docs/"
[ ! -e "${case_dir}/.gitignore" ] || fail "malformed input wrote .gitignore"

# The maximum valid name still works.
case_dir=$(fresh)
max_name=$(printf 'a%.0s' {1..47})
run_init "${case_dir}" init "${max_name}" >/dev/null || fail "47-character name rejected"
grep -Fq "\"name\": \"baskingspot-dev-${max_name}\"" "${case_dir}/wrangler.jsonc" ||
	fail "47-character name not written to wrangler.jsonc"
