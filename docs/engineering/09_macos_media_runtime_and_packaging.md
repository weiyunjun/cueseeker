# macOS Media Runtime and App Packaging

Status: Active

## 1. Purpose

This document defines the reproducible Apple Silicon media runtime and local
application packaging rules for CueSeeker.

Human-owned direction:

- `docs/human/requirements/20260712-Feature-Reproducible macOS Media Runtime And App Packaging.md`
- `docs/human/requirements/20261016-Engineering-App Bundle Size Reduction.md`
- `docs/human/requirements/20261019-Feature-SMB Folder Support.md`
- `docs/human/requirements/20261020-Feature-FTP And NFS Folder Support.md`
- `docs/human/requirements/20261215-Engineering-Self-Contained macOS 13 Media Runtime And Bundled Library Path Isolation.md`

## 2. Supported Platform

- Architecture: `arm64` only.
- Minimum deployment target: macOS 13.0.
- The directly distributed app and a future Mac App Store app must consume the
  same media runtime binaries.
- Distribution-specific signing, provisioning, sandboxing, and submission are
  outside the media runtime binary definition.

## 3. FFmpeg Baseline

- Source baseline: the official FFmpeg 8.1.2 release archive.
- CueSeeker must apply
  `third_party/ffmpeg/patches/ffmpeg-8.1-cueseeker-skip-internal-subtitles.patch`,
  rebased only as needed for FFmpeg 8.1.2.
- FFmpeg must be built as shared libraries with GPL and nonfree components
  disabled.
- Built-in demuxers, decoders, parsers, bitstream filters, and network protocols
  remain enabled by default to preserve playback compatibility, while unused
  encoders, muxers, and filters are disabled via `--disable-encoders`,
  `--disable-muxers`, and `--disable-filters` with explicit allowlists for
  cover extraction, thumbnail generation, subtitle screenshots, and Anki export.
- External GPL codec libraries such as x264 and x265 must not be linked.
- LAME 3.100 is included as an LGPL shared library because the existing Anki
  workflow exports MP3 audio through FFmpeg's `libmp3lame` encoder.
- dav1d 1.5.4 is included as a BSD-2-Clause shared library, and FFmpeg must be
  built with `--enable-libdav1d`. It provides the controlled software AV1
  decoder used when automatic cover extraction cannot use VideoToolbox. This
  dependency does not add an AV1 encoder.
- libsmb2 6.2 is included as an LGPL-2.1 shared library (`libsmb2.6.dylib`) for
  user-space SMB2/SMB3 share enumeration, directory browsing, subtitle caching,
  in-app rename, and range-backed media streaming without requiring macOS mount
  privileges.
- libnfs 6.0.2 is included as an LGPL-2.1 shared library (`libnfs.16.dylib`) for
  user-space NFSv3/NFSv4 export enumeration, directory browsing, subtitle
  caching, in-app rename, and range-backed media streaming without requiring
  macOS mount privileges.
- FTP folder browsing, subtitle caching, in-app rename, and range-backed media
  streaming link against the macOS system `libcurl` (`/usr/lib/libcurl.4.dylib`).
- The `ffmpeg` command-line program is part of the app runtime because existing
  thumbnail, screenshot, and Anki export workflows invoke it. `ffplay`,
  `ffprobe`, documentation, static libraries, and debug symbols are excluded.
- The source URL, archive SHA-256, patch SHA-256, configure arguments, and build
  tool versions must be recorded with the staged runtime.

The required FFmpeg app libraries are:

- `libavformat`
- `libavcodec`
- `libavutil`
- `libswresample`
- `libswscale`

The required external codec and protocol libraries include `libdav1d`,
`libmp3lame`, `libsmb2`, and `libnfs`.

## 4. libass and libplacebo Runtime

### libass

- libass and its non-system dependencies must be built from pinned source
  versions for `arm64` and macOS 13.0 or later.
- The runtime must use the CoreText font provider and must not depend on a
  Homebrew installation at runtime.
- The first controlled baseline is libass 0.17.4 with pinned FreeType, FriBidi,
  HarfBuzz, and libunibreak dependencies.
- Optional HarfBuzz integrations that pull in GLib, Cairo, ICU, or Graphite2
  should be disabled unless subtitle rendering verification proves they are
  required.
- Removal of FreeType image or compression support must be justified by font
  and subtitle regression coverage. The first packaging implementation may
  retain a small additional dependency rather than silently reduce rendering
  compatibility.

### libplacebo

- `libplacebo` 7.360.1 (`LGPL-2.1-or-later`) must be built from pinned source
  in `third_party/media-runtime/sources.lock` for `arm64` with
  `MACOSX_DEPLOYMENT_TARGET=13.0`, never copied from prebuilt Homebrew binaries.
- Pinned header-only `fast_float` 9.0.0 is staged into
  `3rdparty/fast_float` before compilation so floating-point parsing stays
  compatible with macOS 13.0 `libc++` without importing macOS 13.3+ symbols,
  and the isolated Meson tool virtual environment pins `Jinja2==3.1.6` and
  `MarkupSafe==3.0.3` for shader template generation.
- Unused GPU, shader-compiler, and ICC backends are disabled
  (`-Dvulkan=disabled -Dopengl=disabled -Dshaderc=disabled -Dglslang=disabled
  -Dlcms=disabled -Dd3d11=disabled -Ddovi=enabled -Dlibdovi=disabled
  -Ddemos=false -Dtests=false`), and `src/vulkan/stubs.c` is omitted during the
  build so no external Vulkan headers are required. This keeps the shipped
  runtime to 16 dynamic libraries and excludes `libshaderc_shared`,
  `libvulkan`, and `liblcms2`.

