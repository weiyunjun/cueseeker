# 版本

main

# 关联设计

- `docs/human/design/ui/UI Interaction Rules.md`（`§4 Hover 与选中`）
- `docs/human/design/ui/UI Accessibility Rules.md`（`§1.3 移动顺序与视口跟随`、`§1.4 与 Hover、Tooltip 及 Select 的关系`、`§3.4 播放相关布局`）
- `docs/human/design/ui/UI Layouts - Playback.md`（`L-08.5 Playback Playlist Layout`、`L-09.2 Command Panel Secondary Layout`）

# 需求描述

## 1. 播放浮层与命令面板封面卡片方向导航自动滚屏修复

| 所在界面 | 触发方式 | 修复后表现 |
| --- | --- | --- |
| `Playback Overlay` 的 `Playlist` 视频卡片网格（`Video Playlist`） | 未开启无障碍光圈时，按键盘方向键（`↑` / `↓` / `←` / `→`）或手柄十字键 / 左摇杆移动卡片 `Select` 选中项 | 目标卡片未完整处于当前滚动可视区域内时，滚动容器立即无动画最小幅度滚动使其完整露出（移回首排时滚回顶部 `0` 偏移）；目标卡片已完整可见时不产生多余滚动 |
| `Command Panel` 二级页 `Recent Videos` 与 `Recent Excerpt Lists` 封面卡片网格 | 未开启无障碍光圈时，按键盘方向键（`↑` / `↓` / `←` / `→`）或手柄十字键 / 左摇杆跨排/跨时间分组移动卡片 `Select` 选中项 | 目标卡片超出可视区域下沿或上沿时，面板滚动区立即无动画滚动使目标卡片及上下内边距完整露出；移回首个时间分组第 1 排时直接滚回面板滚动区最顶部，完整露出顶部分组标题 |
| 上述各封面卡片网格及 `Workbench` 封面卡片网格（`Recent`、`Library` 一/二级、`Excerpt` 一级） | 按 `Tab` / `Shift + Tab`（或手柄 `R1` / `L1`）开启无障碍遍历，或在无障碍光圈位于卡片网格内时按方向键 / 十字键 / 左摇杆导航 | 保持既有正常滚屏与 `Select` 双向跟随表现不变 |

## 2. 防退步边界

1. 从多集文件夹后排剧集进入播放并打开 `Playback Overlay -> Playlist` 时，初始默认选中当前播放剧集并自动滚入可视区域的表现保持不变；在 `Current`、`Playlist`、`Collage` 标签页之间来回切换时，`Playlist` 视频网格的滚动位置记忆保持不变。
2. 方向键移动选中项后的静止指针 `Hover` 抑制态、按 `Return`（或点击底栏 `Play` / `Open`）打开当前选中项、以及卡片超 64 项时的滑窗复用表现保持不变。

# 验收标准

1. 在包含多集（超出单屏高度）的文件夹中播放任一剧集，打开 `Playback Overlay` 切到 `Playlist` 标签页，不按 `Tab`，直接连续按 `↓` 方向键越过可视区底边再连续按 `↑` 方向键回到第 1 排：卡片选中底色逐排移动的同时，页面同步无动画滚动使当前选中卡片始终完整可见，回到第 1 排时滚回最顶部，按 `Return` 正常播放当前选中剧集。
2. 在播放页打开 `Command Panel`，分别进入卡片数量超出面板单屏高度的 `Recent Videos` 与 `Recent Excerpt Lists` 二级页，不按 `Tab`，直接用 `↓` / `↑` / `←` / `→` 方向键跨排、跨时间分组移动选中项：移出可视区上下边界时面板同步无动画滚屏，回到第 1 排时顶部分组标题（如 `Last 7 Days`）完整露出，按 `Return` 正常播放或打开对应条目。
3. 防退步核对：在上述 `Playback Overlay -> Playlist`、`Command Panel` 二级卡片页及 `Workbench` 的 `Recent` / `Library` / `Excerpt` 卡片页中，按 `Tab` / `Shift + Tab` 遍历卡片（及在 `Workbench` 光圈进入网格后按方向键导航），页面均正常跟随滚屏；在 `Playback Overlay` 滚动 `Playlist` 后切去 `Current` 再切回 `Playlist`，原滚动位置保持不变。
