#!/bin/bash

set -euo pipefail

if [ "$#" -ne 1 ]; then
    echo "Usage: $0 CueSeeker.app" >&2
    exit 2
fi

APP_PATH="$(cd "$1" && pwd)"
CONTENTS="$APP_PATH/Contents"
EXECUTABLE="$CONTENTS/MacOS/CueSeeker"
FFMPEG_EXECUTABLE="$CONTENTS/Helpers/ffmpeg"
FRAMEWORKS="$CONTENTS/Frameworks"
PLIST="$CONTENTS/Info.plist"

LOCALIZATION_BUNDLE="$CONTENTS/Resources/CueSeekerNative_CueSeekerApp.bundle"
APP_ICON="$CONTENTS/Resources/AppIcon.icns"

for path in "$EXECUTABLE" "$FFMPEG_EXECUTABLE" "$PLIST" "$FRAMEWORKS" "$LOCALIZATION_BUNDLE" "$APP_ICON"; do
    if [ ! -e "$path" ]; then
        echo "error: required app item missing: $path" >&2
        exit 1
    fi
done

if ! find "$FRAMEWORKS" -type f -name 'libdav1d*.dylib' -print -quit | grep -q .; then
    echo "error: bundled libdav1d is missing" >&2
    exit 1
fi
if ! find "$FRAMEWORKS" -type f -name 'libsmb2*.dylib' -print -quit | grep -q .; then
    echo "error: bundled libsmb2 is missing" >&2
    exit 1
fi
if ! find "$FRAMEWORKS" -type f -name 'libnfs*.dylib' -print -quit | grep -q .; then
    echo "error: bundled libnfs is missing" >&2
    exit 1
fi
if ! find "$FRAMEWORKS" -type f -name 'libplacebo*.dylib' -print -quit | grep -q .; then
    echo "error: bundled libplacebo is missing" >&2
    exit 1
fi
for stem in libshaderc_shared libvulkan liblcms2; do
    if find "$FRAMEWORKS" -maxdepth 1 -name "$stem*.dylib" -print -quit | grep -q .; then
        echo "error: forbidden bundled library present: $stem" >&2
        exit 1
    fi
done
if ! "$FFMPEG_EXECUTABLE" -hide_banner -decoders 2>/dev/null | \
    grep -E '^[[:space:]]*V[^[:space:]]*[[:space:]]+libdav1d[[:space:]]' >/dev/null; then
    echo "error: bundled ffmpeg executable does not expose libdav1d" >&2
    exit 1
fi

for localization in en zh-hans zh-hant; do
    if [ ! -f "$LOCALIZATION_BUNDLE/$localization.lproj/Localizable.strings" ]; then
        echo "error: missing bundled localization: $localization" >&2
        exit 1
    fi
done

verify_root_info_plist_strings() {
    localization="$1"
    expected_name="$2"
    strings_file="$CONTENTS/Resources/$localization.lproj/InfoPlist.strings"
    if ! find "$CONTENTS/Resources" -maxdepth 1 -type d -exec basename {} \; | grep -Fxq "$localization.lproj"; then
        echo "error: missing root localization directory with exact casing: $localization.lproj" >&2
        exit 1
    fi
    if [ ! -f "$strings_file" ]; then
        echo "error: missing root InfoPlist.strings: $strings_file" >&2
        exit 1
    fi
    plutil -lint "$strings_file" >/dev/null
    for key in CFBundleName CFBundleDisplayName; do
        actual="$(plutil -extract "$key" raw -o - "$strings_file")"
        if [ "$actual" != "$expected_name" ]; then
            echo "error: unexpected $key in $strings_file: $actual (expected $expected_name)" >&2
            exit 1
        fi
    done
}

verify_root_info_plist_strings "en" "CueSeeker"
verify_root_info_plist_strings "zh-Hans" "字幕求索"
verify_root_info_plist_strings "zh-Hant" "字幕求索"

