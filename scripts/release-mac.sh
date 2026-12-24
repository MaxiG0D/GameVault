#!/bin/bash
# Builds, notarizes, signs, and publishes a macOS release of GameVault for Sparkle updates.
#
#   scripts/release-mac.sh setup      once: creates the EdDSA signing key in the Keychain
#                                     under account "gamevault" and writes its public half
#                                     into GameVault/Resources/Info.plist
#   scripts/release-mac.sh 0.1.0      archives 0.1.0 (without bundled IGDB secrets), exports
#                                     with Developer ID, notarizes, staples, generates
#                                     appcast.xml, and publishes a GitHub Release holding
#                                     GameVault-0.1.0.zip and appcast.xml
#
# Environment options:
#   GAMEVAULT_DRY_RUN=1          build and export only; skip notarization, signing, and publish
#   GAMEVAULT_SKIP_NOTARIZE=1    skip Apple notarization (local testing only)
#   GAMEVAULT_DRAFT=1            create the GitHub Release as a draft
#   GAMEVAULT_NOTES_FILE=<path>  replace generated release notes with a markdown file
#   NOTARY_PROFILE=<name>        use a notarytool keychain profile instead of ~/.appstoreconnect/env
#
# Prerequisites:
#   - Developer ID Application certificate installed in Keychain
#   - GitHub CLI (`gh`) authenticated
#   - Either ~/.appstoreconnect/env (ASC_KEY_ID, ASC_ISSUER_ID, AuthKey_<id>.p8) or a
#     notarytool keychain profile passed via NOTARY_PROFILE
set -euo pipefail

cd "$(dirname "$0")/.."

REPO="MaxiG0D/GameVault"
TEAM="NZN9M2VV5J"
SPARKLE_ACCOUNT="gamevault"
OUT="build/release"
INFO_PLIST="GameVault/Resources/Info.plist"
SPARKLE_BIN="$OUT/SourcePackages/artifacts/sparkle/Sparkle/bin"

resolve_sparkle() {
  [ -x "$SPARKLE_BIN/generate_keys" ] && return
  xcodebuild -resolvePackageDependencies \
    -project GameVault.xcodeproj \
    -scheme GameVault \
    -derivedDataPath "$OUT" >/dev/null
}

if [ "${1:-}" = "setup" ]; then
  resolve_sparkle
  "$SPARKLE_BIN/generate_keys" --account "$SPARKLE_ACCOUNT" >/dev/null
  KEY=$("$SPARKLE_BIN/generate_keys" --account "$SPARKLE_ACCOUNT" -p)
  /usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $KEY" "$INFO_PLIST"
  echo "Public key written to $INFO_PLIST (account: $SPARKLE_ACCOUNT)."
  echo "Commit $INFO_PLIST. The private key stays in your Keychain."
  exit 0
fi

VERSION="${1:?usage: release-mac.sh <version> | setup}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must look like 0.1.0, got '$VERSION'." >&2; exit 2; }
BUILD=$(git rev-list --count HEAD)
KEY=$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$INFO_PLIST" 2>/dev/null || true)
[ -n "$KEY" ] || { echo "Run scripts/release-mac.sh setup first." >&2; exit 1; }
[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "Commit your changes first." >&2; exit 1; }

XCODE_AUTH_ARGS=(-allowProvisioningUpdates)
NOTARY_ARGS=()
if [ -n "${NOTARY_PROFILE:-}" ]; then
  NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
