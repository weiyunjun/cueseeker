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
MANIFEST_PATH="$OUTPUT_DIR/latest.json"
RELEASE_NOTES_PATH="$OUTPUT_DIR/RELEASE_NOTES.md"
DMG_STAGING_DIR="$OUTPUT_DIR/dmg-staging"
DMG_TEMP_PATH="$OUTPUT_DIR/CueSeeker-temp.dmg"

cleanup_dmg_temp() {
    rm -rf "$DMG_STAGING_DIR" "$DMG_TEMP_PATH"
}
trap cleanup_dmg_temp EXIT

mkdir -p "$OUTPUT_DIR"

echo "=== Step 1/7: Building and signing CueSeeker.app ==="
"$SCRIPT_DIR/package_macos_app.sh" --output "$APP_PATH" --sign "$SIGNING_IDENTITY"

RAW_APP_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_PATH/Contents/Info.plist" | tr -d '[:space:]')"
APP_VERSION="${RAW_APP_VERSION#[vV]}"
if ! [[ "$APP_VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    echo "error: invalid CFBundleShortVersionString '$RAW_APP_VERSION' in $APP_PATH/Contents/Info.plist" >&2
    exit 1
fi
RELEASE_TAG="v${APP_VERSION}"
RELEASE_TITLE="CueSeeker ${RELEASE_TAG}"
DMG_PATH="$OUTPUT_DIR/CueSeeker-${APP_VERSION}-arm64.dmg"

echo "=== Step 2/7: Assembling DMG staging directory ==="
cleanup_dmg_temp
find "$OUTPUT_DIR" -maxdepth 1 -type f -name 'CueSeeker*.dmg' -delete
mkdir -p "$DMG_STAGING_DIR"
cp -R "$APP_PATH" "$DMG_STAGING_DIR/"
ln -s /Applications "$DMG_STAGING_DIR/Applications"

echo "=== Step 3/7: Creating DMG disk image ==="
hdiutil create \
    -volname "CueSeeker" \
    -srcfolder "$DMG_STAGING_DIR" \
    -ov \
    -format UDRO \
    "$DMG_TEMP_PATH"
hdiutil convert \
    "$DMG_TEMP_PATH" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -ov \
    -o "$DMG_PATH"
cleanup_dmg_temp

echo "=== Step 4/7: Signing DMG disk image ==="
codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$DMG_PATH"

echo "=== Step 5/7: Submitting DMG to Apple Notary Service ==="
xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait

echo "=== Step 6/7: Stapling and verifying notarization on DMG ==="
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"
spctl --assess --type open --context context:primary-signature -vv "$DMG_PATH"

echo "=== Step 7/7: Generating latest.json and RELEASE_NOTES.md ==="
python3 - "$REPO_ROOT" "$DMG_PATH" "$OUTPUT_DIR" "$APP_VERSION" "${CUESEEKER_UPDATE_DOWNLOAD_URL:-}" << 'PY'
import hashlib, json, os, re, sys

repo_root, dmg_path, output_dir, raw_version, override_url = sys.argv[1:6]
version = raw_version.lstrip("vV")
ver_re = re.compile(r"^\d+(?:\.\d+)*$")
if not ver_re.match(version): sys.exit("error: invalid app version")

def ver_key(v):
    parts = [int(p) for p in v.split(".")]
    while len(parts) > 1 and parts[-1] == 0: parts.pop()
    return tuple(parts)

target_key = ver_key(version)
heading_re = re.compile(r"^##\s+[vV]?(\d+(?:\.\d+)*)(?:\s+.*)?$")

def parse_changelog(filename):
    path = os.path.join(repo_root, filename)
    if not os.path.isfile(path): sys.exit(f"error: missing changelog file: {path}")
    sections, cur_ver, cur_key, lines = {}, None, None, []
    def flush():
        if cur_key is None: return
        body = "\n".join(lines).strip()
        if not body: sys.exit(f"error: empty '## {cur_ver}' section in {filename}")
        if cur_key in sections: sys.exit(f"error: duplicate version '{cur_ver}' in {filename}")
        sections[cur_key] = (cur_ver, body)
    with open(path, "r", encoding="utf-8") as fh:
        for raw in fh:
            s = raw.rstrip("\r\n")
            m = heading_re.match(s)
            if m:
                flush()
                v, k = m.group(1), ver_key(m.group(1))
                cur_ver, cur_key, lines = (v, k, []) if k <= target_key else (None, None, [])
            elif re.match(r"^#{1,2}\s+", s):
                flush()
                cur_ver = cur_key = None; lines = []
            elif cur_key is not None:
                lines.append(s)
    flush()
    return sections

langs = [("en", "CHANGELOG.md"), ("zh-Hans", "CHANGELOG.zh-Hans.md"), ("zh-Hant", "CHANGELOG.zh-Hant.md")]
parsed = {lang: parse_changelog(fname) for lang, fname in langs}
en_keys = set(parsed["en"])
if target_key not in en_keys: sys.exit(f"error: missing '## {version}' section in CHANGELOG.md")
if en_keys != set(parsed["zh-Hans"]) or en_keys != set(parsed["zh-Hant"]):
    sys.exit("error: version sets do not match across CHANGELOG*.md files")

releases = [
    {
        "version": version if k == target_key else parsed["en"][k][0],
        "notes": {lang: parsed[lang][k][1] for lang, _ in langs},
    }
    for k in sorted(en_keys, reverse=True)
]
digest = hashlib.sha256()
with open(dmg_path, "rb") as fh:
    for chunk in iter(lambda: fh.read(1024 * 1024), b""): digest.update(chunk)
size = os.path.getsize(dmg_path)
if size <= 0: sys.exit(f"error: invalid DMG size for {dmg_path}")

download_url = override_url.strip() or f"https://github.com/weiyunjun/cueseeker/releases/download/v{version}/{os.path.basename(dmg_path)}"
with open(os.path.join(output_dir, "latest.json"), "w", encoding="utf-8") as fh:
    json.dump({"version": version, "url": download_url, "size": size, "sha256": digest.hexdigest(), "releases": releases}, fh, ensure_ascii=False, indent=2)
    fh.write("\n")

latest_notes = releases[0]["notes"]
with open(os.path.join(output_dir, "RELEASE_NOTES.md"), "w", encoding="utf-8") as fh:
    fh.write(
        f"{latest_notes['en']}\n\n"
        f"<details>\n<summary>简体中文</summary>\n\n{latest_notes['zh-Hans']}\n\n</details>\n\n"
        f"<details>\n<summary>繁體中文</summary>\n\n{latest_notes['zh-Hant']}\n\n</details>\n"
    )
PY

echo ""
echo "============================================================"
echo "Release DMG successfully created, notarized, and stapled!"
echo "  Tag:      $RELEASE_TAG"
echo "  Title:    $RELEASE_TITLE"
echo "  DMG:      $DMG_PATH"
echo "  Manifest: $MANIFEST_PATH"
echo "  Notes:    $RELEASE_NOTES_PATH"
echo "============================================================"
