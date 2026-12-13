#!/usr/bin/env bash
# Feed each fixture changelog to baskingspot-lint and assert the exact number
# of failures it reports, and the message the rule prints.
#
# The counts are the Zig tool's, one number per case: a rule that reports twice
# per problem is broken even though it still fails, and a count is what makes
# that visible.
#
# Usage: tests/run.sh [PATH-TO-baskingspot-lint]   (default: from PATH)

set -euo pipefail

lint=${1:-baskingspot-lint}
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

# The cases run from a temporary directory, so a path with a slash has to be
# absolute before the first cd.
case $lint in
*/*) lint=$(cd -- "$(dirname -- "$lint")" && pwd)/$(basename -- "$lint") ;;
esac

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cases=0
failed=0

report() {
	printf 'FAIL %s: %s\n' "$1" "$2"
	if [ -n "${3:-}" ]; then
		printf '%s\n' "$3" | sed 's/^/    /'
	fi
	failed=$((failed + 1))
}

# check FIXTURE COUNT [MESSAGE...]
check() {
	local fixture=$1 expected=$2
	shift 2
	cases=$((cases + 1))

	local dir="$work/$fixture"
	mkdir -p "$dir"
	cp "$here/$fixture.md" "$dir/CHANGELOG.md"

	local output status
	set +e
	output=$(cd "$dir" && "$lint" 2>&1)
	status=$?
	set -e

	local count
	count=$(printf '%s\n' "$output" | sed -n 's/^changelog: \([0-9][0-9]*\) structure failure(s)$/\1/p')
	count=${count:-0}
	if [ "$count" != "$expected" ]; then
		report "$fixture" "reported ${count:-no} failure(s), expected $expected" "$output"
		return
	fi
	if [ "$(printf '%s\n' "$output" | grep -c 'structure failure')" -ne "$([ "$expected" -gt 0 ] && echo 1 || echo 0)" ]; then
		report "$fixture" "printed the summary the wrong number of times" "$output"
		return
	fi

	local want=0
	[ "$expected" -gt 0 ] && want=1
	if [ "$status" -ne "$want" ]; then
		report "$fixture" "exited $status, expected $want" "$output"
		return
	fi
	if [ "$expected" -eq 0 ] && grep -q '^changelog:' <<<"$output"; then
		report "$fixture" "reported nothing expected but said:" "$output"
		return
	fi

	local pattern
	for pattern in "$@"; do
		if ! grep -Fq -- "$pattern" <<<"$output"; then
			report "$fixture" "no message matching '$pattern'" "$output"
			return
		fi
	done
}

check good 0
check glued 1 "'### Changed' does not own its line"
check tight 1 "'### Changed' needs a blank line before it"
check unknown 1 "'### Notes' is not one of the six sections" "the six are" "Added, Changed, Deprecated, Removed, Fixed, Security"
check duplicate 1 "'Added' appears twice in release 2"
check contradiction 1 "'dotenv.Entry' is changed, but it was added at line 5" "fold the change into it"
check file-name 0
check flag 0
check linker-symbol 0
check subject-segments 0
check subject-prefix 1 "'dotenv.Entry' is changed, but it was added at line 5"
check shipped-rename 0
check shipped-member 0
check apart 0
check released 0

# No CHANGELOG.md at all: the ast-grep rules still run, and nothing says
# "changelog".
cases=$((cases + 1))
dir="$work/no-changelog"
mkdir -p "$dir"
set +e
output=$(cd "$dir" && "$lint" 2>&1)
status=$?
set -e
if [ "$status" -ne 0 ]; then
	report "no-changelog" "exited $status, expected 0" "$output"
elif [ -n "$output" ]; then
	report "no-changelog" "said something, expected silence" "$output"
fi

if [ "$failed" -ne 0 ]; then
	printf 'baskingspot-lint --self-test: %d of %d case(s) wrong\n' "$failed" "$cases"
	exit 1
fi
printf 'baskingspot-lint --self-test: %d case(s) passed\n' "$cases"
