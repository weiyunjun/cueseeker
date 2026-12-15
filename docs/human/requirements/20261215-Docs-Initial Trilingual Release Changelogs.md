# 版本

main

# 关联设计

- docs/human/design/workbench/Settings and Localization.md

# 需求描述

面向 `0.1.0` 首个正式版发布，在仓库根目录新增并纳管三语更新日志文件 `CHANGELOG.md`（英文）、`CHANGELOG.zh-Hans.md`（简体中文）与 `CHANGELOG.zh-Hant.md`（繁体中文），记录 `## 0.1.0` 首发版本说明，供正式发布打包流程自动合成静态更新清单 `latest.json` 与发版说明 `RELEASE_NOTES.md`，并作为后续版本跨版本升级日志汇总的初始基线。本需求不涉及数据库结构变更。

## 1. 根目录三语更新日志规格

三份文件均置于仓库根目录，统一以 `# Changelog` 为一级标题、`## 0.1.0` 为首发版本二级标题，正文与对应语言 README 的项目简介严格一致：

| 文件名 | 版本标题 | `0.1.0` 正文内容 |
| :--- | :--- | :--- |
| `CHANGELOG.md` | `## 0.1.0` | `CueSeeker is a fully offline productivity tool centered around subtitle search and queue playback. Deeply optimized for complex subtitle formats (ASS/SSA), it offers streamlined interactive workflows and deep links, making it well-suited for language learning, knowledge management, and similar workflows.` |
| `CHANGELOG.zh-Hans.md` | `## 0.1.0` | `字幕求索是一个以搜索字幕、队列播放字幕为核心的、全功能离线可用的效率工具，为复杂格式字幕（ASS/SSA）深度优化，支持多种便捷交互操作，支持深度链接，适合语言学习、知识管理等场景。` |
| `CHANGELOG.zh-Hant.md` | `## 0.1.0` | `字幕求索是一款以搜尋字幕、佇列播放字幕為核心，且全功能離線可用的效率工具，針對複雜格式字幕（ASS/SSA）深度最佳化，支援多種便捷互動操作與深度連結，適合語言學習、知識管理等場景。` |

## 2. 防退步与不改动边界

1. 不改动任何应用业务逻辑、界面表现与既有设置页交互。
2. 不改动 `README.md`、`README.zh-Hans.md`、`README.zh-Hant.md` 及其他既有文档内容。

# 验收标准

1. **三语更新日志文件一致性**：确认仓库根目录存在 `CHANGELOG.md`、`CHANGELOG.zh-Hans.md`、`CHANGELOG.zh-Hant.md`，三份文件均包含非空 `## 0.1.0` 章节，且正文与对应语言 README 的项目简介逐字一致。
2. **正式发布清单与发版说明产物校验**：基于上述三语更新日志与已签名公证的 `0.1.0` 磁盘镜像生成发布产物，确认 `latest.json` 的顶层 `version` 为 `0.1.0`、`url` 指向正式 `v0.1.0` 镜像下载链接、`size` 与 `sha256` 与磁盘镜像完全一致，`releases` 首项完整包含三语 `0.1.0` 说明；同时确认 `RELEASE_NOTES.md` 顶部直接展示英文说明，下方依次附带 `简体中文` 与 `繁體中文` 两个默认收起的 `<details>` 折叠块。
