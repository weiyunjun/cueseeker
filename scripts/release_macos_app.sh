#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

OUTPUT_DIR="${CUESEEKER_RELEASE_OUTPUT_DIR:-$REPO_ROOT/.build/distribution}"
SIGNING_IDENTITY="${CUESEEKER_SIGNING_IDENTITY:-}"
NOTARY_PROFILE="${CUESEEKER_NOTARY_PROFILE:-CueSeeker}"

usage() {
    cat << EOF
Usage: $0 [OPTIONS]

One-step notarized DMG release pipeline for macOS distribution.

Options:
  --sign IDENTITY          Developer ID signing identity (e.g. "Developer ID Application: ...")
                           Defaults to auto-detecting from Keychain or \$CUESEEKER_SIGNING_IDENTITY.
  --notary-profile PROFILE Keychain profile name for xcrun notarytool (defaults to "CueSeeker" or \$CUESEEKER_NOTARY_PROFILE).
  --output-dir DIR         Output directory for packaged and released artifacts (defaults to .build/distribution).
  -h, --help               Show this help message.

EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --sign)
            SIGNING_IDENTITY="$2"
            shift 2
            ;;
        --notary-profile)
            NOTARY_PROFILE="$2"
            shift 2
            ;;
        --output-dir)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

# If no signing identity provided, attempt auto-detection from Keychain
if [ -z "$SIGNING_IDENTITY" ]; then
    DETECTED_IDENTITY="$(security find-identity -p codesigning -v 2>/dev/null | grep 'Developer ID Application:' | head -n 1 | sed -E 's/.*"([^"]+)".*/\1/' || true)"
    if [ -n "$DETECTED_IDENTITY" ]; then
        SIGNING_IDENTITY="$DETECTED_IDENTITY"
        echo "Auto-detected signing identity: $SIGNING_IDENTITY"
    else
        echo "error: no Developer ID signing identity provided or found in Keychain." >&2
        echo "Please provide --sign \"Developer ID Application: <Name> (<TeamID>)\" or set CUESEEKER_SIGNING_IDENTITY." >&2
        exit 1
    fi
fi

# Verify notarization profile exists in Keychain
if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "error: notarytool keychain profile '$NOTARY_PROFILE' is invalid or not found." >&2
    echo "Please configure credentials using:" >&2
    echo "  xcrun notarytool store-credentials \"$NOTARY_PROFILE\" --key <AuthKey.p8> --key-id <KEY_ID> --issuer <ISSUER_ID>" >&2
    exit 1
fi

APP_PATH="$OUTPUT_DIR/CueSeeker.app"
DMG_PATH="$OUTPUT_DIR/CueSeeker.dmg"
MANIFEST_PATH="$OUTPUT_DIR/latest.json"
RELEASE_NOTES_PATH="$OUTPUT_DIR/RELEASE_NOTES.md"
DMG_STAGING_DIR="$OUTPUT_DIR/dmg-staging"

mkdir -p "$OUTPUT_DIR"

echo "=== Step 1/7: Building and signing CueSeeker.app ==="
"$SCRIPT_DIR/package_macos_app.sh" --output "$APP_PATH" --sign "$SIGNING_IDENTITY"

echo "=== Step 2/7: Assembling DMG staging directory ==="
rm -rf "$DMG_STAGING_DIR" "$DMG_PATH"
mkdir -p "$DMG_STAGING_DIR"
cp -R "$APP_PATH" "$DMG_STAGING_DIR/"
ln -s /Applications "$DMG_STAGING_DIR/Applications"

echo "=== Step 3/7: Creating DMG disk image ==="
hdiutil create \
    -volname "CueSeeker" \
    -srcfolder "$DMG_STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"
rm -rf "$DMG_STAGING_DIR"

echo "=== Step 4/7: Signing DMG disk image ==="
codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$DMG_PATH"

echo "=== Step 5/7: Submitting DMG to Apple Notary Service ==="
xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait

echo "=== Step 6/7: Stapling and verifying notarization on DMG ==="
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"
spctl --assess --type open -vv "$DMG_PATH"

echo "=== Step 7/7: Generating latest.json and RELEASE_NOTES.md ==="
APP_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_PATH/Contents/Info.plist" | tr -d '[:space:]')"
[ -n "$APP_VERSION" ] || { echo "error: empty CFBundleShortVersionString in $APP_PATH/Contents/Info.plist" >&2; exit 1; }

python3 - "$REPO_ROOT" "$DMG_PATH" "$OUTPUT_DIR" "$APP_VERSION" "${CUESEEKER_UPDATE_DOWNLOAD_URL:-}" << 'PY'
import hashlib, json, os, re, sys

repo_root, dmg_path, output_dir, raw_version, override_url = sys.argv[1:6]
version = raw_version.lstrip("vV")
if not version: sys.exit("error: invalid app version")

def extract_section(filename):
    path = os.path.join(repo_root, filename)
    if not os.path.isfile(path): sys.exit(f"error: missing changelog file: {path}")
    heading = re.compile(rf"^##\s+[vV]?{re.escape(version)}(?:\s+.*)?$")
    collecting, lines = False, []
    with open(path, "r", encoding="utf-8") as fh:
        for line in fh:
            s = line.rstrip("\r\n")
            if not collecting:
                if heading.match(s): collecting = True
            elif re.match(r"^#{1,2}\s+", s): break
            else: lines.append(s)
    body = "\n".join(lines).strip()
    if not body: sys.exit(f"error: empty or missing '## {version}' section in {filename}")
    return body

notes = {k: extract_section(f) for k, f in [("en", "CHANGELOG.md"), ("zh-Hans", "CHANGELOG.zh-Hans.md"), ("zh-Hant", "CHANGELOG.zh-Hant.md")]}
digest = hashlib.sha256()
with open(dmg_path, "rb") as fh:
    for chunk in iter(lambda: fh.read(1024 * 1024), b""): digest.update(chunk)
size = os.path.getsize(dmg_path)
if size <= 0: sys.exit(f"error: invalid DMG size for {dmg_path}")

download_url = override_url.strip() or f"https://github.com/weiyunjun/cueseeker/releases/download/v{version}/CueSeeker.dmg"
with open(os.path.join(output_dir, "latest.json"), "w", encoding="utf-8") as fh:
    json.dump({"version": version, "url": download_url, "size": size, "sha256": digest.hexdigest(), "notes": notes}, fh, ensure_ascii=False, indent=2)
    fh.write("\n")

with open(os.path.join(output_dir, "RELEASE_NOTES.md"), "w", encoding="utf-8") as fh:
    fh.write(
        f"{notes['en']}\n\n"
        f"<details>\n<summary>简体中文</summary>\n\n{notes['zh-Hans']}\n\n</details>\n\n"
        f"<details>\n<summary>繁體中文</summary>\n\n{notes['zh-Hant']}\n\n</details>\n"
    )
PY

echo ""
echo "============================================================"
echo "Release DMG successfully created, notarized, and stapled!"
echo "  DMG:      $DMG_PATH"
echo "  Manifest: $MANIFEST_PATH"
echo "  Notes:    $RELEASE_NOTES_PATH"
echo "============================================================"
