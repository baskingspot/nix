# One download, as a fixed-output derivation.
#
# The hash is the identity; the signature is what makes the hash trustworthy.
# A mirror can serve other bytes, and a bad commit upstream of us can pin
# them, but neither can sign the wrong file with the publisher's key. When
# there is no key to check, the hash alone is the claim.
{
  lib,
  stdenvNoCC,
  cacert,
  curl,
  minisign,
}:
{
  # The name the store path carries, usually the upstream file name.
  name,
  # Tried in order. The org's mirror first, the publisher second.
  urls,
  hash,
  # The publisher's minisign key, or null. The signature is looked for beside
  # the file, as `<url>.minisig`.
  pubkey ? null,
}:
stdenvNoCC.mkDerivation {
  inherit name hash;

  urlList = builtins.concatStringsSep " " urls;
  # A null attribute is dropped from the environment, and `set -u` would then
  # trip over it, so the empty string is the "no key" value.
  pubkey = if pubkey == null then "" else pubkey;

  # The sandbox has no system certificate store, so curl is told where the
  # one this derivation depends on lives.
  CURL_CA_BUNDLE = "${cacert}/etc/ssl/certs/ca-bundle.crt";

  nativeBuildInputs = [ curl ] ++ lib.optional (pubkey != null) minisign;

  buildCommand = ''
    set -eu

    verified=

    for url in $urlList; do
      if ! curl -fsSL --retry 3 --connect-timeout 20 "$url" -o "$TMPDIR/file"; then
        echo "fetch: $url did not answer" >&2
        continue
      fi

      if [ -n "$pubkey" ]; then
        if ! curl -fsSL --retry 3 --connect-timeout 20 "$url.minisig" -o "$TMPDIR/file.minisig"; then
          echo "fetch: $url.minisig did not answer" >&2
          continue
        fi
        if ! minisign -V -P "$pubkey" -x "$TMPDIR/file.minisig" -m "$TMPDIR/file" > "$TMPDIR/comment" 2>&1; then
          echo "fetch: $url is not signed by the expected key" >&2
          continue
        fi
        # The trusted comment names the file, so a mirror cannot answer with a
        # different build signed by the same key.
        if ! grep -qF "file:$(basename "$url")" "$TMPDIR/comment"; then
          echo "fetch: $url signed a different file" >&2
          continue
        fi
      fi

      mv "$TMPDIR/file" "$out"
      verified=1
      break
    done

    if [ -z "$verified" ]; then
      echo "fetch: no source produced $name" >&2
      exit 1
    fi
  '';

  outputHash = hash;
  outputHashAlgo = "sha256";
  outputHashMode = "flat";
  preferLocalBuild = true;
}
