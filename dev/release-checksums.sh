#!/usr/bin/env bash

# SPDX-FileCopyrightText: 2026 missing-foss
#
# SPDX-License-Identifier: GPL-3.0-or-later

# Prints the two lines a release carries, so a downloader can check what
# they got:
#
#   dev/release-checksums.sh Trobar.prg signing-public-key.pem
#
#   Trobar.prg sha256: <64 hex>
#   Signing key fingerprint (SHA-256 of the public key): <64 hex>
#
# The second argument is the signing key's PUBLIC half, in PEM: a public
# key (first line "-----BEGIN PUBLIC KEY-----") or a certificate
# ("-----BEGIN CERTIFICATE-----"). Derive it once, writing the public half
# anywhere outside the private key's directory, so the two never sit
# together:
#   openssl pkey -inform DER -in developer-key.der -pubout -out ~/elsewhere/signing-public-key.pem
# PEM only, because its first line names what it is. A DER private key
# can't be told from a DER public key without parsing it, and openssl will
# happily derive a public key from a private one, which is exactly what
# this script must never do. Anything else is refused from its first line,
# before openssl sees it. Nothing is written anywhere: both lines go to
# stdout.
#
# The fingerprint is the SHA-256 of the key's DER SubjectPublicKeyInfo:
# the same value from the public key or from a certificate for it.
# README.md ("Checking a download") states the release key's fingerprint
# once, for comparison.

set -euo pipefail

usage() { echo "usage: $0 FILE.prg PUBLIC-KEY-OR-CERTIFICATE" >&2; exit 2; }
[ "$#" -eq 2 ] || usage
prg=$1 pub=$2
[ -f "$prg" ] || { echo "error: no such file: $prg" >&2; exit 2; }
[ -f "$pub" ] || { echo "error: no such file: $pub" >&2; exit 2; }

# Decided from the first line alone, and from the absence of any private
# block, before openssl is given the file.
first=$(head -n 1 -- "$pub" | tr -d '\r\0')
if grep -q -- "PRIVATE KEY" "$pub" 2>/dev/null; then
  echo "error: $pub holds a private key. Pass the public half only (see the comment at the top)." >&2
  exit 1
fi
case "$first" in
  "-----BEGIN PUBLIC KEY-----")
    spki() { openssl pkey -pubin -in "$pub" -outform DER; } ;;
  "-----BEGIN CERTIFICATE-----")
    spki() { openssl x509 -in "$pub" -pubkey -noout | openssl pkey -pubin -outform DER; } ;;
  *)
    echo "error: $pub is not a PEM public key or certificate (see the comment at the top)." >&2
    exit 1 ;;
esac
if ! spki > /dev/null 2>&1; then
  echo "error: $pub could not be read as a public key." >&2
  exit 1
fi
fingerprint=$(spki 2>/dev/null | sha256sum | cut -d' ' -f1)
digest=$(sha256sum -- "$prg" | cut -d' ' -f1)

echo "$(basename -- "$prg") sha256: $digest"
echo "Signing key fingerprint (SHA-256 of the public key): $fingerprint"
