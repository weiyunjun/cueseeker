# 版本

main

# 关联设计

- docs/human/design/workbench/Settings and Localization.md

# 需求描述

面向 `0.1.1` 正式版本发布，将应用版本号由 `0.1.0` 升级至 `0.1.1`、内部构建号由 `1` 递增至 `2`（同步更新未打包开发态默认兜底版本号），并在仓库根目录三语更新日志中新增 `## 0.1.1` 章节，供正式发布打包流程自动合成静态更新清单 `latest.json` 与发版说明 `RELEASE_NOTES.md`。本需求不涉及数据库结构变更。

## 1. 版本号与构建号更新

- 应用对外版本号由 `0.1.0` 更新为 `0.1.1`，内部构建号由 `1` 递增为 `2`。
- 未打包运行时的默认兜底版本号同步更新为 `0.1.1`，默认兜底构建号同步更新为 `2`。

## 2. 根目录三语更新日志新增 `0.1.1` 章节

在仓库根目录 `CHANGELOG.md`（英文）、`CHANGELOG.zh-Hans.md`（简体中文）与 `CHANGELOG.zh-Hant.md`（繁体中文）的 `## 0.1.0` 章节上方新增 `## 0.1.1` 章节，保留原 `## 0.1.0` 章节内容不变。正文采用纯文本列表，确保应用内「版本更新」纯文本弹窗与发版说明排版一致：

| 文件名 | 新增版本标题 | `0.1.1` 正文内容 |
| :--- | :--- | :--- |
| `CHANGELOG.md` | `## 0.1.1` | `- Fixed an issue where copied tables pasted into Markdown note apps had an extra blank header row.`<br>`- Added onboarding instructions on the Files page explaining video and subtitle pairing rules when no folders have been added yet.` |
| `CHANGELOG.zh-Hans.md` | `## 0.1.1` | `- 修复复制表格粘贴到 Markdown 笔记应用时，表头上方多出一行空白表头的问题。`<br>`- 尚未添加任何文件夹时，在“文件”页面新增视频与字幕配对规则说明文字。` |
| `CHANGELOG.zh-Hant.md` | `## 0.1.1` | `- 修復複製表格貼上到 Markdown 筆記應用時，表頭上方多出一行空白表頭的問題。`<br>`- 尚未加入任何資料夾時，在「檔案」頁面新增影片與字幕配對規則說明文字。` |

## 3. 防退步与不改动边界

1. 不改动任何应用业务逻辑、界面交互、数据库结构、底层媒体运行时与第三方许可证内容。
2. 不改动三份根目录更新日志中既有的 `## 0.1.0` 章节、三语 `README` 文件与工程变更日志。

# 验收标准

1. **版本号与构建号校验**：应用包对外版本号为 `0.1.1`、构建号为 `2`，未打包开发态默认兜底值同步为 `0.1.1` 与 `2`；打开 `Settings -> About` 确认第 1 行软件版本显示 `0.1.1`。
2. **三语更新日志与发布产物校验**：确认仓库根目录 `CHANGELOG.md`、`CHANGELOG.zh-Hans.md`、`CHANGELOG.zh-Hant.md` 均按从新到旧包含 `## 0.1.1` 与原样保留的 `## 0.1.0` 章节；执行正式发布打包后，`latest.json` 顶层版本为 `0.1.1` 且 `releases` 按顺序包含 `0.1.1` 与 `0.1.0` 三语记录，`RELEASE_NOTES.md` 仅输出 `0.1.1` 英文正文及简/繁两个默认折叠块。
3. **旧版应用内更新校验**：从 `0.1.0` 应用点击 `Settings -> About -> 检查更新`，确认检测到 `0.1.1` 并在「版本更新」对话框按当前应用语言完整展示对应单语纯文本更新日志（不带额外版本小标题）。
