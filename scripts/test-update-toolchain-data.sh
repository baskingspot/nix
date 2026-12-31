#!/usr/bin/env bash
# Offline regression test for scripts/update-toolchain-data.sh. A fake curl
# records every request; the GitHub bearer token is a dummy sentinel.

set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "${tmp}/scripts" "${tmp}/pkgs/zig-toolchain/data" "${tmp}/bin"
cp "${root}/scripts/update-toolchain-data.sh" "${tmp}/scripts/"

cat >"${tmp}/bin/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
log="${FAKE_CURL_LOG:?}"
url=""
auth=""
follow=no
headers=()
args=("$@")
i=0
while [ "${i}" -lt "${#args[@]}" ]; do
	case "${args[${i}]}" in
	-H)
		i=$((i + 1))
		headers+=("${args[${i}]}")
		;;
	-L | --location | --location-trusted)
		follow=yes
		;;
	--retry | --connect-timeout)
		i=$((i + 1))
		;;
	-*)
		case "${args[${i}]}" in
		*L*) follow=yes ;;
		esac
		;;
	*)
		url="${args[${i}]}"
		;;
	esac
	i=$((i + 1))
done
for header in "${headers[@]}"; do
	case "${header}" in
	"Authorization: Bearer "*) auth="${header#Authorization: }" ;;
	esac
done
printf '%s\t%s\t%s\n' "${url}" "${auth}" "${follow}" >>"${log}"
if [ -n "${auth}" ] && [[ "${url}" != https://api.github.com/* ]]; then
	echo "fake curl: bearer sent to ${url}" >&2
	exit 99
fi
if [ -n "${auth}" ] && [ "${follow}" = yes ]; then
	echo "fake curl: bearer follows redirects for ${url}" >&2
	exit 99
fi
case "${url}" in
https://ziglang.org/download/index.json*)
	cat <<'JSON'
{
  "master": {"date": "2026-12-28"},
  "0.17.1": {
    "date": "2026-12-01",
    "x86_64-linux": {"tarball": "https://ziglang.org/zig-0.17.1-x86_64-linux.tar.xz", "shasum": "zzz-0171-x64"},
    "aarch64-linux": {"tarball": "https://ziglang.org/zig-0.17.1-aarch64-linux.tar.xz", "shasum": "zzz-0171-arm"},
    "aarch64-macos": {"tarball": "https://ziglang.org/zig-0.17.1-aarch64-macos.tar.xz", "shasum": "zzz-0171-mac"}
  },
  "0.16.0": {
    "date": "2026-01-01",
    "x86_64-linux": {"tarball": "https://ziglang.org/zig-0.16.0-x86_64-linux.tar.xz", "shasum": "zzz-0160-x64"},
    "aarch64-linux": {"tarball": "https://ziglang.org/zig-0.16.0-aarch64-linux.tar.xz", "shasum": "zzz-0160-arm"},
    "aarch64-macos": {"tarball": "https://ziglang.org/zig-0.16.0-aarch64-macos.tar.xz", "shasum": "zzz-0160-mac"}
  }
}
JSON
	;;
https://releases.zigtools.org/v1/zls/select-version*)
	cat <<'JSON'
{
  "version": "0.15.0",
  "date": "2026-12-01",
  "x86_64-linux": {"tarball": "https://zigtools.org/zls-0.15.0-x86_64-linux.tar.xz", "shasum": "zls-x64"},
  "aarch64-linux": {"tarball": "https://zigtools.org/zls-0.15.0-aarch64-linux.tar.xz", "shasum": "zls-arm"},
  "aarch64-macos": {"tarball": "https://zigtools.org/zls-0.15.0-aarch64-macos.tar.xz", "shasum": "zls-mac"}
}
JSON
	;;
https://api.github.com/repos/baskingspot/ziglint/releases/latest)
	echo '{"tag_name": "v1.2.3"}'
	;;
https://api.github.com/repos/baskingspot/zigdoc/releases/latest)
	echo '{"tag_name": "v0.4.5"}'
	;;
https://github.com/baskingspot/*/releases/download/*/SHA256SUMS)
	rest="${url#https://github.com/baskingspot/}"
	name="${rest%%/*}"
	rest="${rest#*/releases/download/}"
	tag="${rest%%/*}"
	for platform in linux-x64 linux-arm64 macos-arm64; do
		if [[ ${SKIP_PLATFORM:-} == "$platform" ]]; then continue; fi
		printf '%064d  %s-%s-%s.tar.gz\n' 1 "${name}" "${tag}" "${platform}"
	done
	;;
https://api.github.com.example.invalid/* | http://api.github.com/* | https://api.github.com@evil.invalid/*)
	echo '{}'
	;;
*)
	echo "fake curl: unexpected URL ${url}" >&2
	exit 98
	;;
esac
EOF
chmod +x "${tmp}/bin/curl"

export PATH="${tmp}/bin:${PATH}"
export FAKE_CURL_LOG="${tmp}/curl.log"
sentinel="dummy-sentinel-never-real"

: >"${FAKE_CURL_LOG}"
GITHUB_TOKEN="${sentinel}" bash "${tmp}/scripts/update-toolchain-data.sh" \
	>"${tmp}/out.log" 2>"${tmp}/err.log"
awk -F '\t' -v token="${sentinel}" '
	$1 ~ /^https:\/\/api\.github\.com\// {
		if ($2 != "Bearer " token) {
			print "api request missing token: " $1
			bad = 1
		}
		if ($3 != "no") {
			print "api request followed redirects: " $1
			bad = 1
		}
		api++
		next
	}
	{
		if ($2 != "") {
			print "auth sent to non-api URL: " $1 " (" $2 ")"
			bad = 1
		}
		if ($3 != "yes") {
			print "download does not follow redirects: " $1
			bad = 1
		}
		downloads++
	}
	END {
		if (api != 2 || downloads != 5) {
			print "unexpected request counts: api=" api " downloads=" downloads
			bad = 1
		}
		exit bad
	}
