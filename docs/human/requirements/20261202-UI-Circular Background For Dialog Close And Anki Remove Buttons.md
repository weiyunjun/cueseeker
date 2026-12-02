# 版本

main

# 关联设计

- docs/human/design/ui/UI Design Rules.md
- docs/human/design/ui/UI Tokens.md
- docs/human/design/ui/UI Components - Controls.md
- docs/human/design/ui/UI Layouts - Workbench.md
- docs/human/design/ui/UI Accessibility Rules.md

# 需求描述

将全应用剩余两处仍为圆角矩形底块的 `×` 图标按钮（全部对话框右上角关闭按钮与 `Export to Anki` 卡片条目右侧移除按钮）统一改为正圆形底块，使全应用所有 `×` 按钮在 `Hover`、`Pressed` 与键盘/手柄无障碍外圈光环下保持一致的圆形视觉语言。

## 1. 全应用 `×` 按钮圆形底块与尺寸规格

| 按钮位置 | 对应组件 / 布局 | 图标尺寸 | 底块形状与尺寸 | 边距与光环约束 |
| --- | --- | --- | --- | --- |
| **所有 Dialog 右上角关闭 `×`** | `C-03.2 Icon Button / Dialog Close` | `16px`（不变） | 由 `24×24px` 圆角矩形（`8px`）改为 **`24×24px` 正圆形**（`9999px`） | 保持图标字形墨迹距弹窗顶边与右边严格 `--inset-dialog`（`24px`）不变；无障碍外圈光环同步为正圆形 |
| **`Export to Anki` 条目右侧移除 `×`** | `L-06.5 Export to Anki Dialog` | `12px`（不变） | 由 `14×14px` 圆角矩形（`3px`）改为 **`20×20px` 正圆形**（`9999px`） | 按钮右侧距 `32px` 卡片条目右缘调整为 `6px`（与顶、底各 `6px` 等距）；无障碍外圈光环同步为正圆形且在卡片条目内完整可见、不被圆角裁切 |
| **全部输入框内清空 `×`**（现有正常表现，防退步） | `C-03.2 Icon Button / Inline Clear` | `14px`（不变） | 维持 **`24×24px` 正圆形**（`9999px`） | 保持既有位置、Hover / Pressed 底色与圆形无障碍外圈光环不变 |

## 2. 明确不改动边界（防退步）

- 不改动 `Dialog Close` 与 `Export to Anki` 条目移除 `×` 按钮的 `Hover` / `Pressed` 底色、图标颜色、禁用态、Tooltip、点击行为与 `Export to Anki` 条目拖拽排序交互。
- 不改动任何非 `×` 图标按钮的圆角矩形外观，包括但不限于：`Export to Anki` 的 `+` 添加按钮与文件夹选择按钮、`Settings` 顶栏后退/前进按钮、`Settings -> Shortcuts` 恢复默认按钮，以及全应用其余常规图标按钮。
- 不改动 `Dialog` 标题、正文与关闭按钮字形之间的 `--inset-dialog`（`24px`）四边光学对齐规则。

# 验收标准

1. **所有 Dialog 右上角关闭 `×` 按钮**：任选多个模态弹窗（如 `Export to Anki`、`Filter`、`Rename`、`Task` 面板、`Confirmation`、`File Info`），鼠标悬停（`Hover`）与按住（`Pressed`）右上角 `×` 按钮时，底块均为 `24×24px` 正圆形；关闭按钮字形与弹窗标题、右边缘保持 `24px` 视觉等距不偏移；按 `Tab` 切至该关闭按钮时，外圈无障碍光环为正圆形且完整可见。
2. **`Export to Anki` 条目移除 `×` 按钮**：打开 `Export to Anki` 弹窗，在 `Front` / `Back` 数据条目上悬停与按住右侧 `×` 按钮时，底块均为 `20×20px` 正圆形（图标居中、不贴边，圆形底块距条目顶/底/右三边视觉等距）；按 `Tab` 切至条目移除 `×` 按钮时，圆形无障碍外圈光环完整可见且不被条目圆角裁切；点击可正常移除条目，上下拖拽条目排序正常。
3. **非目标按钮防退步**：全应用搜索框与 `Settings -> Shortcuts` 录制态清空 `×` 按钮维持 `24×24px` 圆形底不变；`Export to Anki` 列的 `+` 按钮、`Settings` 顶栏后退/前进按钮与快捷键恢复默认按钮维持圆角矩形底不变。
