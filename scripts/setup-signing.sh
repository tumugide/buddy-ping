#!/bin/bash
# Creates, once, the two keys every release is signed with:
#
#   * a self-signed code-signing certificate. Signing every release with the same one
#     keeps the app's identity stable, so macOS permissions survive updates.
#   * an Ed25519 key for Sparkle. The app refuses updates not signed with it.
#
# They are written to ~/.ping-signing (override with PING_SIGNING_DIR), outside the
# repo. BACK THAT FOLDER UP: without these keys, installed copies can't update again.

set -euo pipefail
umask 077

DIR="${PING_SIGNING_DIR:-$HOME/.ping-signing}"
NAME="Ping Self-Signed"

if [[ -e "$DIR/certificate.p12" || -e "$DIR/sparkle.key" ]]; then
    echo "error: keys already exist in $DIR; refusing to replace them" >&2
    exit 1
fi
mkdir -p "$DIR"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat >"$WORK/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
# The system LibreSSL writes .p12 files that `security import` can read.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 \
    -config "$WORK/cert.cnf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
/usr/bin/openssl rand -hex 24 >"$DIR/certificate.password"
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -out "$DIR/certificate.p12" -passout "file:$DIR/certificate.password"

cat >"$WORK/keys.swift" <<'SWIFT'
import CryptoKit
import Foundation

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let key = Curve25519.Signing.PrivateKey()
try key.rawRepresentation.base64EncodedString()
    .write(to: dir.appendingPathComponent("sparkle.key"), atomically: true, encoding: .utf8)
try key.publicKey.rawRepresentation.base64EncodedString()
    .write(to: dir.appendingPathComponent("sparkle.pub"), atomically: true, encoding: .utf8)
SWIFT
swift "$WORK/keys.swift" "$DIR"
chmod 600 "$DIR"/*

cat <<DONE
Keys written to $DIR

1. Put this public key in project.yml as SUPublicEDKey:
   $(cat "$DIR/sparkle.pub")

2. Give GitHub Actions the private halves (run from the repo):
   base64 -i "$DIR/certificate.p12" | gh secret set SIGNING_CERT_P12
   gh secret set SIGNING_CERT_PASSWORD < "$DIR/certificate.password"
   gh secret set SPARKLE_PRIVATE_KEY < "$DIR/sparkle.key"
DONE
