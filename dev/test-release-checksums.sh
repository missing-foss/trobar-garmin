#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 missing-foss
#
# SPDX-License-Identifier: GPL-3.0-or-later

# Self-test for dev/release-checksums.sh, against a throwaway key pair made
# in a temporary directory and removed afterwards. Needs only openssl.
# Exit 0 when every case holds; each failure is named.

set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
script="$here/release-checksums.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0
fail() { echo "FAIL: $1"; failures=$((failures + 1)); }

keys="$tmp/keys"
mkdir "$keys"
openssl genrsa -out "$keys/private.pem" 2048 2>/dev/null
openssl pkcs8 -topk8 -inform PEM -outform DER -in "$keys/private.pem" -out "$keys/private.der" -nocrypt
openssl pkey -in "$keys/private.pem" -pubout -out "$keys/public.pem"
openssl pkey -in "$keys/private.pem" -pubout -outform DER -out "$keys/public.der"
openssl req -new -x509 -key "$keys/private.pem" -subj "/CN=test" -days 1 -out "$keys/cert.pem" 2>/dev/null
openssl x509 -in "$keys/cert.pem" -outform DER -out "$keys/cert.der"
head -c 4096 /dev/urandom > "$tmp/Trobar.prg"
# A bundle: a public block first, a private one after it.
cat "$keys/public.pem" "$keys/private.pem" > "$keys/bundle.pem"
# The right first line over a body that isn't a key.
printf '%s\n%s\n%s\n' "-----BEGIN PUBLIC KEY-----" "bm90IGEga2V5" "-----END PUBLIC KEY-----" > "$keys/garbage.pem"

want_fp=$(openssl pkey -pubin -in "$keys/public.pem" -outform DER | sha256sum | cut -d' ' -f1)
want_sha=$(sha256sum "$tmp/Trobar.prg" | cut -d' ' -f1)
# -A, not -a: "$tmp"'s ".." is the shared temporary directory, whose
# entry changes whenever anything else on the machine writes there.
before=$(ls -lA "$keys" "$tmp")

for form in public.pem cert.pem; do
  out=$("$script" "$tmp/Trobar.prg" "$keys/$form" 2>&1) || fail "$form: exited non-zero: $out"
  expected="Trobar.prg sha256: $want_sha
Signing key fingerprint (SHA-256 of the public key): $want_fp"
  [ "$out" = "$expected" ] || fail "$form: printed
$out
expected
$expected"
done

# A DER private key is refused too: openssl would derive its public key,
# which is the one thing the script must not do. DER public keys and
# certificates go with it, since telling them apart means parsing them.
for form in private.pem private.der public.der cert.der bundle.pem; do
  out=$("$script" "$tmp/Trobar.prg" "$keys/$form" 2>/dev/null)
  status=$?
  [ "$status" -eq 1 ] || fail "$form: exit $status, expected 1"
  [ -z "$out" ] || fail "$form: printed to stdout: $out"
done
err=$("$script" "$tmp/Trobar.prg" "$keys/private.pem" 2>&1 >/dev/null)
case "$err" in *"private key"*) ;; *) fail "private.pem: the refusal doesn't say why: $err" ;; esac

"$script" "$tmp/Trobar.prg" >/dev/null 2>&1; [ $? -eq 2 ] || fail "one argument: expected exit 2"
"$script" "$tmp/nope.prg" "$keys/public.pem" >/dev/null 2>&1; [ $? -eq 2 ] || fail "missing .prg: expected exit 2"
"$script" "$tmp/Trobar.prg" "$tmp/Trobar.prg" >/dev/null 2>&1; [ $? -eq 1 ] || fail "not a key: expected exit 1"
err=$("$script" "$tmp/Trobar.prg" "$keys/garbage.pem" 2>&1 >/dev/null); status=$?
[ "$status" -eq 1 ] || fail "garbage.pem: exit $status, expected 1"
case "$err" in *"could not be read as a public key"*) ;; *) fail "garbage.pem: the refusal doesn't say why: $err" ;; esac

[ "$(ls -lA "$keys" "$tmp")" = "$before" ] || fail "something was written next to the keys or the .prg"

if [ "$failures" -eq 0 ]; then
  echo "ok (release-checksums: 2 PEM forms read; 2 private keys, a bundle and 2 DER files refused; 4 bad inputs, nothing written)"
else
  exit 1
fi