' "${FAKE_CURL_LOG}"
if grep -RF -- "${sentinel}" "${tmp}/pkgs/zig-toolchain/data" >/dev/null; then
	echo "sentinel written to generated data" >&2
	exit 1
fi
jq -e '.ziglint.version == "1.2.3" and .zigdoc.version == "0.4.5"' \
	"${tmp}/pkgs/zig-toolchain/data/programs.json" >/dev/null
jq -e '.releases["0.15.0"].date == "2026-12-01" and .forZig["0.17.1"] == "0.15.0"' \
	"${tmp}/pkgs/zig-toolchain/data/zls.json" >/dev/null

: >"${FAKE_CURL_LOG}"
env -u GITHUB_TOKEN bash "${tmp}/scripts/update-toolchain-data.sh" \
	>"${tmp}/out2.log" 2>"${tmp}/err2.log"
awk -F '\t' '
	{
		if ($2 != "") {
			print "auth sent without token: " $1 " (" $2 ")"
			bad = 1
		}
		if ($3 != "yes") {
			print "unauthenticated request does not follow redirects: " $1
			bad = 1
		}
	}
	END { exit bad }
' "${FAKE_CURL_LOG}"

: >"${FAKE_CURL_LOG}"
GITHUB_TOKEN="${sentinel}" bash -c '
	set -euo pipefail
	source "$1/scripts/update-toolchain-data.sh"
	get "https://api.github.com.example.invalid/repos/x" >/dev/null
	get "http://api.github.com/repos/x" >/dev/null
	get "https://api.github.com@evil.invalid/x" >/dev/null
	get "https://api.github.com/repos/baskingspot/ziglint/releases/latest" >/dev/null
' bash "${tmp}"
awk -F '\t' -v token="${sentinel}" '
	$1 ~ /^https:\/\/api\.github\.com\// {
		if ($2 != "Bearer " token) {
			print "real api missing token: " $1
			bad = 1
		}
		if ($3 != "no") {
			print "real api followed redirects: " $1
			bad = 1
		}
		next
	}
	{
		if ($2 != "") {
			print "lookalike got auth: " $1 " (" $2 ")"
			bad = 1
		}
		if ($3 != "yes") {
			print "lookalike lost redirects: " $1
			bad = 1
		}
	}
	END { exit bad }
' "${FAKE_CURL_LOG}"

programs="${tmp}/pkgs/zig-toolchain/data/programs.json"
update="${tmp}/scripts/update-toolchain-data.sh"
cp "$programs" "$tmp/expected"
jq '.ziglint.version = "1.2.2"' "$tmp/expected" >"$programs"
: >"$FAKE_CURL_LOG"
bash "$update" ziglint v1.2.3
cmp "$tmp/expected" "$programs"
[[ $(wc -l <"$FAKE_CURL_LOG") == 2 ]]
if bash "$update" ziglint v1.2.2; then exit 1; fi
if SKIP_PLATFORM=macos-arm64 bash "$update" ziglint v1.2.3; then exit 1; fi
cmp "$tmp/expected" "$programs"
jq '.ziglint.version = "1.3.0"' "$tmp/expected" >"$programs"
if bash "$update" ziglint v1.2.3; then exit 1; fi
jq -e '.ziglint.version == "1.3.0"' "$programs" >/dev/null

echo "update-toolchain-data: offline fake curl regression passed"
