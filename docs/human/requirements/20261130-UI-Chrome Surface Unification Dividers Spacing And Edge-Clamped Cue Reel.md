# 版本

main

# 关联设计

- docs/human/design/ui/UI Design Rules.md
- docs/human/design/ui/UI Tokens.md
- docs/human/design/ui/UI Components - Controls.md
- docs/human/design/ui/UI Components - Domain.md
- docs/human/design/ui/UI Layouts - Workbench.md
- docs/human/design/ui/UI Layouts - Playback.md

# 需求描述

统一主窗口工作台、独立设置窗口、Playback Overlay 与 Command Panel 的顶栏/内容区底色、标准分界线与内容上下间距，清理冗余顶栏底色 Token，并将字幕 Reel 改为首尾贴边不强制居中。

## 1. 配色统一与 Token 清理

- **不新增任何 Token**，删除冗余的 `--color-app-topbar-bg` 与 `--color-playback-overlay-topbar-bg`，其余现行核心 Token 数值保持不变。
- **Workbench 顶栏**：背景改用 `--color-bg-surface`（Light `#FFFFFF` / Dark `#1C1C1F`），与下方内容区同色；顶栏图标按钮（边栏开关、后退、前进、任务入口、设置入口）悬停与按下底色同步统一为 `--color-bg-surface` 对应的 `--color-bg-hover` / `--color-bg-pressed`，任务计数徽章维持现行三态半透明背景（`--color-overlay-surface-keycap-bg` 系列）不变。
- **Playback Overlay 顶栏**：背景改用 `--color-subtitle-focus-overlay-bg`（Light `#F4F4F4` / Dark `#161616`），与下方内容区及底栏同色；其顶栏按钮悬停与按下底色继续使用 `--color-overlay-surface-shortcut-button-bg-hover` / `--color-overlay-surface-shortcut-button-bg-pressed` 与三态半透明任务计数徽章。
- **边栏底色不变**：Workbench 与 Settings 边栏维持现行 `--color-app-sidebar-bg`（Light `#F6F7F9` / Dark `#111113`），边栏选中项样式不变。

## 2. 各界面分界线与统一上下间距

所有新增与统一的分界线均严格使用 `--border-width-control`（`1px`）与 `--color-border-divider`（Light `#E5E7EB` / Dark `rgba(255,255,255,0.10)`）：

| 界面 / 区域 | 分界线规则 | 滚动视口与内容上下间距 |
| --- | --- | --- |
| **Workbench（`L-01.1` / `L-01.2`）** | 顶栏下沿新增贯通整窗的 `1px` 横线（边栏展开、收起及全屏时均贯通）；宽窗 `Docked` 展开边栏右沿新增从顶栏横线下方到底边的 `1px` 竖线（边栏收起时随边栏滑出，左缘无残线；窄窗 `Overlay` 边栏维持现行右侧描边与阴影不变） | 各工作台页面原有内边距与全高滚动条不变 |
| **Settings（`L-02.1` / `L-02.3`）** | 保持左侧全高边栏结构不变；边栏与内容区之间的既有竖线由 `0.5px` 统一为 `1px`；右侧顶栏下沿新增与右侧内容区等宽的 `1px` 横线（与左侧边栏竖线相接） | 右侧分类内容页顶部内边距由 `--spacing-1`（`4px`）调整为 `--spacing-3`（`12px`），与 Workbench 标准页顶部间距一致；其余边距与滚动条不变 |
| **Playback Overlay（`L-08.1` ~ `L-08.6`）** | 顶栏下沿新增贯通整窗的 `1px` 横线；存在底栏的页面（`Current`、`Playlist` 字幕与视频、`Collage`）在底栏上沿新增贯通整窗的 `1px` 横线；无底栏的整页空状态仅保留顶栏下沿横线，不绘制悬空底线 | 取消字幕 Reel 与 `Collage` 左侧拼图预览的滚动视口外上下 `--spacing-8`（`32px`）留白，所有内容滚屏视口与滚动条均从顶栏下沿线贯通至底栏上沿线；纯内容（字幕流、`Collage` 左侧拼图预览）在滚动内容内部首尾统一留 `--spacing-6`（`24px`）；视频 `Playlist` 封面网格外框上下统一留 `--spacing-3`（`12px`）（叠加卡片自身 `12px` 交互外扩后封面图距横线同为 `24px`，左右边距维持现状）；`Collage` 左侧分条悬停放大时在垂直方向不越出上下分界横线 |
| **Command Panel（`L-09.1` ~ `L-09.3`）** | 二级视图（`Search Results`、`Recent Videos`、`Recent Excerpt Lists`）顶部头部下沿新增贯通弹窗左右的 `1px` 横线；一级根视图与全部二级视图的底栏上沿新增贯通弹窗左右的 `1px` 横线（一级根视图顶部搜索框下方不加横线） | `Search Results` 字幕流取消视口外上下 `32px` 留白，视口与滚动条贯通上下横线且内容首尾留 `--spacing-6`（`24px`）；`Recent Videos` 与 `Recent Excerpt Lists` 卡片网格上下内边距由 `--spacing-2`（`8px`）统一为 `--spacing-3`（`12px`） |

## 3. 字幕 Reel 首尾贴边不强制居中（`C-13.4`）