## 5. Reproducible Build Inputs

- Third-party source trees and compiled products are build artifacts and must
  not be committed to Git.
- Repository-owned manifests and scripts must pin source URLs and SHA-256
  values, download into a disposable build directory, and stage into one
  explicit media runtime prefix.
- `Package.swift` must consume one complete media runtime root. It must not mix
  headers and libraries from different roots and must not silently fall back to
  `/opt/homebrew` or `/private/tmp`.
- An explicit environment override may be retained for CI or diagnostics, but
  it must pass completeness checks before use.

## 6. Dynamic Library Layout

All shipped non-system dynamic libraries belong in:

```text
CueSeeker.app/Contents/Frameworks/
```

Rules:

- Each library install ID must be `@rpath/<versioned-library-name>`.
- Dependencies between bundled libraries must use `@rpath`.
- The main executable, `Contents/Helpers/ffmpeg`, and every bundled `.dylib`
  under `Contents/Frameworks/` may retain only `@loader_path` or
  `@executable_path/../Frameworks` `LC_RPATH` entries inside the `.app` bundle
  (staged `$PREFIX/bin/ffmpeg` may additionally keep `@executable_path/../lib`
  so it can run directly from the staging prefix during verification and local
  development, whereas staged `.dylib` files must never carry build-directory
  or external `LC_RPATH` entries).
- Runtime artifacts must not contain references to Homebrew, `/private/tmp`,
  the repository, or a build workspace in install names, linked dependencies,
  or `LC_RPATH` load commands.
- macOS system frameworks and libraries under `/System/Library` and `/usr/lib`
  remain system dependencies and must not be copied into the app.

## 7. App Bundle

The local package layout is:

```text
CueSeeker.app/
  Contents/
    Info.plist
    MacOS/CueSeeker
    Frameworks/<media runtime dylibs>
    Helpers/ffmpeg
    Resources/ThirdPartyLicenses/<license notices>
```

The final bundle identifier is `com.cueseeker.app`. Application data remains
independent of this identifier and is symmetrically isolated by build
configuration: Release builds use preferences suite `com.cueseeker.release`,
`~/Library/Application Support/CueSeeker/release/`, and
`~/Library/Caches/CueSeeker/release/`; Debug builds use preferences suite
`com.cueseeker.debug`, `~/Library/Application Support/CueSeeker/debug/`, and
`~/Library/Caches/CueSeeker/debug/`. Logs remain under
`~/Library/Application Support/CueSeeker/logs/release/` and
`~/Library/Application Support/CueSeeker/logs/debug/`. Each build environment
maintains its own exclusive file lock (`CueSeeker.instance.lock`) inside its
Application Support subdirectory so Release and Debug can run concurrently
while duplicate launches within the same environment activate the running
window and exit. A future bundle identifier change requires the release-rule
review described in `docs/engineering/07_release_rules.md`.

The packaging workflow must support ad-hoc signing for local validation. A
future distribution identity may be supplied without rebuilding the media
runtime. Before code signing, `scripts/package_macos_app.sh` strips all
disallowed `LC_RPATH` entries (everything except `@loader_path` and
`@executable_path/../Frameworks`) and runs `strip -x` on
`Contents/MacOS/CueSeeker`, `Contents/Helpers/ffmpeg`, and every bundled
`.dylib` under `Contents/Frameworks/` to remove unexported local symbols.
Nested dylibs are signed individually before the executable and the outer app;
`codesign --deep` must not be used as a substitute for ordered signing.

## 8. Verification Gates

Before accepting a packaged runtime:

- Verify the main executable, `ffmpeg` helper, and every `.dylib` are `arm64`
  only and carry `LC_BUILD_VERSION` `minos == 13.0`.
- Recursively inspect install IDs, linked dependencies, and `LC_RPATH` entries
  on the main executable, `ffmpeg` helper, and every `.dylib`.
- Reject forbidden absolute paths, non-bundle `LC_RPATH` entries, unresolved
  non-system dependencies, and forbidden unused libraries
  (`libshaderc_shared*`, `libvulkan*`, `liblcms2*`) in both
  `scripts/verify_macos_media_runtime.sh` and
  `scripts/verify_macos_app_bundle.sh`.
- Verify the app code signature after packaging.
- Verify that FFmpeg records `CONFIG_LIBDAV1D_DECODER=yes`, exposes the
  `libdav1d` decoder, and links `libavcodec` to the bundled `libdav1d` through
  `@rpath`.
- Build and test CueSeeker against the controlled runtime.
- Decode an AV1 sample through the same scaled RGB-frame and JPEG extraction
  commands used by automatic cover generation.
- Re-run the patched Matroska attachment/subtitle open-stall samples.
- Exercise representative H.264, HEVC, VP9, AV1, AAC, Opus, seek, and ASS
  subtitle rendering workflows when samples are available.
- Perform final acceptance on an Apple Silicon Mac without Homebrew, FFmpeg, or
  libass installed.

## 9. Licensing Artifacts

- The FFmpeg configuration must remain LGPL-compatible and must not enable GPL
  or nonfree components.
- The app must ship applicable third-party license notices.
- The exact FFmpeg source archive, CueSeeker patch, and build instructions used
  for a distributed binary must be retained so corresponding source can be
  provided.
- License compliance verification is required before a friend-distribution or
  formal-release artifact is published.
