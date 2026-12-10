#!/bin/bash
# Builds a Ping release. CI runs this (.github/workflows/release.yml), and it runs the
# same way on a Mac with Xcode.
#
#     scripts/release.sh 0.1.0
#
# Output, in dist/:
#   Ping.app          the signed app
#   Ping.dmg          drag-to-Applications disk image, for first installs
#   Ping-<v>.zip      the archive Sparkle downloads to update
#   appcast.xml       Sparkle feed listing this release, signed
#
# Keys come from the environment (CI) or ~/.ping-signing (scripts/setup-signing.sh):
#   SIGNING_CERT_P12 (base64), SIGNING_CERT_PASSWORD, SPARKLE_PRIVATE_KEY
#
# KLIPY_APP_KEY, if set, is built into the app so GIF search works out of the box.
#
# GITHUB_REPOSITORY (owner/name) is where releases are published; it defaults to the
# `origin` remote. RELEASE_NOTES_HTML may name a file with an HTML fragment to show in
# the update window.

set -euo pipefail

VERSION="${1:-}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "usage: $0 <major.minor.patch>" >&2
    exit 2
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
PACKAGES="$ROOT/build/packages"
SPARKLE_BIN="$PACKAGES/artifacts/sparkle/Sparkle/bin"
APP="$DIST/Ping.app"
DMG="$DIST/Ping.dmg"
ZIP="$DIST/Ping-$VERSION.zip"
APPCAST="$DIST/appcast.xml"
SIGNING_DIR="${PING_SIGNING_DIR:-$HOME/.ping-signing}"

