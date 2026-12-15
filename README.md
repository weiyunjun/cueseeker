<p align="center">
  <img src="assets/brand/logo.png" alt="CueSeeker" width="120">
</p>

<h1 align="center">CueSeeker</h1>

<p align="center">
  <a href="https://github.com/weiyunjun/cueseeker/releases"><img src="https://img.shields.io/github/v/release/weiyunjun/cueseeker?logo=github" alt="Release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple&logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-555555" alt="Apple Silicon">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/weiyunjun/cueseeker" alt="License"></a>
</p>

<p align="center">
  English | <a href="README.zh-Hans.md">简体中文</a> | <a href="README.zh-Hant.md">繁體中文</a>
</p>

<p align="center">
  <a href="https://github.com/weiyunjun/cueseeker/releases">Download Latest</a> | <a href="https://github.com/weiyunjun/cueseeker/issues">Issues & Feedback</a>
</p>

## Overview

CueSeeker is a fully offline productivity tool centered around subtitle search and queue playback. Deeply optimized for complex subtitle formats (ASS/SSA), it offers streamlined interactive workflows and deep links, making it well-suited for language learning, knowledge management, and similar workflows.

## Table of Contents

- [System Requirements](#system-requirements)
- [Core Features & Interactions](#core-features--interactions)
- [Supported Features](#supported-features)
- [Quick Start](#quick-start)
- [Build from Source](#build-from-source)
- [Acknowledgments](#acknowledgments)
- [Third-Party Dependencies](#third-party-dependencies)
- [License](#license)

## System Requirements

macOS 13+, Apple Silicon only.

## Core Features & Interactions

**Fast Search**: Search subtitles across your entire library. Returns 78000 results in ~650 ms (full result loading time; tested on `M4 MacBook Air + macOS 15.5`).

<img src="assets/screenshots/search.png" alt="Fast Search" width="720">

**Queue Playback**: Clicking a cue in Search results or an Excerpt List automatically starts queue playback for the entire list. With Auto Pause and Auto Switch options, you can play through all cues hands-free or freely view the context before and after any line.

<img src="assets/screenshots/queue-playback.png" alt="Queue Playback" width="460">

**Batch Table Actions**: Batch export cues as Anki cards, copy formatted table contents, or copy cue deep links.

<img src="assets/screenshots/batch-actions.png" alt="Batch Table Actions" width="720">

**Playback Overlay**: View and interact with current or queued cues while watching a video.

<img src="assets/screenshots/playback-overlay.png" alt="Playback Overlay" width="720">

**Collage**: WYSIWYG subtitle collage inside the player—quickly stitch frames with subtitles into a long image.

<img src="assets/screenshots/collage.png" alt="Collage" width="720">

**Command Panel**: Easily search your library or return to Recent Videos and Recent Excerpt Lists while watching a video.

<img src="assets/screenshots/command-panel.png" alt="Command Panel" width="480">

**Excerpt Lists**: Save cues into lists for easy review.

**Deep Links**: Supports deep links for both individual cues and search queries—click a link to jump straight to the result.

**Keyboard Shortcuts**: Covers most actions across the app, with full keybinding customization.

**Task Management**: Dedicated Tasks panel to monitor indexing progress, Anki export progress, and historical logs.

<p>
  <img src="assets/screenshots/task-panel-1.png" alt="Task Management 1" width="400">&nbsp;&nbsp;<img src="assets/screenshots/task-panel-2.png" alt="Task Management 2" width="400">
</p>

## Supported Features

| Category | Details |
| :--- | :--- |
| Runtime | Fully offline capable; sends no data |
| Supported Directories | Local folders, WebDAV, SMB, FTP, NFS |
| External Subtitles | ASS, SSA, SRT, VTT (external subtitles only; embedded subtitles are not supported) |
| Deep Subtitle Adaptation | 1. Automatically groups concurrent cues on the same timeline for side-by-side original and translation viewing<br>2. Detects language per ASS `Style` during indexing for high accuracy and language-based cue filtering<br>3. Reorders ASS/SSA cues during indexing based on timeline and on-screen layout for natural reading order<br>4. Filters out pure effect lines during indexing<br>5. Loads subtitles in segments for smooth rendering during rapid cue switching<br>6. Customizable styling for SRT and VTT subtitles |
| Video Formats | MKV, MP4, WebM, MOV, AVI, FLV, TS, M2TS, MTS, M4V<br>RMVB, RM, WMV, MPG, MPEG, VOB, ASF, F4V, OGV, 3GP |
| HDR Support | HDR10, HDR10+, HLG, Dolby Vision |
| Filtering | 1. Filter cues by duration, character count, cue language, watch status, and folder<br>2. Live result counts for every filter option |
| Sorting | 1. Search: default, duration, character count<br>2. Library: default, date added, video count, subtitle count<br>3. Excerpt Lists: last edited, date created<br>4. Excerpt Cues: date added, duration, character count |
| Library | 1. Folder-based organization with automatic video cover generation during indexing<br>2. Folder search<br>3. Detailed metadata inspection for folders, videos, and subtitles |
| Playback | 1. Playback progress is recorded only when watching from Library, Recent Videos, or Files<br>2. Manually update watch status for flexible tracking |
| Accessibility & Controller | 1. Full keyboard accessibility support<br>2. Full controller accessibility support (currently supports PS5 DualSense only; more controllers planned in future updates) |

## Quick Start

### 1. Add and Index Folders
- Adding a local or remote folder to the Library automatically triggers indexing. Whenever files change or subtitles are edited, simply re-index to update.
- Each folder only scans and matches videos and external subtitles directly inside that folder (subfolders are not counted together). All folders with valid content are presented flat at the same level in `Library`.
- Naming match & sorting: Videos and external subtitles are paired when their names are identical after removing up to 2 trailing extensions (e.g., `It's MyGO!!!!![01].mp4` matches `It's MyGO!!!!![01].scjp.ass` or `It's MyGO!!!!![01].srt`). Paired files are then automatically grouped and sorted in ascending alphanumeric order.

### 2. Common Entry Points
- Press `Enter` during playback to open the Playback Overlay.
- Press `K` during playback to open the Command Panel.

### 3. Deep Links
- Search query: `cueseeker://search?q=${keyword}`.
- Play cue: `cueseeker://cue?id=${CueID}`. Available via **Copy Cue Deep Link** or **Copy Cue Group Deep Link** in the menu, or **Copy Deep Links** in batch selection mode.

## Build from Source

Prerequisites: macOS 13+ (Apple Silicon), Xcode 16+ / Command Line Tools, and system built-in `python3`.

```bash
# 1. Build the media runtime (first time only)
./scripts/build_macos_media_runtime.sh

# 2. Run locally
cd apps/macos-native && swift run CueSeeker

# 3. Package standalone app (output at .build/distribution/CueSeeker.app)
./scripts/package_macos_app.sh
```

## Acknowledgments

- **Fansub & Game Fan-Translation Groups**: It is thanks to everyone's dedication and passion that this project was made possible and continues to be meaningful to maintain.
- **Bilibili It's MyGO!!!!! & Ave Mujica Fan Creator Community**: I love MyGO, and I love all you guys!
- ***Metaphor: ReFantazio***: Thank you for the wonderful memories—my heart still lingers in that autumn of 2024.
- **My Family**: For the endless encouragement and support throughout this development journey.
- **[shadcn/ui](https://ui.shadcn.com/)**: A clean and elegant open-source UI component library.

## Third-Party Dependencies

- **Media & Subtitles**: [FFmpeg](https://ffmpeg.org/), [libass](https://github.com/libass/libass), [libplacebo](https://code.videolan.org/videolan/libplacebo), [dav1d](https://code.videolan.org/videolan/dav1d), [LAME](https://lame.sourceforge.io/)
- **Network Protocols**: [libsmb2](https://github.com/sahlberg/libsmb2), [libnfs](https://github.com/sahlberg/libnfs)
- **Icons**: [Phosphor Icons](https://phosphoricons.com/)

## License

This project is licensed under the [MIT License](LICENSE).
