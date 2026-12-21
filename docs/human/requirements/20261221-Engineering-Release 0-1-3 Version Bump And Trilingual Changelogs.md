# 版本

main

# 关联设计

- docs/human/design/workbench/Settings and Localization.md

# 需求描述

面向 `0.1.3` 正式版本发布，将应用版本号由 `0.1.2` 升级至 `0.1.3`、内部构建号由 `3` 递增至 `4`（同步更新未打包开发态默认兜底版本号与构建号），并在仓库根目录三语更新日志中新增 `## 0.1.3` 章节，供正式发布打包流程自动合成静态更新清单 `latest.json` 与发版说明 `RELEASE_NOTES.md`。本需求不涉及数据库结构变更。

## 1. 版本号与构建号更新

- 应用对外版本号由 `0.1.2` 更新为 `0.1.3`，内部构建号由 `3` 递增为 `4`。
- 未打包运行时的默认兜底版本号同步更新为 `0.1.3`，默认兜底构建号同步更新为 `4`。

## 2. 根目录三语更新日志新增 `0.1.3` 章节

在仓库根目录 `CHANGELOG.md`（英文）、`CHANGELOG.zh-Hans.md`（简体中文）与 `CHANGELOG.zh-Hant.md`（繁体中文）的 `## 0.1.2` 章节上方新增 `## 0.1.3` 章节，保留既有 `## 0.1.2`、`## 0.1.1` 与 `## 0.1.0` 章节内容不变。正文采用纯文本列表，确保应用内「版本更新」纯文本弹窗与发版说明排版一致：

### `CHANGELOG.md`（`## 0.1.3`）

- Added an “Add Cues” option in excerpt lists to batch-add cues in order by pasting links, text, or tables containing cue deep links.
- Added a “Quick Save to Excerpt List” shortcut (unassigned by default) to save the current cue directly to the first excerpt list during cue queue playback.
- Fixed an issue where playback paused at the end of a video instead of advancing to the next video when “Auto Play Next Video” was enabled.
- Fixed an issue with HEVC videos where seeking within a video or resuming after cue auto-pause could cause video frames to rewind, briefly flash old frames, or go out of sync with audio.
- Fixed an issue on the empty Files page where the indexing status indicator overlapped with the “Add Folder” button when adding the first folder.
- Fixed an issue where deleting the last excerpt list after removing the last folder failed to immediately show the no-folder prompt in Excerpts and Recent Excerpt Lists (or briefly showed a blank state or deleted card).

### `CHANGELOG.zh-Hans.md`（`## 0.1.3`）

- 在摘录集页面新增“添加台词”功能，支持粘贴包含台词深度链接的链接、文本或表格，按顺序批量添加到当前摘录集。
- 新增“快速保存到摘录集”快捷键（默认未绑定），在台词队列播放时可一键将当前台词保存到排在首位的摘录集。
- 修复开启“自动播放下一个视频”后，视频自然播放结束时停留在末尾暂停、未自动切换至下一个视频的问题。
- 修复播放 HEVC 视频时，在视频内跳转或在台词自动暂停后继续播放，可能出现画面倒回重播、旧画面瞬闪或音画不同步的问题。
- 修复尚未添加任何文件夹时，在“文件”页面添加首个文件夹的索引状态提示与“添加文件夹”按钮重叠的问题。
- 修复移除最后一个文件夹后，再删除最后一个摘录集时，“摘录”及“最近摘录集”未立即显示无文件夹引导（或短暂出现空白、已删除卡片闪现）的问题。

### `CHANGELOG.zh-Hant.md`（`## 0.1.3`）

- 在摘錄集頁面新增「加入台詞」功能，支援貼上包含台詞深度連結的連結、文字或表格，依序批次加入到目前的摘錄集。
- 新增「快速儲存到摘錄集」快速鍵（預設未指定），在台詞佇列播放時可一鍵將目前台詞儲存到排在首位的摘錄集。
- 修復開啟「自動播放下一部影片」後，影片自然播放結束時停留在結尾暫停、未自動切換至下一部影片的問題。
- 修復播放 HEVC 影片時，在影片內跳轉或在台詞自動暫停後繼續播放，可能出現畫面倒退重播、舊畫面閃現或影音不同步的問題。
- 修復尚未加入任何資料夾時，在「檔案」頁面加入第一個資料夾的索引狀態提示與「加入資料夾」按鈕重疊的問題。
- 修復移除最後一個資料夾後，再刪除最後一個摘錄集時，「摘錄」與「最近摘錄集」未立即顯示無資料夾引導（或短暫出現空白、已刪除卡片閃現）的問題。

## 3. 防退步与不改动边界

1. 不改动任何应用业务逻辑、界面交互、数据库结构、底层媒体运行时与第三方许可证内容。
2. 不改动三份根目录更新日志中既有的 `## 0.1.2`、`## 0.1.1` 与 `## 0.1.0` 章节、三语 `README` 文件与工程变更日志。

# 验收标准

1. **版本号与构建号校验**：应用包对外版本号为 `0.1.3`、构建号为 `4`，未打包开发态默认兜底值同步为 `0.1.3` 与 `4`；打开 `Settings -> About` 确认第 1 行软件版本显示 `0.1.3`。
2. **三语更新日志与发布产物校验**：确认仓库根目录 `CHANGELOG.md`、`CHANGELOG.zh-Hans.md`、`CHANGELOG.zh-Hant.md` 均按从新到旧包含 `## 0.1.3` 与原样保留的 `## 0.1.2`、`## 0.1.1`、`## 0.1.0` 章节；执行正式发布打包后，安装包为 `CueSeeker-0.1.3-arm64.dmg`，`latest.json` 顶层版本为 `0.1.3` 且 `releases` 按顺序包含 `0.1.3`、`0.1.2`、`0.1.1`、`0.1.0` 三语记录，`RELEASE_NOTES.md` 仅输出 `0.1.3` 英文正文及简/繁两个默认折叠块。
3. **旧版应用内更新校验**：从 `0.1.2` 应用点击 `Settings -> About -> 检查更新`，确认检测到 `0.1.3` 并在「版本更新」对话框按当前应用语言完整展示对应单语纯文本更新日志（不带额外版本小标题）；从 `0.1.1` 或更早版本检查更新时按从新到旧分段汇总展示对应跨版本更新日志。