elif [ -f "$HOME/.appstoreconnect/env" ]; then
  set -a
  source "$HOME/.appstoreconnect/env"
  set +a
  ASC_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
  [ -f "$ASC_KEY_PATH" ] || { echo "Missing ASC API key at $ASC_KEY_PATH" >&2; exit 1; }
  XCODE_AUTH_ARGS+=(
    -authenticationKeyPath "$ASC_KEY_PATH"
    -authenticationKeyID "$ASC_KEY_ID"
    -authenticationKeyIssuerID "$ASC_ISSUER_ID"
  )
  NOTARY_ARGS=(--key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
elif [ "${GAMEVAULT_DRY_RUN:-}" != "1" ] && [ "${GAMEVAULT_SKIP_NOTARIZE:-}" != "1" ]; then
  echo "Configure ~/.appstoreconnect/env (ASC_KEY_ID, ASC_ISSUER_ID, AuthKey_<id>.p8) or set NOTARY_PROFILE." >&2
  exit 1
fi

echo "==> Building GameVault $VERSION (build $BUILD) with bundled IGDB secrets cleared"
rm -rf "$OUT/GameVault.xcarchive" "$OUT/export" "$OUT/updates"
mkdir -p "$OUT/updates"

xcodebuild archive \
  -project GameVault.xcodeproj \
  -scheme GameVault \
  -destination 'generic/platform=macOS' \
  -archivePath "$OUT/GameVault.xcarchive" \
  -derivedDataPath "$OUT" \
  "${XCODE_AUTH_ARGS[@]}" \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD" \
  IGDB_CLIENT_ID="" \
  IGDB_CLIENT_SECRET="" | tail -n 10

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>developer-id</string>
	<key>teamID</key>
	<string>$TEAM</string>
	<key>signingStyle</key>
	<string>manual</string>
	<key>signingCertificate</key>
	<string>Developer ID Application</string>
	<key>provisioningProfiles</key>
	<dict>
		<key>com.maxgariepy.GameVault</key>
		<string>GameVault Mac Developer ID</string>
		<key>com.maxgariepy.GameVault.Widgets</key>
		<string>GameVault Widgets Mac Developer ID</string>
	</dict>
</dict>
</plist>
PLIST

echo "==> Exporting Developer ID app"
xcodebuild -exportArchive \
  -archivePath "$OUT/GameVault.xcarchive" \
  -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" | tail -n 10

APP="$OUT/export/GameVault.app"
[ -d "$APP" ] || { echo "Expected exported app at $APP" >&2; exit 1; }
[ -d "$APP/Contents/Frameworks/Sparkle.framework" ] || { echo "Sparkle.framework missing from $APP" >&2; exit 1; }

# Guardrail: macOS apps embed frameworks at Contents/Frameworks, one level above Contents/MacOS.
if ! otool -l "$APP/Contents/MacOS/GameVault" | grep -q "path @executable_path/../Frameworks "; then
  echo "Refusing to publish: $APP is missing LC_RPATH @executable_path/../Frameworks." >&2
  exit 1
fi

# Guardrail: never ship personal IGDB credentials inside a public release archive.
BUNDLED_ID=$(/usr/libexec/PlistBuddy -c "Print :IGDBClientID" "$APP/Contents/Info.plist" 2>/dev/null || true)
BUNDLED_SECRET=$(/usr/libexec/PlistBuddy -c "Print :IGDBClientSecret" "$APP/Contents/Info.plist" 2>/dev/null || true)
if [ -n "$BUNDLED_ID" ] || [ -n "$BUNDLED_SECRET" ]; then
  echo "Refusing to publish: IGDB credentials were unexpectedly embedded in $APP/Contents/Info.plist." >&2
  exit 1
fi

echo "==> Verifying code signature"
codesign --verify --deep --strict --verbose=2 "$APP"

if [ "${GAMEVAULT_DRY_RUN:-}" = "1" ]; then
  echo "Release archive ready: $APP"
  echo "Dry run: nothing was notarized or published."
  exit 0
fi

ZIP="$OUT/updates/GameVault-$VERSION.zip"
ditto -c -k --keepParent "$APP" "$ZIP"

if [ "${GAMEVAULT_SKIP_NOTARIZE:-}" != "1" ]; then
  echo "==> Notarizing $ZIP"
  NOTARY_OUT=$(xcrun notarytool submit "$ZIP" "${NOTARY_ARGS[@]}" --wait 2>&1)
  echo "$NOTARY_OUT"
  grep -q "status: Accepted" <<<"$NOTARY_OUT" || { echo "Notarization was not accepted." >&2; exit 1; }
  xcrun stapler staple "$APP"
  spctl --assess --type execute --verbose=2 "$APP"
  rm "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
else
  echo "==> Skipping notarization (GAMEVAULT_SKIP_NOTARIZE=1)"
fi

echo "==> Signing update and generating appcast.xml"
resolve_sparkle
# Export the Keychain key into a temporary 0700 directory when generate_appcast cannot
# read the item directly (for example in non-interactive shells).
TMPDIR_KEY=$(mktemp -d)
chmod 700 "$TMPDIR_KEY"
trap 'rm -rf "$TMPDIR_KEY"' EXIT
TMPKEY="$TMPDIR_KEY/ed25519"
"$SPARKLE_BIN/generate_keys" --account "$SPARKLE_ACCOUNT" -x "$TMPKEY" >/dev/null
"$SPARKLE_BIN/generate_appcast" \
  --ed-key-file "$TMPKEY" \
  "$OUT/updates" \
  --download-url-prefix "https://github.com/$REPO/releases/download/v$VERSION/" \
  --maximum-versions 1 \
  --maximum-deltas 0
rm -rf "$TMPDIR_KEY"
trap - EXIT

echo "==> Publishing GitHub Release v$VERSION"
RELEASE_ARGS=(--repo "$REPO" --title "GameVault $VERSION")
if [ "${GAMEVAULT_DRAFT:-}" = "1" ]; then
  RELEASE_ARGS+=(--draft)
fi
if [ -n "${GAMEVAULT_NOTES_FILE:-}" ]; then
  RELEASE_ARGS+=(--notes-file "$GAMEVAULT_NOTES_FILE")
else
  RELEASE_ARGS+=(--generate-notes)
fi

gh release create "v$VERSION" "$ZIP" "$OUT/updates/appcast.xml" "${RELEASE_ARGS[@]}"
echo "GameVault $VERSION released. Installed copies will pick it up via Sparkle."