适用于 `Playback Overlay`（`Current`、字幕 `Playlist`、`Collage` 右侧字幕列）与 `Command Panel`（`Search Results`）：

- **顶部贴边**：当选中字幕位于列表开头区域时，不再强制将其置于视口垂直中央；第 1 条字幕顶部自然对齐视口顶边下方 `--spacing-6`（`24px`）起排。向下切换前几条时画面保持贴顶不动、仅焦点高亮下移，直至目标字幕中心越过视口垂直中线后恢复平滑居中跟滚。
- **底部对称贴边**：当选中字幕位于列表末尾区域、最后一条字幕底部已到达视口底边上方 `--spacing-6`（`24px`）时，画面贴底停住不再向上滚出大片底部空白，焦点高亮继续向下走完末尾条目。
- **不足一屏场景**：当总条目高度叠加首尾各 `24px` 留白仍不超过视口高度时，列表整体从顶部 `24px` 处自然排列，不居中下沉、不滚动。
- **交互与滚动连续性**：
  - 键盘上下导航、触控板/鼠标滚轮、拖拽滚动条、鼠标点击与 `Collage` 点击左侧拼图条跳转均保持连续一致；在画布贴顶或贴底停住后，继续滑动或拖拽滚动条仍可顺滑将焦点推进至第 1 条或最后 1 条并正常完成松手落焦与回车播放。
  - 鼠标滚轮响应区域严格限定在字幕流可视区域内（顶栏横线与底栏横线之间），悬停在顶栏或底栏滚动时不得误触发字幕流滚动。
  - 窗口调整高度时实时重新计算首尾贴边位置，且选中台词文本选择、右键菜单与 `Collage` 勾选框命中位置保持精确对齐。

## 4. 明确不改动边界（防退步）

- 不改动播放画面舞台与播控条（`L-07` Player Chrome）、普通模态对话框（`L-06` Dialogs）、边栏底色与边栏选中项样式、封面卡片水平对齐与网格列数规则，以及既有的无障碍光圈与聚焦交互规则。

# 验收标准

1. **Workbench（Light & Dark）**：打开主窗口，顶栏与内容区完全同色（Light `#FFFFFF` / Dark `#1C1C1F`），边栏维持现行浅灰/深灰底色；顶栏下沿存在一条贯通整窗的 `1px` 标准横线，宽窗展开边栏时右沿存在一条从横线下方贯通至底边的 `1px` 竖线；收起边栏后竖线随边栏消失、左缘无残线、顶栏横线仍贯通整窗；窄窗展开浮层边栏时保留既有阴影与右侧描边；悬停与按下顶栏图标按钮时背景切换为与设置顶栏一致的常规表面悬停/按下色，任务数字徽章在默认/悬停/按下三态清晰可辨。
2. **Settings（Light & Dark）**：打开设置窗口，红绿灯仍位于左侧全高边栏顶部，边栏右侧竖线为 `1px` 且与右侧顶栏下沿新加的 `1px` 横线严丝合缝交汇；右侧首个分组标题距顶栏横线有 `12px` 清晰呼吸间距，向下滚动时内容在横线处干净裁切。
3. **Playback Overlay（Light & Dark）**：切至 `Current`、`Playlist`（视频与字幕）、`Collage`，顶栏与内容区及底栏完全同色（Light `#F4F4F4` / Dark `#161616`），顶栏下沿与底栏上沿均有贯通整窗的 `1px` 标准横线；进入无底栏的整页空状态时仅显示顶栏下沿线、无悬空底线。滚动字幕流或长拼图时内容与滚动条均贴齐上下横线，不再出现提前 `32px` 的空白裁切带；切换三个标签页时首行字幕、左侧拼图顶边与视频卡片封面顶边均稳定落在顶栏横线下方 `24px` 处；在 `Collage` 悬停首条或末条拼图分条放大时，放大边缘不越过上下分界横线。
4. **Command Panel（Light & Dark）**：一级根视图顶部搜索框下无额外横线、底栏上沿存在贯通弹窗的 `1px` 标准横线；进入 `Search Results`、`Recent Videos`、`Recent Excerpt Lists` 二级视图后，顶部头部下沿与底栏上沿均存在贯通弹窗的 `1px` 标准横线，`Search Results` 字幕流无上下 `32px` 裁切死区，最近视频/摘录卡片网格上下保留 `12px` 卡片外框间距。
5. **字幕 Reel 首尾不强居中（Playback Overlay & Command Panel）**：在多条字幕的 `Current`、`Playlist`、`Collage` 与 `Search Results` 中选中第 1 条时，第 1 条紧贴顶栏横线下方 `24px` 起排、上方无半屏空白；按方向键向下浏览时前几条画面不动、过中线后开始居中跟滚；到达末尾几条时最后一条贴底栏横线上方 `24px` 停住、下方无半屏空白；使用触控板/滚轮滑到顶或底以及拖拽滚动条到两端时均可稳稳选中第 1 条和最后 1 条；在仅有 1~3 条结果的 `Search Results` 中列表直接从顶部 `24px` 起排；鼠标移到顶栏或底栏上滚动滚轮不会带动字幕流滚动；拖拽拉高/拉矮窗口后贴边与文本选区/勾选框点击均无错位。
