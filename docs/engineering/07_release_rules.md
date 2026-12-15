# Release Rules

Status: Active

## 1. Purpose

This document defines versioning, signing, notarization, sandboxing, database upgrade safety, and release checklist rules for CueSeeker. Detailed `arm64` `FFmpeg` / `libass` binary runtime and `.app` bundle layout rules live in `docs/engineering/09_macos_media_runtime_and_packaging.md`.

## 2. Identity, Environment Isolation & Versioning

- **Bundle identifier**: `com.cueseeker.app` (URL scheme `cueseeker`, verified during packaging).
- **Build-environment storage isolation**: Preferences suites (`com.cueseeker.{release,debug}`), `Application Support`, `Caches`, `logs`, and single-instance locks (`CueSeeker.instance.lock`) remain strictly isolated between Release and Debug builds independent of `CFBundleIdentifier`.
- **Versioning**: Every formal release carries an explicit marketing version, build identifier, and Git tag mapped to a clean committed source revision; never mix version bumps with unrelated feature edits.
- **Release naming & distribution artifacts**:
  - Git tag: `vX.Y.Z` (matching `CFBundleShortVersionString` `X.Y.Z`).
  - GitHub Release title: `CueSeeker vX.Y.Z`.
  - Distributable DMG asset: `CueSeeker-X.Y.Z-arm64.dmg` (mounted volume name stays `CueSeeker` and bundled app stays `CueSeeker.app`; `scripts/release_macos_app.sh` clears stale `CueSeeker*.dmg` files in the output directory before creating the new image).
  - Update manifest asset: fixed `latest.json` whose default `url` targets `https://github.com/weiyunjun/cueseeker/releases/download/vX.Y.Z/CueSeeker-X.Y.Z-arm64.dmg` (overridable via `CUESEEKER_UPDATE_DOWNLOAD_URL` for local testing), paired with `RELEASE_NOTES.md`.

## 3. Signing, Notarization & Sandboxing

- **Sandboxing**: App Sandbox is disabled per ADR-0004 for local development and direct-distribution builds. Enabling App Sandbox or changing entitlements requires explicit owner approval, security-scoped bookmark verification, and updated release documentation.
- **Bundled runtime & signing**: Shipped builds package only LGPL/permissive `arm64` dynamic libraries (`FFmpeg`, `libdav1d`, `libmp3lame`, `libsmb2`, `libnfs`, `libass` with `CoreText` system-font provider) under `Contents/Frameworks/`, strip local symbols (`strip -x`), sign nested dylibs and `Contents/Helpers/ffmpeg` individually in dependency order before signing the outer `.app` (never `codesign --deep`), and ship third-party license notices under `Contents/Resources/ThirdPartyLicenses/`.
- **Graceful ASS degradation**: Subtitle rendering errors must never block video playback in release builds.

## 4. Release Verification Checklist

Before tagging or distributing a formal release, verify:

1. Version, build identifier, `Info.plist` bundle ID (`com.cueseeker.app`), and `cueseeker` URL scheme are set on a clean committed tree (`scripts/verify_macos_app_bundle.sh` and `scripts/verify_macos_media_runtime.sh` pass).
2. `arm64` Mach-O architecture, `macOS 13.0` minimum OS version, `@rpath` linkage (zero Homebrew/workspace path leaks), and code signatures pass verification.
3. Relevant headless pure-logic suites, fresh SQLite schema creation (`0 -> latest`), and forward migration from the previous released schema pass while preserving durable `Library` and `Excerpt` state.
4. Representative local and remote folder indexing, Search, Excerpt, Anki export, and H.264/HEVC/VP9/AV1 + `.srt`/`.ass` playback workflows pass manual acceptance on an Apple Silicon Mac without relying on Homebrew runtime libraries.
5. `docs/changelog.md` and third-party license artifacts are up to date before creating the release tag.
