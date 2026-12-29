#!/usr/bin/env bash
# Regenerate pkgs/zig-toolchain/data from the publishers.
#
# Idempotent: a run with nothing new writes the same bytes, so the maintenance
# job sees no diff and makes no commit. The data is a set of URLs and hashes,
# and the toolchain verifies the Zig and ZLS signatures when it fetches, so a
# wrong hash here fails a build instead of poisoning one.
#
#   Zig       https://ziglang.org/download/index.json
#   ZLS       https://releases.zigtools.org/v1/zls/select-version
#   programs  the baskingspot GitHub releases, through SHA256SUMS

set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
data="${root}/pkgs/zig-toolchain/data"
# The publishers like to know who is pulling. A URL that already has a query
# takes `&source=`, and one that does not takes `?source=`.
origin="https://github.com/baskingspot/nix"
source_query() {
	case "$1" in
	*\?*) printf '%s&source=%s' "$1" "${origin}" ;;
	*) printf '%s?source=%s' "$1" "${origin}" ;;
	esac
}

# The oldest release line in the data. 0.16 is here because repos still
# import `zig."0.16"`; older lines are not carried.
oldest='[0, 16, 0]'

# The only systems the flake supports, and the publisher's name for each. The
# two differ, and this table is the only place that knows both.
platforms='
{
  "x86_64-linux":   { "zig": "x86_64-linux",  "zls": "x86_64-linux",  "program": "linux-x64" },
  "aarch64-linux":  { "zig": "aarch64-linux", "zls": "aarch64-linux", "program": "linux-arm64" },
  "aarch64-darwin": { "zig": "aarch64-macos", "zls": "aarch64-macos", "program": "macos-arm64" }
}
'

# Send the GitHub bearer token only to literal api.github.com requests.
# Authenticated requests do not follow redirects, so the token cannot cross a
# host boundary. Unauthenticated downloads keep following redirects.
get() {
	local url="$1"
	case "${url}" in
	https://api.github.com/*)
		if [ -n "${GITHUB_TOKEN:-}" ]; then
			curl -fsS --retry 3 --connect-timeout 20 \
				-H "Authorization: Bearer ${GITHUB_TOKEN}" "${url}"
			return
		fi
		;;
	esac
	curl -fsSL --retry 3 --connect-timeout 20 "${url}"
}

# index.json, reduced to the release lines we carry and the platforms we
# support. "master" is not a release and does not parse as one.
zig_releases() {
	jq -S --argjson oldest "${oldest}" --argjson platforms "${platforms}" '
        def semver: split(".") | map(tonumber);

        with_entries(
            select(.key | test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))
            | select(.key | semver >= $oldest)
        )
        | with_entries(
            .value as $release
            | .value = (
                { date: $release.date }
                + (
                    reduce ($platforms | to_entries[]) as $entry ({};
                        .[$entry.key] = {
                            tarball: $release[$entry.value.zig].tarball,
                            hash: $release[$entry.value.zig].shasum
                        }
                    )
                )
            )
        )
    '
}

# One ZLS release from the select-version answer. A platform the answer does
# not list is left out rather than written as null.
zls_release() {
	jq -S --argjson platforms "${platforms}" '
        . as $release
        | { date: $release.date }
        + (
            reduce ($platforms | to_entries[]) as $entry ({};
                if $release[$entry.value.zls] == null then .
                else .[$entry.key] = {
                    tarball: $release[$entry.value.zls].tarball,
                    hash: $release[$entry.value.zls].shasum
                }
                end
            )
        )
    '
}

main() {
	local version response zls_version
	local zls_releases='{}'
	local for_zig='{}'

	zig_releases < <(get "$(source_query "https://ziglang.org/download/index.json")") >"${data}/releases.json"

	# ZLS pairs with a Zig version, not with a line, and only its own oracle
	# knows the pairing for a development build. Ask for each release we
	# carry, and union the answers.
	while IFS= read -r version; do
		if ! response=$(get "$(source_query "https://releases.zigtools.org/v1/zls/select-version?zig_version=${version}&compatibility=only-runtime")" 2>/dev/null); then
			echo "zls: no answer for Zig ${version}" >&2
			continue
		fi
		if jq -e '.code' <<<"${response}" >/dev/null 2>&1; then
			echo "zls: no release for Zig ${version} ($(jq -r '.code' <<<"${response}"))" >&2
			continue
		fi

		zls_version=$(jq -r '.version' <<<"${response}")
		zls_releases=$(jq -S --arg v "${zls_version}" --argjson r "$(zls_release <<<"${response}")" \
			'. + {($v): $r}' <<<"${zls_releases}")
		for_zig=$(jq -S --arg v "${version}" --arg z "${zls_version}" \
			'. + {($v): $z}' <<<"${for_zig}")
	done < <(jq -r 'keys[]' "${data}/releases.json")

	jq -n -S --argjson releases "${zls_releases}" --argjson forZig "${for_zig}" \
		'{ releases: $releases, forZig: $forZig }' >"${data}/zls.json"

	# The org's programs. Their assets are named for the platform and
	# SHA256SUMS is the table.
	local name tag sums asset hash tarball table programs='{}'
	local system

	for name in ziglint zigdoc; do
		tag=$(get "https://api.github.com/repos/baskingspot/${name}/releases/latest" | jq -r '.tag_name')
		sums=$(get "https://github.com/baskingspot/${name}/releases/download/${tag}/SHA256SUMS")
		table='{}'

		for system in x86_64-linux aarch64-linux aarch64-darwin; do
			asset="${name}-${tag}-$(jq -r --arg s "${system}" '.[$s].program' <<<"${platforms}").tar.gz"
			hash=$(awk -v file="${asset}" '$2 == file { print $1 }' <<<"${sums}")
			if [ -z "${hash}" ]; then
				echo "${name}: no ${asset} in ${tag}" >&2
				continue
			fi
			tarball="https://github.com/baskingspot/${name}/releases/download/${tag}/${asset}"
			table=$(jq -S --arg s "${system}" --arg t "${tarball}" --arg h "${hash}" \
				'. + {($s): {tarball: $t, hash: $h}}' <<<"${table}")
		done

		programs=$(jq -S --arg n "${name}" --arg v "${tag#v}" --argjson t "${table}" \
			'. + {($n): ($t + {version: $v})}' <<<"${programs}")
	done

	jq -S . <<<"${programs}" >"${data}/programs.json"

	echo "zig-toolchain: $(jq -r 'keys | length' "${data}/releases.json") releases, $(jq -r '.releases | keys | length' "${data}/zls.json") zls releases, $(jq -r 'keys | length' "${data}/programs.json") programs"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
	main "$@"
fi
