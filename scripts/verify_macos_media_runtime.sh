#!/bin/bash

set -euo pipefail

if [ "$#" -ne 1 ]; then
    echo "Usage: $0 MEDIA_RUNTIME_ROOT" >&2
    exit 2
fi

ROOT="$(cd "$1" && pwd)"
LIB_DIR="$ROOT/lib"
FFMPEG_EXECUTABLE="$ROOT/bin/ffmpeg"
required=(
    libavformat
    libavcodec
    libavutil
    libswresample
    libswscale
    libdav1d
    libass
    libplacebo
    libfreetype
    libfribidi
    libharfbuzz
    libunibreak
    libmp3lame
    libsmb2
    libnfs
)

for stem in "${required[@]}"; do
    if ! find "$LIB_DIR" -type f -name "$stem*.dylib" -print -quit | grep -q .; then
        echo "error: missing required runtime library: $stem" >&2
        exit 1
    fi
done

for stem in libshaderc_shared libvulkan liblcms2; do
    if find "$LIB_DIR" -maxdepth 1 -name "$stem*.dylib" -print -quit | grep -q .; then
        echo "error: forbidden runtime library present: $stem" >&2
        exit 1
    fi
done

verify_macho() {
    macho="$1"
    mode="$2"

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
                if [ ! -f "$LIB_DIR/$basename" ]; then
                    echo "error: unresolved runtime dependency in $macho: $dependency" >&2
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
        case "$mode:$rpath" in
            dylib:@loader_path|dylib:@executable_path/../Frameworks) ;;
            ffmpeg:@loader_path|ffmpeg:@loader_path/../lib|ffmpeg:@executable_path/../lib|ffmpeg:@executable_path/../Frameworks) ;;
            *)
                echo "error: forbidden rpath in $macho: $rpath" >&2
                exit 1
                ;;
        esac
    done < <(otool -l "$macho" | awk '$1 == "cmd" { in_rpath = ($2 == "LC_RPATH") } in_rpath && $1 == "path" { sub(/^[[:space:]]*path[[:space:]]+/, ""); sub(/[[:space:]]+\(offset [0-9]+\)$/, ""); print }')
}

if [ ! -x "$FFMPEG_EXECUTABLE" ]; then
    echo "error: missing bundled ffmpeg executable" >&2
    exit 1
fi
verify_macho "$FFMPEG_EXECUTABLE" ffmpeg

for dylib in "$LIB_DIR"/*.dylib; do
    [ -f "$dylib" ] && [ ! -L "$dylib" ] || continue
    verify_macho "$dylib" dylib

    install_id="$(otool -D "$dylib" | tail -n +2 | head -n 1)"
    case "$install_id" in
        @rpath/*) ;;
        *)
            echo "error: non-rpath install ID in $dylib: $install_id" >&2
            exit 1
            ;;
    esac
done

if grep -Eq '^CONFIG_(GPL|NONFREE)=yes' "$ROOT/ffmpeg-config.mak"; then
    echo "error: staged FFmpeg configuration enables GPL or nonfree" >&2
    exit 1
fi
if ! grep -Eq '^CONFIG_LIBDAV1D_DECODER=yes$' "$ROOT/ffmpeg-config.mak"; then
    echo "error: staged FFmpeg configuration is missing libdav1d decoding" >&2
    exit 1
fi
for required_config in \
    CONFIG_LIBMP3LAME_ENCODER \
    CONFIG_MJPEG_ENCODER \
    CONFIG_BMP_ENCODER \
    CONFIG_PNG_ENCODER \
    CONFIG_RAWVIDEO_ENCODER \
    CONFIG_WRAPPED_AVFRAME_ENCODER \
    CONFIG_MP3_MUXER \
    CONFIG_IMAGE2_MUXER \
    CONFIG_IMAGE2PIPE_MUXER \
    CONFIG_RAWVIDEO_MUXER \
    CONFIG_AVIF_MUXER \
    CONFIG_SCALE_FILTER \
    CONFIG_PAD_FILTER \
    CONFIG_FORMAT_FILTER \
    CONFIG_ARESAMPLE_FILTER \
    CONFIG_AFORMAT_FILTER \
    CONFIG_PAN_FILTER; do
    if ! grep -Eq "^${required_config}=yes$" "$ROOT/ffmpeg-config.mak"; then
        echo "error: staged FFmpeg configuration is missing ${required_config}" >&2
        exit 1
    fi
done
if ! "$FFMPEG_EXECUTABLE" -hide_banner -decoders 2>/dev/null | \
    grep -E '^[[:space:]]*V[^[:space:]]*[[:space:]]+libdav1d[[:space:]]' >/dev/null; then
    echo "error: bundled ffmpeg executable does not expose libdav1d" >&2
    exit 1
fi
libavcodec_dylib="$(find "$LIB_DIR" -type f -name 'libavcodec*.dylib' -print -quit)"
if ! otool -L "$libavcodec_dylib" | tail -n +2 | awk '{print $1}' | \
    grep -E '^@rpath/libdav1d(\.[0-9]+)*\.dylib$' >/dev/null; then
    echo "error: staged libavcodec is not linked to bundled libdav1d" >&2
    exit 1
fi

echo "Verified ARM64 macOS media runtime: $ROOT"
