# 版本

main

# 关联设计

- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`

# 需求描述

1. **悬停等待期内发生位移的控件弹出 `Tooltip` 时对齐最新位置（`C-08.6`，禁止硬编码与私自特殊实现）**：
   - 全应用所有带 `Tooltip` 的控件与截断文本在悬停等待期间发生位置移动（含自身宽高不变的纯平移，如展开或收起左侧 `Sidebar` 时平移的 `Sidebar Toggle`、后退与前进按钮等），到点显示 `Tooltip` 时须以该目标当前最新的实际可见位置对齐排版，且仅在指针当前仍位于该目标未被遮挡的有效热区内时显示，不得在移位前的旧位置或半途位置弹出，也不得在控件已滑离静止指针后误弹。
   - 保持既有悬停延迟、跨目标免等待切换、点击/滚轮/按键/界面切换打断隐藏及静止指针 `Hover` 抑制规则不变。

# 验收标准

1. **展开/收起 `Sidebar` 后停留在 `Sidebar Toggle` 新位置**：在主窗口 `Workbench`（`Docked` 宽度下）点击 `Sidebar Toggle` 展开或收起侧边栏，随即快速将鼠标移至 `Sidebar Toggle` 的新位置并停留满 `1s`，`Tooltip`（`Hide Sidebar` / `Show Sidebar`）准确对齐在按钮新位置正下方显示，不在原位置或滑动中途位置出现。
2. **展开/收起 `Sidebar` 后停留在同步平移的其它顶栏按钮新位置**：点击 `Sidebar Toggle` 展开或收起侧边栏，随即快速将鼠标移至同步平移的顶栏后退或前进按钮新位置并停留满 `1s`，对应 `Tooltip` 准确对齐在按钮停稳后的新位置显示。
3. **点击后指针停留在原位置不跟随控件移动**：点击 `Sidebar Toggle` 后仅在原位置微移鼠标并停留在原处等待超过 `1s`（此时按钮已滑向新位置），原位置与新位置均不残留 `Hover` 高亮，也不误弹出 `Tooltip`。