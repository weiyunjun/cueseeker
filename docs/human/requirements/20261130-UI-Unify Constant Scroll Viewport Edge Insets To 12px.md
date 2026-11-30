# 版本

main

# 关联设计

- docs/human/design/ui/UI Design Rules.md
- docs/human/design/ui/UI Tokens.md
- docs/human/design/ui/UI Layouts - Playback.md

# 需求描述

将 `Playback Overlay` 与 `Command Panel` 各可滚动区域的外部恒定呼吸带全部拉齐为 `--spacing-3`（`12px`），消除字幕流与长截图 `24px` 留白过宽以及卡片网格 `8px` 裁切过窄的不一致问题，同时保留首/末排直接贴边卡片的无障碍外圈光圈余量。

## 1. 外部恒定呼吸带与内部光圈余量统一

| 界面 / 滚动区域 | 外部恒定呼吸带（滚动裁切距上下横线） | 内部焦点环余量（防 `3px` 外圈光圈被裁） |
| --- | --- | --- |
| **Playback Overlay 字幕流（`Current` / 字幕 `Playlist` / `Collage` 右列）与 Command Panel `Search Results`** | 上下由 `--spacing-6`（`24px`）统一改为 **`--spacing-3`（`12px`）** | 上 `0` / 下 `0`（不变） |
| **Playback Overlay `Collage` 左侧拼图预览** | 上下由 `--spacing-6`（`24px`）统一改为 **`--spacing-3`（`12px`）**（左右维持 `--spacing-8` `32px`） | 上 `0` / 下 `0`（不变） |
| **Command Panel `Recent Videos` / `Recent Excerpt Lists`** | 上下由 `--spacing-2`（`8px`）统一改为 **`--spacing-3`（`12px`）** | 顶 **`0`**（顶部为时间分组标题，不贴卡片）/ 底 `--spacing-1`（`4px`，末排为卡片） |
| **Playback Overlay 视频 `Playlist`** | 上下由 `--spacing-2`（`8px`）统一改为 **`--spacing-3`（`12px`）** | 上 `--spacing-1`（`4px`）/ 底 `--spacing-1`（`4px`）（首、末排均为卡片，保持不变） |

## 2. 明确不改动边界（防退步）

- 不改动 `Workbench Recent` 与 `Settings`（顶部外部恒定呼吸带已为 `12px`）、各界面配色与 `1px` 分界线、全高贯通滚动条、呼吸带滚轮响应、字幕 Reel 首尾不强居中逻辑，以及 `Collage` 分条悬停放大不越过上下横线的裁切规则。

# 验收标准

1. **Playback Overlay 字幕流（`Current` / 字幕 `Playlist`）与 Command Panel `Search Results`**：不滚动在开头/末尾以及滚动至中段时，字幕与时间轴竖线距上下分界横线的裁切边距均为 `12px`（不再显空），滚动条仍贯通上下横线，呼吸带滚轮响应与选词菜单定位正常。
2. **Playback Overlay `Collage`**：左右两栏在静止与滚动时均齐平在同一条上下 `12px` 基准线内；悬停首条或末条拼图分条放大时，放大边缘在 `12px` 呼吸带内完整可见且不越过上下分界横线。
3. **Command Panel `Recent Videos` / `Recent Excerpt Lists`**：滚动时顶部与底部卡片裁切距上下分界横线均为 `12px`（不再窄成 `8–9px`）；不滚动在顶部时分组标题距头部横线为 `12px`，滚到底部并以键盘无障碍聚焦末排卡片时卡片外圈光圈完整不被裁切。
4. **Playback Overlay 视频 `Playlist`**：滚动时卡片裁切距上下分界横线均为 `12px`；键盘无障碍聚焦首排与末排卡片时，卡片外圈光圈完整不被裁切。
