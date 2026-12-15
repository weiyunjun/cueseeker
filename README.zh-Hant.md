<p align="center">
  <img src="assets/brand/logo.png" alt="字幕求索" width="120">
</p>

<h1 align="center">字幕求索</h1>

<p align="center">
  <a href="https://github.com/weiyunjun/cueseeker/releases"><img src="https://img.shields.io/github/v/release/weiyunjun/cueseeker?logo=github" alt="Release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple&logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-555555" alt="Apple Silicon">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/weiyunjun/cueseeker" alt="License"></a>
</p>

<p align="center">
  <a href="README.md">English</a> | <a href="README.zh-Hans.md">简体中文</a> | 繁體中文
</p>

<p align="center">
  <a href="https://github.com/weiyunjun/cueseeker/releases">下載最新版</a> | <a href="https://github.com/weiyunjun/cueseeker/issues">問題回報</a>
</p>

## 專案簡介

字幕求索是一款以搜尋字幕、佇列播放字幕為核心，且全功能離線可用的效率工具，針對複雜格式字幕（ASS/SSA）深度最佳化，支援多種便捷互動操作與深度連結，適合語言學習、知識管理等場景。

## 目錄

- [系統需求](#系統需求)
- [核心功能與互動](#核心功能與互動)
- [支援特性](#支援特性)
- [快速上手](#快速上手)
- [從原始碼建置](#從原始碼建置)
- [致謝](#致謝)
- [第三方相依套件](#第三方相依套件)
- [開源授權](#開源授權)

## 系統需求

macOS 13+，僅支援 Apple Silicon。

## 核心功能與互動

**高速搜尋**：全庫搜尋字幕內容。實測回傳 78000 筆結果約 650 ms（完整載入搜尋結果時間，測試環境：`M4 MacBook Air + macOS 15.5`）。

<img src="assets/screenshots/search.png" alt="高速搜尋" width="720">

**佇列播放**：點擊搜尋結果或摘錄集中的台詞，自動進入包含完整列表的佇列播放。提供自動暫停與自動切換選項，可全自動播放台詞內容，也能檢視台詞前後脈絡。

<img src="assets/screenshots/queue-playback.png" alt="佇列播放" width="460">

**表格批次操作**：批次匯出台詞為 Anki 卡片、批次拷貝表格內容、批次拷貝台詞深度連結。

<img src="assets/screenshots/batch-actions.png" alt="表格批次操作" width="720">

**台詞卷軸**：觀看影片時，檢視與操作目前台詞或佇列台詞。

<img src="assets/screenshots/playback-overlay.png" alt="台詞卷軸" width="720">

**長截圖**：播放頁內所見即所得，快速拼接包含台詞的長圖。

<img src="assets/screenshots/collage.png" alt="長截圖" width="720">

**指令面板**：觀看影片時也能輕鬆搜尋、回到最近影片或最近摘錄集進度。

<img src="assets/screenshots/command-panel.png" alt="指令面板" width="480">

**摘錄集**：摘錄台詞，方便回顧。

**深度連結**：支援台詞與搜尋詞的深度連結，點擊連結即可檢視結果。

**快速鍵**：涵蓋大部分操作，全部支援鍵盤自訂改鍵。

**任務管理**：獨立任務面板，檢視索引進度、Anki 匯出進度與歷史日誌。

<p>
  <img src="assets/screenshots/task-panel-1.png" alt="任務管理1" width="400">&nbsp;&nbsp;<img src="assets/screenshots/task-panel-2.png" alt="任務管理2" width="400">
</p>

## 支援特性

| 類別 | 詳情 |
| :--- | :--- |
| 執行方式 | 全功能離線可用，不傳送任何資料 |
| 支援目錄 | 本機資料夾、WebDAV、SMB、FTP、NFS |
| 外掛字幕 | ASS、SSA、SRT、VTT（僅支援外掛字幕，不支援內嵌字幕） |
| 字幕深度適配 | 1. 自動聚合同一時間軸的多條台詞，方便對照原文與翻譯<br>2. 索引時分組判斷不同 Style 的語言，準確率高並提供依語言篩選台詞功能<br>3. 索引階段根據時間軸與畫面位置關係，重排 ASS / SSA 字幕順序，方便閱讀<br>4. 索引時過濾純特效內容<br>5. 分段載入字幕，確保高速切換時流暢顯示<br>6. SRT、VTT 字幕樣式設定 |
| 影片格式 | MKV, MP4, WebM, MOV, AVI, FLV, TS, M2TS, MTS, M4V<br>RMVB, RM, WMV, MPG, MPEG, VOB, ASF, F4V, OGV, 3GP |
| HDR 支援 | HDR10、HDR10+、HLG、杜比視界 |
| 篩選 | 1. 依時長、字元數、台詞語言、觀看狀態、資料夾篩選台詞<br>2. 即時顯示每個選項的數量 |
| 排序 | 1. 搜尋支援預設、時長、字元數排序<br>2. 媒體庫支援預設、入庫時間、影片數量、字幕數量排序<br>3. 摘錄集支援編輯時間、建立時間排序<br>4. 摘錄集台詞支援加入時間、時長、字元數量排序 |
| 媒體庫 | 1. 以資料夾為單位，索引階段自動產生影片封面<br>2. 支援搜尋資料夾<br>3. 支援檢視資料夾、影片與字幕詳情 |
| 播放 | 1. 從媒體庫、最近影片、檔案入口觀看影片，才會記錄播放進度<br>2. 支援手動修改播放狀態，彈性管理 |
| 輔助使用與手把支援 | 1. 完整支援鍵盤輔助使用功能<br>2. 完整支援手把輔助使用功能（目前僅支援 DS5 手把，後續更新支援更多手把） |

## 快速上手

### 1. 新增並索引資料夾
- 將本機或遠端資料夾加入媒體庫後會自動索引；目錄檔案變動或修改字幕後，再次索引即可更新。
- 每個資料夾僅統計並配對本層內的影片與外掛字幕（不統計子資料夾）；所有包含有效內容的資料夾會在 `Library` 中以同一層級平鋪呈現。
- 命名配對與排序：去掉最多 2 級副檔名後名稱完全相同即可配對（例如 `It's MyGO!!!!![01].mp4` 可配對 `It's MyGO!!!!![01].scjp.ass` 或 `It's MyGO!!!!![01].srt`）。隨後依已配對的檔名自動進行分組排序（依數字與字母從小到大排序）。

### 2. 常用入口
- 播放中按 `Enter` 開啟播放浮層。
- 播放中按 `K` 開啟指令面板。

### 3. 深度連結
- 搜尋關鍵字：`cueseeker://search?q=${keyword}`。
- 播放字幕：`cueseeker://cue?id=${CueID}`。可透過選單項目的「拷貝台詞深度連結」、「拷貝台詞組深度連結」，或在批次模式下點選「拷貝深度連結」取得。

## 從原始碼建置

前置需求：macOS 13+（Apple Silicon）、Xcode 16+ / Command Line Tools、系統內建 `python3`。

```bash
# 1. 建置媒體執行階段（僅首次需要）
./scripts/build_macos_media_runtime.sh

# 2. 本機執行
cd apps/macos-native && swift run CueSeeker

# 3. 打包獨立應用程式（產物位於 .build/distribution/CueSeeker.app）
./scripts/package_macos_app.sh
```

## 致謝

- **字幕組與漢化組**：因為有大家的努力，這個專案才有了建置的可能和維護的意義。
- **嗶哩嗶哩 It's MyGO!!!!! & Ave Mujica 二創社群**：我喜歡 MyGO，還有大家！
- **暗喻幻想**：謝謝你帶給我的美好回憶，我仍然被困在 2024 年的那個秋天。
- **我的家人**：感謝開發旅程中的鼓勵與支持。
- **[shadcn/ui](https://ui.shadcn.com/)**：簡潔、優雅的開源 UI 元件庫。

## 第三方相依套件

- **影音與字幕**：[FFmpeg](https://ffmpeg.org/)、[libass](https://github.com/libass/libass)、[libplacebo](https://code.videolan.org/videolan/libplacebo)、[dav1d](https://code.videolan.org/videolan/dav1d)、[LAME](https://lame.sourceforge.io/)
- **網路協定**：[libsmb2](https://github.com/sahlberg/libsmb2)、[libnfs](https://github.com/sahlberg/libnfs)
- **圖示**：[Phosphor Icons](https://phosphoricons.com/)

## 開源授權

本專案基於 [MIT License](LICENSE) 開源。
