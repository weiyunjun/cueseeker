# 版本

main

# 关联设计

- docs/human/design/ui/UI Layouts - Workbench.md
- docs/human/design/workbench/Settings and Localization.md

# 需求描述

## 1. 根目录三语 README 重构与视觉资产更新

面向首个正式版本发布，重构仓库根目录 `README.md`（英文主文档）、`README.zh-Hans.md`（简体中文）与 `README.zh-Hant.md`（繁体中文）的内容结构与配套图片资产：

1. **三语文档同步重构**：顶部由固定横幅改为「纯图形应用 Logo + 对应语言文字标题 + 状态徽章 + 三语切换 + 下载与反馈入口」；正文统一组织为「项目简介、目录（紧跟项目简介下方，采用竖排无序列表覆盖后续全部 8 个二级章节）、系统要求、核心功能与交互（配英文界面截图）、支持特性表、快速上手、精简源码构建步骤、致谢、精简第三方依赖、单句开源协议」，确保三语内容逐节对齐且目录锚点准确可跳转。
2. **截图排版控宽与资产更新**：新增由应用图标导出的品牌 Logo 图（`assets/brand/logo.png`）及 7 张英文界面功能截图（`assets/screenshots/` 下队列播放、表格批量操作、台词卷轴、长截图、命令面板与 2 张任务管理截图），保留原图分辨率并按界面形态统一设置展示宽度——整窗截图（表格批量操作、台词卷轴、长截图）为 `720 px`，命令面板弹窗为 `480 px`，队列播放局部控制条为 `460 px`，两张任务管理弹窗截图各 `400 px` 并排展示；同时清理已被替代且不再引用的旧版品牌横幅（`assets/brand/banner-en.png`、`assets/brand/banner-zh.png`）。

## 2. 设置页「关于（About）」三语项目简介更新

将设置窗口 `About` 页顶部展示的项目简介文案同步更新为与三语 README 项目简介一致的新版表述，解决旧文案仅强调语言学习且未体现离线可用、效率工具定位与 ASS/SSA 深度优化的问题：

| 应用语言 | 更新后项目简介文案 |
| --- | --- |
| 简体中文 | `字幕求索是一个以搜索字幕、队列播放字幕为核心的、全功能离线可用的效率工具，为复杂格式字幕（ASS/SSA）深度优化，支持多种便捷交互操作，支持深度链接，适合语言学习、知识管理等场景。` |
| 繁体中文 | `字幕求索是一款以搜尋字幕、佇列播放字幕為核心，且全功能離線可用的效率工具，針對複雜格式字幕（ASS/SSA）深度最佳化，支援多種便捷互動操作與深度連結，適合語言學習、知識管理等場景。` |
| 英文 | `CueSeeker is a fully offline productivity tool centered around subtitle search and queue playback. Deeply optimized for complex subtitle formats (ASS/SSA), it offers streamlined interactive workflows and deep links, making it well-suited for language learning, knowledge management, and similar workflows.` |

## 3. 防退步与不改动边界

1. 不涉及数据库结构升/降级。
2. `Settings -> About` 的页面布局、图标、应用名称、版本号、软件更新交互、外部链接与开源许可入口均保持不变；运行中途在 `Settings -> General -> Language` 切换语言时，关于页简介继续保持实时热切换。
3. 不改动其他设置分类、工作台/播放器业务逻辑及打包流程。

# 验收标准

1. **三语 README、目录锚点与图片排版闭环**：检查 `README.md`、`README.zh-Hans.md`、`README.zh-Hant.md` 全部章节内容三语一致；「项目简介」下方的竖排目录各项锚点均可正确跳转至对应二级标题；语言切换链接、许可证链接及所有本地图片路径（Logo 与 7 张截图）无死链，整窗/弹窗/队列条截图分别按 `720 px` / `480 px` / `460 px` 展示且两张任务管理截图以各 `400 px` 并排显示，旧版横幅文件已清理。
2. **关于页简介三语与实时切换**：打开设置窗口进入 `About` 页，在 `Settings -> General -> Language` 依次切换为简体中文、繁体中文与英文，确认顶部项目简介实时更新为上表对应新版文案，页内其余 6 行卡片内容与布局无异常。
