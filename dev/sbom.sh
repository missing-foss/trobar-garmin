#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 missing-foss
#
# SPDX-License-Identifier: GPL-3.0-or-later

# Writes the SBOM for one built asset, beside it, as ASSET.cdx.json
# (CycloneDX 1.7, the handbook's release convention):
#
#   dev/sbom.sh bin/fenix7.prg                       # release manifest
#   dev/sbom.sh Trobar-beta.iq manifest.beta.xml     # the beta's
#
# Run it in the shell that built the asset, right after monkeyc: the SDK
# version it records is the one `monkeyc --version` reports there, found the
# way the build finds it (dev/sdk-on-path.sh). No SBOM tool reads a Connect IQ
# project, so this one is written by hand. It lists:
#   - the app, at the manifest's version, with the asset's SHA-256;
#   - the Connect IQ SDK that compiled it, at its version.
# A barrel would be a third-party component too. None is used, so the first
# one declared stops this script until it lists barrels.
#
# It fails closed, writing nothing: no asset, no monkeyc, a version it can't
# read, or a barrel declared in any manifest or jungle file. Every value
# written is checked against a strict pattern first, so none needs escaping.
# Python is not used: the image of the forge's ciq lane has none.

set -euo pipefail

die() { echo "sbom: FAIL -- $*" >&2; exit 1; }

[ "$#" -ge 1 ] && [ "$#" -le 2 ] || { echo "usage: $0 ASSET [MANIFEST]" >&2; exit 2; }
asset=$1
manifest=${2:-manifest.xml}
root=$(cd "$(dirname "$0")/.." && pwd)

[ -f "$asset" ] || die "no such asset: $asset"
[ -f "$manifest" ] || die "no such manifest: $manifest"
name=$(basename -- "$asset")
[[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*\.(prg|iq)$ ]] || die "not a .prg or .iq file name: $name"

# Barrels: declared in a manifest (iq:barrels / iq:depends) or put on a
# jungle's barrelPath. Any of them, in any build file, stops the SBOM.
# grep exits 1 for no match, 2 when it can't read a file: only 0 and 1 pass.
rc=0
barrels=$(grep -l -E '<iq:(barrels|depends)\b|barrelPath' "$root"/manifest*.xml "$root"/*.jungle "$manifest") || rc=$?
[ "$rc" -le 1 ] || die "could not read the manifest and jungle files"
[ -z "$barrels" ] || die "a barrel is declared ($(echo $barrels | xargs -n1 basename | tr '\n' ' ')); list barrels in this script first"

# The tag spans several lines, so it's read joined into one. An empty result
# reaches the check below rather than ending the script silently.
version=$(tr '\n' ' ' < "$manifest" | grep -oE '<iq:application\b[^>]*' | grep -oE '\bversion="[^"]*"' | head -1 | sed 's/^version="//; s/"$//' || true)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "no X.Y.Z application version in $manifest: '$version'"

# The compiler the build used. MONKEYC overrides it, for the tests.
if [ -z "${MONKEYC:-}" ]; then
  . "$root/dev/sdk-on-path.sh"
  MONKEYC=$(command -v monkeyc) || die "monkeyc not found (no Connect IQ SDK on PATH or under ~/.Garmin)"
fi
sdk_out=$("$MONKEYC" --version 2>&1) || die "monkeyc --version failed: $sdk_out"
sdk=$(printf '%s\n' "$sdk_out" | sed -n 's/^Connect IQ Compiler version: \([0-9][0-9.]*\)[[:space:]]*$/\1/p' | head -1)
[[ "$sdk" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "can't read the SDK version from monkeyc --version: '$sdk_out'"

sha=$(sha256sum -- "$asset" | cut -d' ' -f1)
[[ "$sha" =~ ^[0-9a-f]{64}$ ]] || die "no SHA-256 for $asset"

out="$asset.cdx.json"
tmp=$(mktemp "$out.XXXXXX")
trap 'rm -f "$tmp"' EXIT
cat > "$tmp" <<JSON
{
  "bomFormat": "CycloneDX",
  "specVersion": "1.7",
  "version": 1,
  "metadata": {
    "component": {
      "type": "application",
      "bom-ref": "trobar-garmin",
      "name": "trobar-garmin",
      "version": "$version",
      "purl": "pkg:generic/trobar-garmin@$version",
      "licenses": [{"license": {"id": "GPL-3.0-or-later"}}],
      "hashes": [{"alg": "SHA-256", "content": "$sha"}],
      "properties": [{"name": "trobar:asset", "value": "$name"}]
    }
  },
  "components": [
    {
      "type": "framework",
      "bom-ref": "connectiq-sdk",
      "supplier": {"name": "Garmin"},
      "name": "connectiq-sdk",
      "version": "$sdk",
      "purl": "pkg:generic/garmin/connectiq-sdk@$sdk",
      "description": "Connect IQ SDK: the compiler that built the asset"
    }
  ],
  "dependencies": [
    {"ref": "trobar-garmin", "dependsOn": ["connectiq-sdk"]},
    {"ref": "connectiq-sdk", "dependsOn": []}
  ]
}
JSON
mv "$tmp" "$out"
trap - EXIT
echo "sbom: $out: trobar-garmin $version, Connect IQ SDK $sdk"