REPO="${GITHUB_REPOSITORY:-$(git -C "$ROOT" remote get-url origin | sed -E 's#^.*github\.com[:/]##; s#\.git$##')}"
[[ "$REPO" == */* ]] || { echo "error: can't tell which GitHub repo to publish to; set GITHUB_REPOSITORY" >&2; exit 1; }

# xcodebuild needs full Xcode, even when the Command Line Tools are selected.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == *CommandLineTools* ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

step() { printf '\n==> %s\n' "$*"; }

WORK="$(mktemp -d)"
KEYCHAIN="$WORK/signing.keychain-db"
ORIGINAL_KEYCHAINS=()
cleanup() {
    if [[ ${#ORIGINAL_KEYCHAINS[@]} -gt 0 ]]; then
        security list-keychains -d user -s "${ORIGINAL_KEYCHAINS[@]}"
    fi
    security delete-keychain "$KEYCHAIN" 2>/dev/null || true
    rm -rf "$WORK"
}
trap cleanup EXIT

# ── Keys ─────────────────────────────────────────────────────────────────────
# Checked before building, so a missing key fails in seconds rather than minutes.
if [[ -n "${SIGNING_CERT_P12:-}" ]]; then
    base64 --decode <<<"$SIGNING_CERT_P12" >"$WORK/certificate.p12"
elif [[ -f "$SIGNING_DIR/certificate.p12" ]]; then
    cp "$SIGNING_DIR/certificate.p12" "$WORK/certificate.p12"
    SIGNING_CERT_PASSWORD="$(cat "$SIGNING_DIR/certificate.password")"
else
    echo "error: no signing certificate; run scripts/setup-signing.sh" >&2
    exit 1
fi
if [[ -z "${SPARKLE_PRIVATE_KEY:-}" ]]; then
    [[ -f "$SIGNING_DIR/sparkle.key" ]] || { echo "error: no Sparkle key; run scripts/setup-signing.sh" >&2; exit 1; }
    SPARKLE_PRIVATE_KEY="$(cat "$SIGNING_DIR/sparkle.key")"
fi

rm -rf "$DIST"
mkdir -p "$DIST"

# ── Build ────────────────────────────────────────────────────────────────────
if command -v xcodegen >/dev/null; then
    step "Generating PingApp.xcodeproj"
    xcodegen generate --quiet --spec "$ROOT/project.yml"
fi

step "Building Ping $VERSION"
# Unsigned: signed below, where Sparkle's nested helpers can go in the right order.
xcodebuild archive \
    -project "$ROOT/PingApp.xcodeproj" \
    -scheme PingApp \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -archivePath "$DIST/Ping.xcarchive" \
    -derivedDataPath "$ROOT/build/release" \
    -clonedSourcePackagesDirPath "$PACKAGES" \
    -quiet \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$VERSION" \
    PING_RELEASES_REPO="$REPO" \
    PING_KLIPY_KEY="${KLIPY_APP_KEY:-}" \
    CODE_SIGNING_ALLOWED=NO
ditto "$DIST/Ping.xcarchive/Products/Applications/Ping.app" "$APP"

plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist"; }
PUBLIC_KEY="$(plist SUPublicEDKey)"
BUNDLE_ID="$(plist CFBundleIdentifier)"
if [[ "$(plist CFBundleShortVersionString)" != "$VERSION" || "$(plist CFBundleVersion)" != "$VERSION" ]]; then
    echo "error: the built app is not version $VERSION" >&2
    exit 1
fi
if [[ "$(plist SUFeedURL)" != "https://github.com/$REPO/"* ]]; then
    echo "error: unexpected update feed: $(plist SUFeedURL)" >&2
    exit 1
fi

# ── Code signing ─────────────────────────────────────────────────────────────
# A throwaway keychain, so the login keychain is untouched and nothing prompts.
step "Signing with the self-signed certificate"
KEYCHAIN_PASSWORD="$(uuidgen)"
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$WORK/certificate.p12" -k "$KEYCHAIN" -P "$SIGNING_CERT_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
while IFS= read -r line; do
    line="${line#*\"}"
    ORIGINAL_KEYCHAINS+=("${line%\"}")
done < <(security list-keychains -d user)
security list-keychains -d user -s "$KEYCHAIN" "${ORIGINAL_KEYCHAINS[@]}"
IDENTITY="$(security find-identity -p codesigning "$KEYCHAIN" | awk '$1 == "1)" { print $2; exit }')"
[[ -n "$IDENTITY" ]] || { echo "error: no code-signing identity in the certificate" >&2; exit 1; }

# No hardened runtime: its library validation needs an Apple team ID, which a
# self-signed certificate doesn't have, and Sparkle would fail to load.
SIGN=(codesign --force --sign "$IDENTITY" --keychain "$KEYCHAIN" --timestamp=none)
sed "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$BUNDLE_ID/g" \
    "$ROOT/PingApp/Resources/PingApp.entitlements" >"$WORK/Ping.entitlements"
# Inside out, as Sparkle's documentation lists it. `--deep` would break its helpers.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
"${SIGN[@]}" "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
"${SIGN[@]}" --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
"${SIGN[@]}" "$SPARKLE/Versions/B/Autoupdate"
"${SIGN[@]}" "$SPARKLE/Versions/B/Updater.app"
"${SIGN[@]}" "$SPARKLE"
"${SIGN[@]}" --entitlements "$WORK/Ping.entitlements" "$APP"
codesign --verify --deep --strict "$APP"

# ── Disk image ───────────────────────────────────────────────────────────────
step "Creating $(basename "$DMG")"
mkdir "$WORK/dmg"
ditto "$APP" "$WORK/dmg/Ping.app"
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -quiet -volname Ping -srcfolder "$WORK/dmg" -fs HFS+ -format ULFO -ov "$DMG"

# ── Sparkle update ───────────────────────────────────────────────────────────
step "Creating $(basename "$ZIP") and the appcast"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

sparkle_sign() {
    printf '%s' "$SPARKLE_PRIVATE_KEY" | "$SPARKLE_BIN/sign_update" --ed-key-file - "$@"
}

# `sparkle:edSignature="…" length="…"`, the enclosure's signature attributes.
ENCLOSURE_SIGNATURE="$(sparkle_sign "$ZIP")"
SIGNATURE="$(sed -E 's/.*edSignature="([^"]+)".*/\1/' <<<"$ENCLOSURE_SIGNATURE")"
swift "$ROOT/scripts/verify-update-signature.swift" "$ZIP" "$SIGNATURE" "$PUBLIC_KEY"

NOTES=""
if [[ -n "${RELEASE_NOTES_HTML:-}" ]]; then
    NOTES="$(cat "$RELEASE_NOTES_HTML")"
fi

cat >"$APPCAST" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Ping</title>
    <link>https://github.com/$REPO</link>
    <item>
      <title>Ping $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$VERSION</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description><![CDATA[$NOTES]]></description>
      <enclosure url="https://github.com/$REPO/releases/download/v$VERSION/$(basename "$ZIP")" type="application/octet-stream" $ENCLOSURE_SIGNATURE />
    </item>
  </channel>
</rss>
XML
# Embeds the feed's own signature, which SURequireSignedFeed makes mandatory.
sparkle_sign "$APPCAST"

step "Done"
ls -lh "$DMG" "$ZIP" "$APPCAST"
