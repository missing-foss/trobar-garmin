#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 missing-foss
#
# SPDX-License-Identifier: GPL-3.0-or-later

# Self-test for dev/sbom.sh. It runs on a copy of this repository's
# manifests and jungle files in a temporary directory, with a fake monkeyc,
# so no SDK is needed: python3 reads the JSON back. Exit 0 when every case
# holds; each failure is named.

set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0
skipped=0
fail() { echo "FAIL: $1"; failures=$((failures + 1)); }

# A fresh copy of the build files for each case, so a planted barrel or a
# bad manifest never leaks into the next one.
fresh() {
  rm -rf "$tmp/repo"
  mkdir -p "$tmp/repo/dev" "$tmp/repo/bin"
  cp "$here/sbom.sh" "$here/sdk-on-path.sh" "$tmp/repo/dev/"
  cp "$here"/../manifest*.xml "$here"/../*.jungle "$tmp/repo/"
  head -c 4096 /dev/urandom > "$tmp/repo/bin/fenix7.prg"
}
cat > "$tmp/monkeyc" <<'EOF'
#!/bin/sh
printf '%s\n' "${FAKE_OUT-Connect IQ Compiler version: 9.2.0}"
exit "${FAKE_RC:-0}"
EOF
chmod +x "$tmp/monkeyc"
export MONKEYC="$tmp/monkeyc"

# run [ASSET [MANIFEST]]: dev/sbom.sh from inside the copy.
run() { (cd "$tmp/repo" && dev/sbom.sh "${@:-bin/fenix7.prg}") > "$tmp/out" 2>&1; }

# A case that must fail: non-zero, its reason printed, and no SBOM left.
refused() {
  local label=$1 reason=$2; shift 2
  if run "$@"; then fail "$label: exited 0"; fi
  grep -q -- "$reason" "$tmp/out" || fail "$label: no '$reason' in: $(cat "$tmp/out")"
  if ls "$tmp/repo/bin/"*.cdx.json* >/dev/null 2>&1; then fail "$label: an SBOM was left behind"; fi
}

# The SBOM, read back: every field this script sets.
check() {
  python3 - "$1" "$2" "$3" "$4" <<'EOF'
import json, sys
path, version, sdk, sha = sys.argv[1:]
d = json.load(open(path))
app = d["metadata"]["component"]
got = {
    "format": (d["bomFormat"], d["specVersion"]),
    "app": (app["name"], app["version"], app["licenses"][0]["license"]["id"]),
    "hash": [(h["alg"], h["content"]) for h in app["hashes"]],
    "asset": app["properties"],
    "components": [(c["name"], c["version"], c["supplier"]["name"]) for c in d["components"]],
    "deps": d["dependencies"],
}
want = {
    "format": ("CycloneDX", "1.7"),
    "app": ("trobar-garmin", version, "GPL-3.0-or-later"),
    "hash": [("SHA-256", sha)],
    "asset": [{"name": "trobar:asset", "value": path.rsplit("/", 1)[1][: -len(".cdx.json")]}],
    "components": [("connectiq-sdk", sdk, "Garmin")],
    "deps": [{"ref": "trobar-garmin", "dependsOn": ["connectiq-sdk"]}, {"ref": "connectiq-sdk", "dependsOn": []}],
}
bad = [f"{k}: {got[k]!r} != {want[k]!r}" for k in want if got[k] != want[k]]
print("\n".join(bad))
sys.exit(1 if bad else 0)
EOF
}

version=$(tr -d '[:space:]' < "$here/../VERSION")

# The release manifest: the app at manifest.xml's version, and the SDK
# monkeyc reports, with the asset's own SHA-256.
fresh
run || fail "release manifest: exited non-zero: $(cat "$tmp/out")"
sha=$(sha256sum "$tmp/repo/bin/fenix7.prg" | cut -d' ' -f1)
out=$(check "$tmp/repo/bin/fenix7.prg.cdx.json" "$version" 9.2.0 "$sha" 2>&1) || fail "release manifest: $out"

# The SDK version is the one monkeyc reports, not a constant.
fresh
FAKE_OUT="Connect IQ Compiler version: 10.11.12" run || fail "other SDK: exited non-zero: $(cat "$tmp/out")"
sha=$(sha256sum "$tmp/repo/bin/fenix7.prg" | cut -d' ' -f1)
out=$(check "$tmp/repo/bin/fenix7.prg.cdx.json" "$version" 10.11.12 "$sha" 2>&1) || fail "other SDK: $out"

# A manifest named on the command line is the one read; an .iq is accepted.
fresh
python3 - "$tmp/repo/manifest.beta.xml" <<'EOF'
import re, sys
p = sys.argv[1]; s = open(p).read()
s, n = re.subn(r'(<iq:application\b[^>]*?\bversion=")[0-9.]+(")', r"\g<1>7.8.9\2", s, flags=re.S)
assert n == 1, n
open(p, "w").write(s)
EOF
mv "$tmp/repo/bin/fenix7.prg" "$tmp/repo/bin/Trobar-beta.iq"
run bin/Trobar-beta.iq manifest.beta.xml || fail "beta manifest: exited non-zero: $(cat "$tmp/out")"
sha=$(sha256sum "$tmp/repo/bin/Trobar-beta.iq" | cut -d' ' -f1)
out=$(check "$tmp/repo/bin/Trobar-beta.iq.cdx.json" 7.8.9 9.2.0 "$sha" 2>&1) || fail "beta manifest: $out"

# Every refusal writes nothing.
fresh; refused "no asset" "no such asset" bin/missing.prg
fresh; refused "no manifest" "no such manifest" bin/fenix7.prg nowhere.xml
fresh; cp "$tmp/repo/bin/fenix7.prg" "$tmp/repo/bin/fenix7.zip"; refused "not a .prg or .iq" "not a .prg or .iq" bin/fenix7.zip
fresh; FAKE_RC=1 refused "monkeyc fails" "monkeyc --version failed"
fresh; FAKE_OUT="Connect IQ Compiler version: 9.2" refused "SDK not X.Y.Z" "can't read the SDK version"
fresh; FAKE_OUT="something else" refused "SDK line missing" "can't read the SDK version"
fresh; sed -i 's/version="[0-9.]*"/version="0.5"/' "$tmp/repo/manifest.xml"; refused "app version not X.Y.Z" "no X.Y.Z application version"

# A barrel anywhere a build reads one from stops it.
fresh; sed -i 's#</iq:application>#<iq:barrels><iq:depends name="Thing" version="1.0.0"/></iq:barrels></iq:application>#' "$tmp/repo/manifest.xml"
grep -q 'iq:barrels' "$tmp/repo/manifest.xml" || fail "barrel in manifest: the barrel was not planted"
refused "barrel in manifest.xml" "a barrel is declared"
fresh; sed -i 's#</iq:application>#<iq:barrels><iq:depends name="Thing" version="1.0.0"/></iq:barrels></iq:application>#' "$tmp/repo/manifest.beta.xml"
grep -q 'iq:barrels' "$tmp/repo/manifest.beta.xml" || fail "barrel in beta manifest: the barrel was not planted"
refused "barrel in manifest.beta.xml, release build" "a barrel is declared"
fresh; echo 'base.barrelPath = barrels/Thing.barrel' >> "$tmp/repo/monkey.jungle"; refused "barrelPath in a jungle" "a barrel is declared"

# An unreadable build file is not "no barrel". (Root reads anything, so this
# case means something only for an ordinary user.)
if [ "$(id -u)" -ne 0 ]; then
  fresh; chmod 000 "$tmp/repo/beta.jungle"; refused "unreadable jungle" "could not read the manifest and jungle files"
  chmod 644 "$tmp/repo/beta.jungle"
else
  echo "SKIP: unreadable jungle (running as root, which reads any file)"
  skipped=$((skipped + 1))
fi

if [ "$failures" -eq 0 ] && [ "$skipped" -eq 0 ]; then echo "ok (dev/sbom.sh: every case holds)"
elif [ "$failures" -eq 0 ]; then echo "ok (dev/sbom.sh: every case that ran holds; $skipped skipped)"; else echo "$failures case(s) failed"; fi
[ "$failures" -eq 0 ]