if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST")" != \
    "com.cueseeker.app" ]; then
    echo "error: unexpected bundle identifier" >&2
    exit 1
fi

if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$PLIST")" != "AppIcon" ]; then
    echo "error: CFBundleIconFile is not configured to AppIcon" >&2
    exit 1
fi

if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleURLTypes:0:CFBundleURLSchemes:0' "$PLIST")" != \
    "cueseeker" ]; then
    echo "error: cueseeker URL scheme is not registered" >&2
    exit 1
fi

if [ "$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST")" != "13.0" ]; then
    echo "error: unexpected minimum macOS version" >&2
    exit 1
fi

if [ "$(/usr/libexec/PlistBuddy -c 'Print :LSHasLocalizedDisplayName' "$PLIST")" != "true" ]; then
    echo "error: LSHasLocalizedDisplayName is not enabled" >&2
    exit 1
fi

if [ "$(/usr/libexec/PlistBuddy -c 'Print :GCSupportsControllerUserInteraction' "$PLIST")" != \
    "true" ]; then
    echo "error: controller user interaction support is not declared" >&2
    exit 1
fi

if [ "$(/usr/libexec/PlistBuddy -c 'Print :GCSupportedGameControllers:0:ProfileName' "$PLIST")" != \
    "ExtendedGamepad" ]; then
    echo "error: Extended Gamepad support is not declared" >&2
    exit 1
fi

verify_macho() {
    macho="$1"
    archs="$(lipo -archs "$macho")"
    if [ "$archs" != "arm64" ]; then
        echo "error: $macho has unexpected architectures: $archs" >&2
        exit 1
    fi

    minos="$(otool -l "$macho" | awk '$1 == "cmd" { in_bv = ($2 == "LC_BUILD_VERSION") } in_bv && $1 == "minos" { print $2 }')"
    if [ "$minos" != "13.0" ]; then
        echo "error: $macho has unexpected minimum macOS version: ${minos:-<missing>}" >&2
        exit 1
    fi

    while IFS= read -r dependency; do
        [ -n "$dependency" ] || continue
        case "$dependency" in
            @rpath/*)
                basename="${dependency#@rpath/}"
                if [ ! -f "$FRAMEWORKS/$basename" ]; then
                    echo "error: unresolved bundled dependency in $macho: $dependency" >&2
                    exit 1
                fi
                ;;
            /System/Library/*|/usr/lib/*) ;;
            *)
                echo "error: forbidden dependency in $macho: $dependency" >&2
                exit 1
                ;;
        esac
    done < <(otool -L "$macho" | tail -n +2 | awk '{print $1}')

    while IFS= read -r rpath; do
        [ -n "$rpath" ] || continue
        case "$rpath" in
            @loader_path|@executable_path/../Frameworks) ;;
            *)
                echo "error: forbidden rpath in $macho: $rpath" >&2
                exit 1
                ;;
        esac
    done < <(otool -l "$macho" | awk '$1 == "cmd" { in_rpath = ($2 == "LC_RPATH") } in_rpath && $1 == "path" { sub(/^[[:space:]]*path[[:space:]]+/, ""); sub(/[[:space:]]+\(offset [0-9]+\)$/, ""); print }')
}

verify_macho "$EXECUTABLE"
verify_macho "$FFMPEG_EXECUTABLE"
for dylib in "$FRAMEWORKS"/*.dylib; do
    [ -f "$dylib" ] || continue
    verify_macho "$dylib"
    install_id="$(otool -D "$dylib" | tail -n +2 | head -n 1)"
    case "$install_id" in
        @rpath/*) ;;
        *)
            echo "error: non-rpath install ID in $dylib: $install_id" >&2
            exit 1
            ;;
    esac
done

codesign --verify --deep --strict --verbose=2 "$APP_PATH"
echo "Verified self-contained ARM64 CueSeeker app: $APP_PATH"
