# 说明
1. 本文档由人类维护，定义工作台与对话框界面布局（`L-01` ~ `L-06`）：App Shell、Settings、Recent、Library and File、Search and Excerpt、Dialogs。
2. 通用布局边距、滚动条预留通道与 Dialog 等距测量基准详见 `/docs/human/design/ui/UI Design Rules.md`；全界面文本选择范围与交互规则详见 `/docs/human/design/ui/UI Text Selection Rules.md`。

# 3. Layouts（Part 1：Workbench & Dialogs `L-01` ~ `L-06`）

## 3.1 App Shell

### L-01.1 App Sidebar Layout

#### Structure

1. Navigation Region（位于 `L-01.2 App Topbar Layout` 正下方）
   1. Search / Magnifying Glass
   2. Recent / Clock
   3. Library / Grid
   4. Files / Folder
   5. Excerpts / Bookmark

#### Components

- Sidebar
- Sidebar Toggle
- Sidebar Item / Primary

#### Sizes

- Width：`--width-app-sidebar`
- Padding Inline：`--padding-app-sidebar-x`
- Padding Top：`--spacing-5`（首项与右侧页面 `--spacing-5` 顶部基准水平对齐）
- Padding Bottom：`--spacing-5`
- Navigation Item Gap：`--spacing-1`

#### States

- Expanded
  - Docked：窗口宽度 ≥ `--min-width-workbench-page-content` + `--width-app-sidebar` 时位于顶栏正下方并与页面并排布局（右侧沿顶栏横线下方到底边绘制 `--border-width-control` 宽度、`--color-border-divider` 分隔线，收起时随边栏滑出、左缘不留残线），展开与收起均以 `--duration-sidebar-motion` 从窗口左侧边缘纯水平滑入 / 滑出（不透明）。
  - Overlay：窗口宽度 < `--min-width-workbench-page-content` + `--width-app-sidebar` 时位于顶栏正下方并浮于页面之上（右侧 1px `--color-border-muted` 分隔线，阴影 `--shadow-popover`，覆盖区内屏蔽下层页面的指针视觉、选词、滚动条与右键触发交互），展开与收起采用与 `Docked` 一致的 `--duration-sidebar-motion` 纯水平滑入 / 滑出动效（不透明）；点击 Sidebar Toggle 时收起。
- Collapsed
  - Auto Collapse：仅在窗口宽度从 ≥ `--min-width-workbench-page-content` + `--width-app-sidebar` 缩窄跨入 `<` 该阈值的单次边沿（含启动初始即 `<` 该阈值，以及播放页期间从宽变窄后返回 Workbench 那一次）自动收起，收起后拉宽不自动展开；已在 `<` 该阈值下手动展开的 `Overlay` 边栏，在紧凑区间内调整窗口宽高或贴靠分屏保持展开不收起，拉宽越过阈值后保留展开态转为无阴影 `Docked` 并排。跟手缩放（手动拖边框或贴靠分屏/拖离恢复）跨过该阈值时以 `--duration-sidebar-motion` 平滑滑出或推开；指令式窗口缩放与进出系统全屏跨过该阈值时，`Sidebar` 与顶栏功能区、右侧页面共享当次窗口缩放的同一实时进度同步滑出或拉开（不提前消失，宽缩窄中途不显示 `Overlay` 分隔线与阴影）。

### L-01.2 App Topbar Layout

#### Structure

1. Window Controls
2. Sidebar Toggle Slot
3. Function Region
   1. Back Action
   2. Forward Action
   3. Page Title
4. Trailing Function Region
   1. Task Entry
   2. Settings Entry
5. Draggable Region

#### Components

- Window Controls：系统原生红绿灯
- Sidebar Toggle
- Icon Button / Back
- Icon Button / Forward
- Workbench Page Title
- Icon Button / Default
- Icon Button / Task Entry
- Information Badge / Task Count Badge

#### Surface

- Background：`--color-bg-surface`（横跨整个窗口顶部的一体通栏，与内容区同色）
- Bottom Divider：下沿贯通整窗的 `--border-width-control`（`1px`）`--color-border-divider` 分隔线（边栏展开、收起及全屏时均贯通）

#### Sizes

- Height：`--height-workbench-topbar`（与 `--height-window-controls-band` 等高，顶栏全部按钮、标题及居中标签与 Window Controls 共享同一水平中线）
- Sidebar Toggle：始终固定于 Window Controls 右侧（间距 `--gap-app-topbar-toggle-after-window-controls`；全屏无 Window Controls 时固定于窗口左侧 `--spacing-3` 处），不随窗口宽窄或 Sidebar 展开/收起移动
- Function Region Leading Padding（Sidebar Docked）：起点位于 `--width-app-sidebar` 右侧且 Leading Padding 为 `--spacing-6`（`Recent` 居中标签在右侧内容区居中），随宽窗口 Sidebar 展开/收起同步左右移动；Sidebar 收起或 `Overlay` 态时起点为窗口左边缘、控件紧随 Sidebar Toggle 右侧 `--gap-app-topbar-content` 处（`Recent` 居中标签按整窗居中），`Overlay` 展开/收起期间位置保持静止
- Function Region Gap：`--gap-app-topbar-content`
- Back to Forward Gap：`--spacing-1`
- Task to Settings Gap：`--spacing-1`
- Function Region Minimum Width：`--min-width-workbench-page-content`，由 Function Region 与 Trailing Function Region 共用
- Window Controls Inset：`--spacing-6`
- Toggle Gap After Window Controls：`--gap-app-topbar-toggle-after-window-controls`
- Trailing Padding：`--padding-app-topbar-trailing`

#### Page Title

- 一级页：Search、Recent、Library、Files、Excerpts
- 二级页：Library 二级页显示 `Library`，Excerpts 二级页显示 `Excerpts`，其它二级页为 None
- 页面已不存在：顶栏保持所属业务页面标题（如 Library、Excerpts）
- 宽度：Back、Forward 与 Trailing Function Region 之外的剩余宽度，不足时尾部截断

#### States

- History Start：Back Disabled
- History End：Forward Disabled
- Sidebar Expanded
- Sidebar Collapsed
- Hidden On Playback：Task Entry 与 Settings Entry 改由播放页与 Playback Overlay 的顶栏显示
- Settings Window Open：Settings Entry Open，窗口最小化期间保持

### L-01.3 Workbench Titled Page Layout

#### Usage

- Search
- Recent
- Library
- Files
- Excerpts

#### Structure

1. Page Content

#### Components

- Scrollbar / Vertical

#### Sizes

- Page Content Minimum Width：`--min-width-workbench-page-content`

#### Spacing

- Page Padding Inline：`--spacing-8`
- Page Scrollbar Channel：`--width-page-scrollbar-channel`，位于 Trailing Padding 之外并恒定预留
- Page Padding Top：`--spacing-5`（无顶部固定栏的纯滚动页面如 `L-03.1 Recent` 滚动视口直通顶栏下沿至窗口底边，将 `--spacing-5` 置于滚动内容内部顶部内边距，中间滚动时内容直达顶栏横线裁切）
- Page Padding Bottom：`--spacing-5`（统一作为滚动页内容末尾底距、向下键盘/手柄/无障碍导航底部定位距离及表格页表格外框底距；`Search`、`Recent`、`Library`、`File`、`Excerpt` 全部整页空状态统一扣除顶部 `--spacing-5` 与底部 `--spacing-5` 对称计算垂直居中区域）

#### Scrolling

- Vertical Scrollbar：Page Viewport Trailing Edge（从主窗口顶栏下沿贯通至窗口底边，页面顶部固定或吸顶区域均不缩短滑轨）

### L-01.4 Toast Layout

#### Position

- Anchor：Bottom Right（主窗口右下角唯一堆叠队列，随当前基底界面定位；全应用统一使用标准 Light / Dark Mode 样式，不在播放页单独设色）
  - Workbench（含其上打开任意模态 Dialog）：距离窗口右边缘 `--spacing-6`，距离窗口下边缘 `--spacing-6`
  - Player（未打开 Playback Overlay，含纯视频画面及其上打开 Command Panel 或模态 Dialog）：距离窗口右边缘 `--spacing-6`，底部位于进度条热区上边缘上方 `--spacing-3`（不随播放页顶底栏自动隐藏跳动）
  - Playback Overlay（Current / Playlist / Collage，含其上打开 Command Panel 或模态 Dialog）：距离窗口右边缘 `--spacing-8`（与内容区右边缘对齐），底部位于 `Playback Footer` 上边缘上方 `--spacing-3`
  - 在同一基底界面上开关 Command Panel 或模态 Dialog 时已有 Toast 位置不变且连续展示；仅在上述三种基底锚点之间切换时收起未到期 Toast
- Layer：Above Pages, Playback Overlay, Command Panel and Dialogs

#### Stacking

- 最多同时展示 3 层折叠堆叠（`depth = 0, 1, 2`）；新的一条出现时，超出的最早一条继续向后上方推挤缩小一层并淡出移除
- 连续触发相同或不同 Toast 时，新卡片保持 100% 不透明从底部向上滑入（位移 `--distance-toast-motion`），既有卡片依次退居后层；未超出上限的卡片到期时向下滑出（位移 `--distance-toast-motion`）并淡出
- 叠层卡片以底部中心为缩放基准，后方叠层（`depth = 1, 2`）每层递减 `--scale-step-toast-stack`、顶部向上露出 `--offset-toast-stack`，保持 100% 不透明；后方叠层高度跟随最前层卡片并隐藏内部图文，仅露出顶部圆角折叠边缘

#### Timing

- Duration：Toast / Duration，各条独立自出现起计时，到时消失；焦点、指针悬停与窗口是否可见都不影响计时

#### Components

- Toast

#### States

- Entering
- Visible
- Exiting

## 3.2 Settings

### L-02.1 Settings Window Layout

#### Structure

1. Settings Topbar（全宽顶栏）
   1. Platform Native Window Controls
   2. Function Region
      1. Back Action
      2. Forward Action
      3. Category Title
   3. Draggable Region
2. Lower Region（位于 Settings Topbar 正下方）
   1. Settings Sidebar Layout（左侧常驻，无收起按钮）
   2. Settings Category Layout

#### Components

- Platform Native Window Controls
- Icon Button：Back、Forward（尺寸同 `--size-dialog-close-button` / `--size-dialog-close-icon`，圆角保持 `--radius-control`）
- Section Title：Category Title
- Settings Sidebar Layout
- Settings Category Layout

#### Visual Rules

- Settings Topbar 横跨整个窗口顶部（背景 `--color-bg-surface`，下沿贯通整窗绘制 `--border-width-control` 宽度 `--color-border-divider` 分隔线），红绿灯摆位与 `L-01.2 App Topbar Layout` 完全一致（距窗口左缘 `--spacing-6`，在 `--height-app-topbar` 高度内垂直居中；进出系统全屏显隐复原一致，确认弹窗打开期间仅禁用本窗口红灯）；顶栏控件垂直居中，空白区支持拖动窗口与双击缩放，分类切换历史在 App 运行期间保留
- Settings Sidebar 位于顶栏左下方（背景 `--color-app-sidebar-bg`，右侧自顶栏下沿线贯通至窗口底边绘制 `--border-width-control` 宽度 `--color-border-divider` 竖线）
- Visible Window Title：None

#### Sizes

- Default Width 与 Minimum Width：`--width-settings-window`
- Default Height：`--height-settings-window`
- Minimum Height：`--min-height-settings-window`
- Topbar Height：`--height-app-topbar`（同 `--height-workbench-topbar` 与 `--height-window-controls-band`）
- Window Controls Inset：`--spacing-6`
- Sidebar Width：`--width-settings-sidebar`
- Topbar Function Region Padding Inline：Leading 为边栏右缘（`--width-settings-sidebar` + `--border-width-control`）向右 `--spacing-6`（与下方设置卡片左缘齐平）；Trailing `--padding-app-topbar-trailing`
- Back to Forward Gap：`--spacing-1`
- Forward to Category Title Gap：`--spacing-2`

#### States

- Open
- Closed
- History Start：Back Disabled
- History End：Forward Disabled

### L-02.2 Settings Sidebar Layout

#### Structure

1. Category List：General、Playback、Shortcuts、Subtitles、About；常规入口首次打开时选中 General，系统菜单栏 `About CueSeeker` 打开时定位至 About

#### Components

- Sidebar Item / Primary
- Scrollbar / Vertical

#### Spacing

- Padding Inline：`--padding-app-sidebar-x`
- Padding Top：`--spacing-5`（首项 `General` 的垂直与水平起点与 `L-01.1` 首项 `Search` 及右侧页面顶部基准对齐）
- Padding Bottom：`--spacing-5`
- Item Gap：`--spacing-1`

#### States

- Default
- Scrolling

### L-02.3 Settings Category Layout

#### Structure

1. Group Stack
   1. Group Title：`--font-size-body`，Semibold，`--color-text-primary`
   2. Card：背景 `--color-table-bg`；边框 `--color-border-control`，宽度 `--border-width-control`；圆角 `--radius-settings-group`；宽度跟随窗口，不设上限

#### Groups

- General：Appearance、Search、Language
- Playback：General Playback、Cue Queue Playback
- 没有原标题的 Group 使用原分类名

#### Row

1. 名称：`--font-size-body`，`--color-text-primary`
2. 控件：靠右
- 行与行之间：分隔线 `--color-border-divider`，宽度 `--border-width-control`，左右各内缩 `--spacing-4`
- Min Height：`--min-height-settings-row`

#### Components

- Text Field
- Text Area
- Number Field
- Checkbox
- Switch
- Color Well
- Segmented Control
- Menu / Dropdown Menu
- Button

#### Spacing

- Page Padding：滚动视口与垂直滚动条从右侧顶栏横线 100% 贯通至窗口底边（中间滚动时卡片直达顶栏横线与窗口底边裁切）；滚动内容内部 Leading `--spacing-6`，Trailing `--spacing-6` 加 `--width-page-scrollbar-channel`，Top `--spacing-5`，Bottom `--spacing-5`（无障碍聚焦设置行内控件时按整行揭示，向上距顶栏横线与向下距窗口底边定位距离均为 `--spacing-5`）
- Group 之间：`--spacing-6`
- Group Title 水平缩进：`--spacing-4`
- Group Title 与 Card：`--spacing-2`
- Row Padding：水平 `--spacing-4`；垂直 `--padding-settings-row-y`
- 名称与控件：至少 `--spacing-4`

#### Layout

- Language 与 Default Current Cue：宽度 `--width-settings-popup` 的下拉触发器，展开 Menu / Dropdown Menu（菜单项为 Radio Menu Item；Language 菜单宽度固定 `--width-settings-popup`，Default Current Cue 菜单宽度取 `--width-settings-popup` 与单行完整选项宽度的较大值）
- Number Field：按 `C-01.4 Number Field` 各设置项最大字符宽度（含小数点位）与单位动态算宽；`Play` 页 `Auto Switch Gap` 仅在 `Auto Switch` 开启时可用，关闭时整体进入 `Disabled`（悬停 1 秒显示禁用 Tooltip），`Seek Forward Interval`、`Seek Backward Interval` 与 `Playback Speed Interval` 常驻可用

### L-02.4 Settings Shortcuts Layout

#### Structure

1. Group `General`：Show / Hide Sidebar、Back、Forward、Open Tasks、Previous Tab、Next Tab
2. Group `Playback` 及其功能（含末尾 Return to Workbench）
3. Group `Playback Overlay & Command Panel` 及其功能（首项为 Open Command Panel）

#### Components

- Shortcut Field
- Icon Button：Restore Default（尺寸同 `--size-dialog-close-button` / `--size-dialog-close-icon`，圆角保持 `--radius-control`）

#### Row

1. 功能名称
2. Restore Default：当前为默认状态（含默认无键位的空状态）时不显示
3. Shortcut Field

#### Layout

- Restore Default 与 Shortcut Field 靠右，Restore Default 位于 Shortcut Field 左侧
- Validation Message 位于 Shortcut Field 下方，左侧与 Shortcut Field 框内内容左边缘对齐（左内边距 `--padding-field-x`），较长时向功能名称一侧延伸并在右侧剩余可用宽度内多行自然折行完整显示（不挤压左侧功能名称）；有提示时行随之变高，功能名称与 Shortcut Field 保持垂直居中对齐

#### Spacing

- Restore Default 与 Shortcut Field：`--spacing-1`

### L-02.5 Settings Subtitle Layout

#### Structure

1. Group `Text`：Font、Size、Style、Color、Letter Spacing、Line Spacing
2. Group `Position`：Horizontal、Margin X、Vertical、Margin Y
3. Group `Border`：Type（Outline / Background Box）、Outline Color、Outline Width、Background Color、Background Opacity、Blur
4. Group `Shadow`：Shadow Color、Shadow Opacity、Shadow Offset
5. Restore Defaults

#### Components

- Number Field：Size、Letter Spacing、Line Spacing、Margin X、Margin Y、Outline Width、Background Opacity、Blur、Shadow Opacity、Shadow Offset
- Checkbox / Form Checkbox：Bold、Italic
- Color Well：Color、Outline Color、Background Color、Shadow Color
- Segmented Control：Type、Horizontal、Vertical
- Menu / Dropdown Menu：Font（首项为 `System Font`，其后为 Menu Divider 与按固定英文自然排序升序排列的系统字体列表；菜单项为 Radio Menu Item）
- Button / Neutral：Restore Defaults

#### Row

1. 设置项名称
2. 控件；Font 为宽度 `--width-settings-popup` 的下拉触发器

#### Layout

- Number Field 宽度：按 `C-01.4 Number Field` 各设置项最大数字位数与单位动态算宽
- Color Well 触发器宽度：`--width-settings-color-trigger`
- Group `Border` 按当前 Type 动态显隐行：Outline 时显示 Type、Outline Color、Outline Width、Blur；Background Box 时显示 Type、Background Color、Background Opacity、Blur
- Restore Defaults：位于最后一个 Card 下方，靠右；Leading Icon `arrow-counter-clockwise`；全部为默认值时 Disabled

#### Spacing

- Font 名称与 Choose…：`--spacing-3`
- Bold 与 Italic：`--spacing-6`
- 最后一个 Card 与 Restore Defaults：`--spacing-6`

### L-02.6 Settings About Layout

#### Structure

1. Project Header
   1. App Icon、App Name（水平居中纵向排列）
   2. Project Description
2. Card（单张无标题 6 行卡片）：`Version`、`Software Update`、`Project Homepage`、`Report an Issue`、`Contact`、`Licenses`

#### Components

- Workbench Status Indicator
- Button / Neutral
- Button / Primary
- Icon Button / Default
- Spinner
- Tooltip

#### Layout

- App Icon 宽高 `--size-about-app-icon`；App Name 为 `--font-size-page-title`、`--font-weight-page-title`、`--color-text-primary`
- Project Description 宽度与下方 Card 一致，左右内边距 `--spacing-4`（与 Card 内内容左右边缘对齐），左对齐自然折行，字号 `--font-size-body`、行高 `--line-height-cover-summary-description`、颜色 `--color-text-secondary`
- `Version`：右侧为纯数字版本号（`--font-size-body`、`--color-text-secondary`，连续等宽数字，无前缀词）
- `Software Update`：右侧为可选状态提示与操作按钮
- `Project Homepage`：右侧为 `Button / Neutral`（Leading Icon `github-logo` + `GitHub`，三语不翻译）
- `Report an Issue`：右侧为无图标 `Button / Neutral`（`GitHub Issues`，三语不翻译）
- `Contact`：右侧横向并排 3 个 `Icon Button / Default`（`envelope-simple`、`bilibili-logo`、`x-logo`，分别附 `Email`、`Bilibili`、`X` 悬停 Tooltip）
- `Licenses`：右侧横向并排 `MIT License`（三语不翻译）与 `Third-Party Notices`（`第三方许可` / `第三方授權`）两个独立外链热区；每项由文字（`--font-size-control`、`--font-weight-control`、`--color-text-secondary`）与右侧 `arrow-square-out` 图标（`--size-button-icon`、`--color-text-secondary`）组成共享点击与 Hover 热区，Hover 时统一显示 `Grab` 指针且仅在当前悬停项文字下方显示同色下划线

#### Spacing

- App Icon 与 App Name：`--spacing-3`（Project Header 顶边直接对齐分类滚动内容顶部 `--spacing-5` 内边距，不额外叠加内边距）
- App Name 与 Project Description：`--spacing-4`
- Project Header 与 Card：`--spacing-6`
- 状态提示与操作按钮：`--spacing-3`
- `Contact` 图标按钮间距：`--spacing-1`
- `Licenses` 两项外链间距：`--spacing-4`；单项外链文字与图标间距：`--spacing-2`

#### States

- Initial：仅显示 `Button / Neutral` `Check for Updates`（Leading Icon `arrow-clockwise`）
- Checking：仅显示 Disabled 的 `Checking…`（左侧展示 `Spinner`）
- Up to Date：状态提示 `check-circle` 与 `CueSeeker is up to date`（`--color-text-secondary`），按钮 `Check for Updates`（`arrow-clockwise`）
- Update Available：状态提示 `New version vX.Y.Z available`（无图标，`--color-text-active`），右侧无图标 `Button / Primary` `View Update`（首次检查进入该状态时立即弹出 `L-06.12 Software Update Dialog`，关闭弹窗后点击 `View Update` 可再次唤起）
- Failed：状态提示 `warning` 与 `Couldn’t check for updates. Please try again later.`（`--color-danger-text`），按钮 `Check for Updates`（`arrow-clockwise`）

## 3.3 Recent
### L-03.1 Recent Layout

#### Structure

1. Topbar Tabs：`Videos`、`Excerpt Lists`（左侧保留 Page Title `Recent`）
2. Recent Videos：Recent Watching Card Grid
3. Recent Excerpt Lists：Excerpt List Card Grid

#### Components

- Tabs
- Tab
- Section Title
- Recent Watching Card Layout
- Excerpt List Card Layout
- Empty State

#### Layout

- Page Layout：Workbench Titled Page Layout
- Tabs 默认在顶栏水平、垂直居中；空间不足时保持与左、右内容至少 `--spacing-3` 间距并向空余一侧偏移，两侧间距均达 `--spacing-3` 后截断左侧标题。卡片网格使用 `--padding-workbench-media-card-grid-inline`。
- 默认选项：Videos。选择在 App 运行期间保留，重新启动后回到默认。
- 按本地自然日凌晨 `00:00` 划分为 `Last 7 Days`、`Last 30 Days`、`Earlier`、`Never Played` 四个分组，仅展示非空分组；分组标题左边缘与未 Hover 时的卡片封面左边缘齐平。
- `Excerpt Lists` 收录全部已存在的摘录集（仅在无任何摘录集时展示 Empty State，卡片徽章显示完整有效字幕数），按历史实际播放时间归组，曾播放过的摘录集不因列表清空或摘录全部失效而改变分组；打开在当前搜索与筛选下无有效台词的摘录集时拦截并弹出右下角 `No Available Cues` Toast（持续 3 秒），不进入播放且不更新最近播放时间。
- `Never Played`：Videos 收录无播放记录的文件夹（默认展示 `EP01`，按扁平化文件夹默认排序排列，详见 `/docs/human/design/workbench/Library and File.md`）；Excerpt Lists 收录从未实际播放过的摘录集（按 `编辑时间：从晚到早` 排列，详见 `/docs/human/design/workbench/Excerpt and Export.md`；当前搜索与筛选下有有效摘录时按列表当前排序从第 1 条有效字幕播放）。
- 空状态（保留顶栏 `Videos` / `Excerpt Lists` 切换标签）：当前子标签无可显示记录时，若 `File` 无任何已入库文件夹则居中显示带 `Go to Files` 按钮的 Empty State（图标 `folder-hint`，文案 `Add a folder to get started.`）；若已有已入库文件夹则分别居中显示图标 `video`（文案 `No recent videos yet.`）或 `excerpt`（文案 `No recent excerpt lists yet.`）的 Empty State。

#### Sizes

- Section Gap：`--spacing-3`
- Section Title to Grid Gap：`--spacing-3`
- Card Minimum Width：`--width-library-recent-card-min`
- Maximum Columns：有 Sidebar `--grid-max-columns-library-with-sidebar`；无 Sidebar `--grid-max-columns-library-without-sidebar`
- Grid Gap：`--gap-library-recent-grid`

### L-03.2 Recent Watching Card Layout

#### Structure

1. Cover Region
   1. Cover
   2. Playback Progress
   3. Elapsed / Duration
2. Folder Name：`folderTitle`
3. Meta Row
   1. `EPXX`
   2. Watch Status

#### Components

- Media Card
- Cover
- Cover Progress
- Information Badge / Cover Badge
- Watch Status Badge

#### Sizes

- Minimum Width：`--width-library-recent-card-min`
- Content Gap：`--spacing-2`

#### States

- Default
- Selected

## 3.4 Library and File

### L-04.1 Library Overview Layout

#### Structure

1. Action Bar
2. Adaptive Folder Card Grid

#### Components

- Search Field
- Status Indicator / Workbench Status Indicator
- Button / Neutral
- Menu
- Library Folder Card Layout
- Empty State

#### Layout

- Page Layout：Workbench Titled Page Layout
- Action Bar（含折为两行时）在页面顶部固定置顶并以不透明页面底色遮挡下方滚入内容，保持 `--spacing-8` 水平边距与底部 `--spacing-4` 内边距；下方文件夹网格滚动视口紧贴置顶容器下沿直通窗口底边，滚动内容使用 `--padding-workbench-media-card-grid-inline`、顶部内边距 `0px`、底部内边距 `--spacing-5` 并独立纵向滚动（初始与滚动裁切上边界均距 Action Bar `--spacing-4`）。
- Action Bar：左侧依次为搜索框（占位提示 `Search folder names` / `搜索文件夹名称` / `搜尋資料夾名稱`，进入页面不自动聚焦，输入内容在 App 运行期间保留、清除或重启后清空，实时匹配文件夹名称）与排序按钮（图标为 `arrows-down-up`，文字为当前选中的排序方式），右侧靠右对齐汇总统计文本（`xx folders  yy videos  zz subtitles`，各计数按是否为 `1` 独立区分单复数，相邻项以 2 个英文空格分隔，样式同 Workbench Status Indicator，随搜索结果实时汇总匹配文件夹数、配对视频总数与配对有效字幕总数）。
- 搜索框宽度与换行规则：右侧整串统计文本作为不可拆分的单行整体参与排版——单行可用宽度足以容纳常规宽度 `--width-overview-search-field` 的搜索框、按钮与整串统计文本时，搜索框保持 `--width-overview-search-field`，统计文本贴齐内容区右边缘；宽度不足时，整串统计文本一起换至第二行靠左单行显示（行间距 `--spacing-2`，不分拆跨行；若超出第二行整行宽度则单行尾部 `...` 省略），第一行搜索框自适应拉宽占满按钮左侧全部剩余宽度（最小宽度下限为 `--min-width-overview-search-field`），使最右侧按钮贴齐内容区右边缘。
- 排序菜单：Radio Menu，与排序按钮左边缘对齐，选项依次为 `默认排序`（`Default Order`，默认）、`入库时间：从晚到早`（`Date Added: Newest to Oldest`）、`入库时间：从早到晚`（`Date Added: Oldest to Newest`）、`视频数量：从少到多`（`Video Count: Fewest to Most`）、`视频数量：从多到少`（`Video Count: Most to Fewest`）、`字幕数量：从少到多`（`Subtitle Count: Fewest to Most`）、`字幕数量：从多到少`（`Subtitle Count: Most to Fewest`）。
- 排序规则：`默认排序` 按扁平化文件夹默认排序排列；`入库时间：从早到晚` 按文件夹首次入库时间升序（同批按 `默认排序` 正序兜底），`入库时间：从晚到早` 为其严格倒序；`视频数量` 与 `字幕数量` 的 `从少到多` / `从多到少` 分别按单层文件夹内已配对入库视频数量或有效字幕数量升/降序排列（数量相同时均按 `默认排序` 正序兜底，详见 `/docs/human/design/workbench/Library and File.md`）。排序选择持久化保存。
- 空状态：`File` 无任何已入库文件夹时隐藏 Action Bar，居中显示带 `Go to Files` 按钮的 Empty State（图标 `folder-hint`，文案 `Add a folder to get started.`）；已有已入库文件夹但媒体库无视频文件夹时隐藏 Action Bar 并居中显示 Empty State（图标 `video`）；有文件夹但搜索无匹配结果时保留 Action Bar，下方居中显示 Empty State（图标 `search-no-results`）。

#### Sizes

- Search Field Width：`--width-overview-search-field`（Minimum Width：`--min-width-overview-search-field`）
- Action Bar to Grid Gap：`--spacing-4`
- Action Bar Item Gap：`--spacing-4`
- Action Bar Row Gap：`--spacing-2`
- Card Minimum Width：`--width-library-recent-card-min`
- Maximum Columns：有 Sidebar `--grid-max-columns-library-with-sidebar`；无 Sidebar `--grid-max-columns-library-without-sidebar`
- Grid Gap：`--gap-library-recent-grid`

### L-04.2 Library Folder Card Layout

#### Structure

1. Cover Region
2. Folder Name

#### Components

- Media Card
- Cover
- Information Badge / Cover Badge

#### Sizes

- Minimum Width：`--width-library-recent-card-min`
- Minimum Height：`--min-height-library-folder-card`
- Content Gap：`--spacing-2`

#### States

- Default
- Selected
- Disabled

### L-04.3 Library Folder Detail Layout

#### Structure

1. Cover Summary
2. Episode Grid

#### Components

- Cover Summary
- Library Episode Grid Layout

#### Layout

- Content Page Padding Inline 与 Excerpt List Detail 相同。
- Cover Summary 使用 `--spacing-8` 边距，Episode Grid 使用 `--padding-workbench-media-card-grid-inline`，使未 Hover 时的剧集封面图与 Cover Summary 水平边界齐平。
- Cover Summary 宽度跟随页面可用宽度变化，并在 Split Form 与 Backdrop Form 之间切换。
- Cover Summary 内容：
  - Supporting Content 第 1 行为当前单层文件夹（不含子文件夹）视频与已配对入库有效字幕真实总数（`1 video` / `xx videos` 与 `1 subtitle` / `yy subtitles` 各自按是否为 `1` 独立区分单复数，中间以 2 个英文空格分隔），第 2 行为文件夹路径（本地文件夹路径支持点击在 Finder 中定位该文件夹，父目录回退与失效拦截详见 [`Library and File.md` §8.3](../workbench/Library%20and%20File.md)，Hover 显示同色下划线与 Grab 指针）。
  - Progress Label（仅 Resume 态显示）：`EPxx  MM:SS / MM:SS`（按秒向下取整，目标视频总时长达 `1` 小时时两侧全程补零为 `HH:MM:SS / HH:MM:SS`，同 `C-08.3 Cover Badge`；集数与时间戳之间以 2 个英文空格分隔，不显示百分比）。
  - Action Row：`Resume` / `Play`、`View in Files`（图标 `folder`，跳转至承载该文件夹卡片的 `File` 一/二级列表页并首帧对齐目标文件夹卡片位置，目标文件夹已不在媒体库时拦截并弹出 Toast）、`More`（图标 `dots-three`，弹出菜单项与分组详见 `C-04.1 Context Menu`）。

#### Spacing

- Content Page Padding Inline：`--spacing-8`
- Content Page Padding Top：`--spacing-5`
- Content Page Padding Bottom：`--spacing-5`
- Cover Summary to Episode Grid Gap：`--spacing-4`

#### Scrolling

- Cover Summary：Pinned（保持不透明页面底色遮挡下方滚入内容，底部内边距 `--spacing-4`；随宽度在 Split Form 与 Backdrop Form 间切换高度时，下方滚动区上沿同步跟随）
- Episode Grid：Scrollable（滚动视口紧贴置顶 Cover Summary 容器下沿直通窗口底边，滚动内容顶部内边距 `0px`、底部内边距 `--spacing-5`，初始与滚动裁切上边界均距 Cover Summary `--spacing-4`）
- Vertical Scrollbar：Page Viewport Trailing Edge

#### States

- Empty：无剧集时，在 Cover Summary 下方剩余区域居中显示 Empty State（图标 `video`）
- Unknown / Load Failed：文件夹已不在索引中或加载失败时，页面正文居中显示 Empty State（图标 `video-question`；Unknown 文案 `This page no longer exists.`）

### L-04.4 Library Episode Grid Layout

#### Structure

1. Recent Watching Card Grid

#### Components

- Recent Watching Card Layout

#### Sizes

- Card Minimum Width：`--width-library-recent-card-min`
- Maximum Columns：有 Sidebar `--grid-max-columns-library-with-sidebar`；无 Sidebar `--grid-max-columns-library-without-sidebar`
- Grid Gap：`--gap-library-recent-grid`

### L-04.5 File Page Layout

#### Structure

1. Level 1: Root Folder Card List
   1. Status and Action Row：Action Buttons（`Add Folder`、`Index All`）、Status Indicator
   2. All Folders Header & Root Folder Card List（统一展示全部根目录卡片）
2. Level 2: Subfolder & Direct File List
   1. Status and Action Row
   2. Breadcrumb Navigation：`All Folders` > `[Indexed Path]`
   3. Subfolder Card List（存在子文件夹时）
   4. Episode File Groups（根目录存在直属文件时，排列在子文件夹下方）
3. Level 3: File Card List
   1. Status and Action Row
   2. Breadcrumb Navigation：`All Folders` > `[Indexed Path]` > `[Folder]`
   3. Episode File Groups

#### Components

- Breadcrumb Navigation
- Status Indicator
- Spinner
- Button / Neutral
- Button / Destructive
- Empty State
- Dropdown Menu
- Confirmation Dialog
- File Card Layout
- Rename Dialog Layout
- WebDAV / SMB / FTP / NFS Folder Dialog Layout

#### Layout

- Page Layout：Workbench Titled Page Layout
- 顶栏后退与前进按钮响应三级界面的下钻与返回，顶栏标题恒定为 `Files`。
- Status and Action Row、列表标题、面包屑、单集 `Display Title` 与各级容器/卡片均左边缘对齐。
- Status and Action Row 在已存在根目录的 Level 1 及 Level 2、Level 3 第一行常驻展示，高 36px（`--height-control`）：左侧靠左固定排列 `Add Folder` 按钮与 `Index All` 按钮，右侧靠右对齐状态指示器（二者最小间距 `--spacing-4`，状态文字超长时尾部省略并仍贴齐内容区右边缘）。
- Level 1 无任何已入库根目录时隐藏 Status and Action Row（仅保留主窗口顶栏 `Files`），在页面空状态内容区水平、垂直居中展示引导 Empty State 主体（顶部 `folder-hint` 图标 → 间距 `--spacing-8` → 四条编号规则容器 → 间距 `--spacing-8` → `folder-plus` 图标 + `Add Folder` 按钮）：
  - 四条规则容器不设额外窄上限，宽度动态收缩贴合当前语言与可用宽度下四条规则的实际最大视觉行宽并在页面水平居中，内部四条左对齐，相邻两条间距 `--spacing-4`；`1. `～`4. ` 编号采用等宽数字度量，折行时后续行与首行编号空格后的正文首字左对齐（悬挂缩进）；字号 `--font-size-body`（行高 `20px`）、颜色统一为 `--color-text-secondary`、常规正文与编号字重 `400`，仅第 1 条末尾强调短语（英 `embedded subtitles are not supported yet` / 简 `暂不支持内封字幕` / 繁 `暫不支援內封字幕`，不含句末句号）字重调为 `--font-weight-control`（`500`）：
    1. 英：`1. Added folders must contain videos (20 common formats) and external subtitles (ass / ssa / srt / vtt); embedded subtitles are not supported yet.`｜简：`1. 添加的文件夹需要包含视频（支持 20 种主流格式）和外挂字幕（ass / ssa / srt / vtt），暂不支持内封字幕。`｜繁：`1. 加入的資料夾需要包含影片（支援 20 種主流格式）與外掛字幕（ass / ssa / srt / vtt），暫不支援內封字幕。`
    2. 英：`2. Videos and subtitles in the same directory (excluding subfolders) must share the same name to pair (exact match after removing up to 2 extensions).`｜简：`2. 同一目录下（不包含子文件夹）的视频和字幕需要同名才可以配对（去掉最多 2 级后缀后名称完全相同即可配对）。`｜繁：`2. 同一目錄下（不包含子資料夾）的影片與字幕需要同名才可以配對（去掉最多 2 級副檔名後名稱完全相同即可配對）。`
    3. 英：`3. For example, in the same directory, It's MyGO!!!!![01].mp4 matches It's MyGO!!!!![01].scjp.ass or It's MyGO!!!!![01].srt.`｜简：`3. 例如同一目录下，It's MyGO!!!!![01].mp4 可匹配 It's MyGO!!!!![01].scjp.ass 或 It's MyGO!!!!![01].srt。`｜繁：`3. 例如同一目錄下，It's MyGO!!!!![01].mp4 可匹配 It's MyGO!!!!![01].scjp.ass 或 It's MyGO!!!!![01].srt。`
    4. 英：`4. Once paired, files are automatically grouped and sorted by filename (numbers and letters in ascending order).`｜简：`4. 配对成功后，根据文件名自动进行分组排序（按数字和字母从小到大排序）。`｜繁：`4. 配對成功後，根據檔案名稱自動進行分組排序（按數字與字母從小到大排序）。`
  - 处于正在索引或索引失败状态时，在 `Add Folder` 按钮正下方 `--spacing-3` 处水平居中挂靠可点击的 Status Indicator（出现或消失不改变上方主体居中位置，最小窗口尺寸下不挤压上方主体）。
- 所有带列表层级的第一行（Status and Action Row）与第二行（Level 1 的 `All Folders` 标题行、Level 2 与 Level 3 的面包屑行）在顶部固定冻结，纵向滚动时仅下方列表区域滚动。
- Level 1 统一按添加顺序展示全部根文件夹卡片，顶部标题固定为 `All Folders`，样式为 `--font-size-body`、`--font-weight-control`、`--color-text-primary`；Level 2 子文件夹按扁平化文件夹默认排序排列（详见 `/docs/human/design/workbench/Library and File.md`）。
- 面包屑节点（Level 2 与 Level 3 第二行）：以 `All Folders` 为起点（点击返回 Level 1），样式遵循 `C-05.6 Breadcrumb`。
- Episode File Group（单集文件分组）：视频与字幕按单集 `Display Title` 合一展示为单张圆角卡片容器（视频在上，下方配对字幕按 Data 中的字幕顺序排列；背景 `--color-table-bg`、边框 `--color-border-control`、宽度 `--border-width-control`、圆角 `--radius-settings-group`、内边距 `0`，占满内容区宽度并裁剪圆角）。卡片顶部为标题栏（最小高度 `--height-control`，水平内边距 `--spacing-4`，背景 `--color-file-group-header-bg`），左对齐展示 `Display Title`（14px Medium `--color-text-muted`）；标题栏底部及下方各文件行之间均以与卡片容器等宽的 `--color-border-divider`（宽度 `--border-width-control`）分隔。
- 二、三级空状态与失效态均在顶部固定栏下方的剩余区域居中展示 Empty State：Level 2 无内容时展示图标 `folder`；Level 3 子文件夹内容被清空或 Level 2 / Level 3 路径已不在索引中（`This page no longer exists.`）时展示图标 `folder-question`。异步加载期间展示居中 `Spinner`。
- 移除根目录前弹出 Confirmation Dialog。
- 存在 Index、Add Folder 或 Remove Folder 任务期间，以及数据库压缩进行中时，顶部操作按钮（`Add Folder`、`Index All`）及卡片菜单中的主动变更项（`Index Folder`、`Rename Folder`、`Rename Files`、`Remove Folder`）为 Disabled，被动查看、定位与播放项保持可用。

#### Spacing

- Status and Action Row to All Folders Title / Breadcrumb：`--spacing-5`（仅由 Status and Action Row 底部内边距提供）
- All Folders Title / Breadcrumb to Card List：`--spacing-5`（由第二排底部内边距提供，下方卡片滚动内容顶部内边距为 `0px`，底部内边距为 `--spacing-5`）
- Subfolders to Direct Episode Groups Gap：`--spacing-6`
- Episode Group Gap：`--spacing-4`
- Episode Header Bar Padding Inline：`--spacing-4`
- Action Row Gap：`--spacing-4`
- Card Gap：`--spacing-4`（仅用于独立文件夹卡片之间；单集容器内部文件行紧贴排列，以 1px 等宽分割线分隔）

#### Status Indicator

- 高度：`--height-control`（36px），垂直居中
- 排版规范：字号 14px，字重 500 Medium（`--font-weight-control`），Icon 与文本间距 `--spacing-2`
- 状态映射：
  - 已完成（Completed）：`check-circle`（18px 1.30px `--color-success-text`）+ `--color-success-text`（`Indexed [Folder]`、`Removed [Folder]`）
  - 进行中（In Progress）：`Spinner` + `--color-text-secondary`（`Indexing [Folder]`、`Removing [Folder]`）
  - 失败（Failed）：`warning`（18px 1.30px `--color-danger-text`）+ `--color-danger-text`（`Index Failed: [Folder]`、`Removal Failed: [Folder]`）
  - 闲置（Idle）：无左侧图标，`--color-text-secondary`（`Last Updated: yyyy-MM-dd HH:mm:ss` / `Last Updated: -`）。层级切换或重新进入时若无进行中操作则恢复闲置状态。
- 点击交互：除从未索引（`Last Updated: -`）外，其余状态下状态文字支持点击（Hover 显示与当前文字同色下划线，Pointer 为 Grab，单击直接打开对应单文件夹任务 `Index`、`Add Folder`、`Remove Folder` 的 `Task Info` 详情弹窗；若该任务记录已被删除则弹出 Toast 提示）。文本选词与拖拽分流详见 `UI Text Selection Rules.md`。

### L-04.6 File Card Layout

- Card Container：
  - Baseline Height：68px（标准双行文本时）
  - Padding：`--spacing-4`
  - Standalone Folder Card：圆角 `--radius-control`，边框 `--color-border-control`，默认背景 `--color-table-bg`，Hover 背景 `--color-row-hover`（无整卡 Pressed 态；除右侧 `dots-three` 按钮外主体指针为 `Grab`，左键单击进入下一级目录，支持原地拖选文字）
  - Episode Group File Row（单集容器内视频/字幕卡片）：无独立外边框与圆角，默认背景透明（透出外层单集卡片 `--color-table-bg`），Hover 背景 `--color-row-hover`（无整卡 Pressed 态；除右侧 `dots-three` 按钮外主体指针为 `Grab`，左键单击执行与右键菜单首项一致的 `Play` / `Resume`［字幕卡片在当次播放会话挂载该条字幕］，支持原地拖选文字）
- Anatomy：Icon Container + `--spacing-4` + Text Column + Spacer + Trailing Actions
- Alignment：
  - 基准态（双行文本 36px）：图标底容器（36×36px）与文本列顶部对齐（距顶 16px）；右侧操作区（高 32px）垂直居中（上下各 18px，右边距 16px）
  - 多行展开态：文本折行撑开卡片时，左侧图标底容器（距顶 16px）与右侧操作区（距顶 18px）保持基准位置锁定，卡片向下延伸并保持底部 16px 边距
- Icon：
  - Size：`--size-card-icon-container`（36×36px），无底框系统强调色同色深浅大图标
  - Mapping：本地文件夹为 `folder`，WebDAV 文件夹为 `folder-webdav`，SMB 文件夹为 `folder-smb`，FTP 文件夹为 `folder-ftp`，NFS 文件夹为 `folder-nfs`，视频为 `video`，字幕为 `subtitles`
- Text Column：
  - Line 1：Title（`--font-size-body` / `--font-weight-control` / `--color-text-primary`）
  - Line 2：Subtitle（`--font-size-caption` / Regular / `--color-text-muted`）：文件夹卡片展示路径（WebDAV、SMB、FTP 与 NFS 路径解码为可读字符展示）；视频文件行依次展示 `<简化分辨率>  <HDR 标准>  <视频编码>  <时长>  <文件大小>`（分辨率归为 `8K`、`4K`、`2K`、`1080P`、`720P`、`576P`、`480P`、`360P`、`240P`、`144P` 十档，HDR 标准仅对 HDR 视频按 `Dolby Vision` / `杜比视界` / `杜比視界` > `HDR10+` > `HDR10` > `HLG` 优先级展示单一最高项，编码采用 `HEVC`、`AVC` 等简写，时长为按秒向下取整的 `MM:SS` / `HH:MM:SS`；`File Info` 保持原始像素宽高、完整编码写法与毫秒级时长）；字幕文件行依次展示 `<原始台词数>  <有效台词数>  <文件大小>`；文件行相邻项以 2 个英文空格分隔，未就绪或缺失项直接省略
  - Line Gap：`--spacing-1`
  - Wrapping：所有文本完整展示，字符折行，不截断
- Trailing Actions：
  - 文件夹卡片最右侧常驻不可点击的 `caret-right` 指示箭头（`--size-card-chevron` 16px，`--color-text-muted`），`dots-three` 按钮位于其左侧（间距 `--spacing-2`）；文件卡片无 `caret-right` 箭头，最右侧仅保留 `dots-three` 按钮。
  - `dots-three` 纯图标按钮（32×32px，圆角 8px，图标 21px）默认隐藏，仅在卡片 Hover 或该卡片菜单打开时显示；Hover 按钮自身及通过该按钮打开菜单时底色为 `--color-row-selected`，Pressed 底色为 `--color-row-action-bg-pressed`（按住该按钮时卡片自身维持 Hover 背景色）。
  - `Add Folder` 弹出菜单：`Local Folder`（`folder`）+ `WebDAV Folder`（`folder-webdav`）+ `SMB Folder`（`folder-smb`）+ `FTP Folder`（`folder-ftp`）+ `NFS Folder`（`folder-nfs`）
  - 卡片弹出菜单（支持左键点击 `dots-three` 按钮或在卡片任意区域右键弹出，单集分组顶部标题栏除外；右键打开菜单期间卡片保持 Hover 背景，`dots-three` 按钮不进入 `Open` 状态）：各级卡片与文件行的菜单项及 `Menu Divider` 分组详见 `C-04.1 Context Menu`。

## 3.5 Search and Excerpt

### L-05.1 Excerpt List Overview Layout

#### Structure

1. Action Bar
2. Adaptive Excerpt List Card Grid

#### Components

- Search Field
- Status Indicator / Workbench Status Indicator
- Button / Neutral
- Menu
- Excerpt List Card Layout
- Empty State

#### Layout

- Page Layout：Workbench Titled Page Layout
- Action Bar 保持 `--spacing-8` 边距：左侧依次为搜索框（占位提示 `Search excerpt lists`，进入页面不自动聚焦，输入内容在 App 运行期间保留、清除或重启后清空，仅实时匹配摘录集名称）、排序按钮（图标为 `arrows-down-up`，文字为当前选中的排序方式）与新建按钮（Neutral，带 `plus` 图标，文案 `New Excerpt List`），右侧靠右对齐统计文本（`xx excerpt lists  yy cues`，样式同 Workbench Status Indicator，随搜索结果实时变化并跨匹配摘录集去重，其中 `yy cues` 与卡片封面徽章仅统计有效字幕）；卡片网格使用 `--padding-workbench-media-card-grid-inline`，使未 Hover 时的卡片封面左边缘与搜索框左边缘齐平。
- Action Bar 顶部固定置顶、下方卡片网格独立纵向滚动及搜索框宽度与统计文本换行规则同 `L-04.1 Library Overview Layout`。
- 空状态：没有任何摘录集时隐藏 Action Bar（并清空残留搜索词）——若 `File` 同时无任何已入库文件夹，正文居中显示带 `Go to Files` 按钮的 Empty State（图标 `folder-hint`，文案 `Add a folder to get started.`）；若已有已入库文件夹，正文居中显示带 `+ New Excerpt List` 按钮的 Empty State（图标 `excerpt-hint`，文案 `Create an excerpt list to save cues.`）。有摘录集但搜索无匹配结果时保留 Action Bar，下方居中显示 Empty State（图标 `search-no-results`）。

#### Ordering

- 排序菜单：Radio Menu，与排序按钮左边缘对齐，选项依次为 `编辑时间：从晚到早`（`Date Edited: Newest to Oldest`，默认）、`编辑时间：从早到晚`（`Date Edited: Oldest to Newest`）、`创建时间：从晚到早`（`Date Created: Newest to Oldest`）、`创建时间：从早到晚`（`Date Created: Oldest to Newest`）。
- 排序规则：默认按列表编辑时间从晚到早排列（各时间项在时间相同时按创建先后同向兜底；编辑时间更新边界与目标摘录集菜单排序联动详见 `/docs/human/design/workbench/Excerpt and Export.md`）。排序选择持久化保存。

#### Sizes

- Search Field Width：`--width-overview-search-field`（Minimum Width：`--min-width-overview-search-field`）
- Action Bar to Grid Gap：`--spacing-4`
- Action Bar Height：`--height-control`
- Action Bar Item Gap：`--spacing-4`
- Action Bar Row Gap：`--spacing-2`
- Card Minimum Width：`--width-library-recent-card-min`
- Maximum Columns：有 Sidebar `--grid-max-columns-library-with-sidebar`；无 Sidebar `--grid-max-columns-library-without-sidebar`
- Grid Gap：`--gap-library-recent-grid`

### L-05.2 Excerpt List Card Layout

#### Structure

1. Cover Region
2. Excerpt List Name
3. Description

#### Components

- Media Card
- Cover
- Information Badge / Cover Badge
- Menu / Context Menu

#### Sizes

- Minimum Width：`--width-library-recent-card-min`
- Content Gap：`--spacing-2`

#### Context Menu

- 菜单项与 `Menu Divider` 分组详见 `C-04.1 Context Menu`。

#### States

- Default
- Selected
- Disabled

### L-05.3 Excerpt List Detail Layout

#### Structure

1. Cover Summary
2. Toolbar
3. Table

#### Components

- Cover Summary
- Search / Excerpt Toolbar Layout
- Search / Excerpt Table Layout

#### Layout

- Cover Summary、Toolbar 与 Table Content Region 使用相同宽度和水平边界。
- Cover Summary 宽度跟随页面可用宽度变化，并在 Split Form 与 Backdrop Form 之间切换。
- Cover Summary 内容：
  - Supporting Content 第 1 行为完整有效台词总数量与创建时间（`xx cues  Created on yyyy-MM-dd`，不受列表内搜索与筛选影响，中间以 2 个英文空格分隔），第 2 行为摘录列表描述（未填写或仅含空白/换行时直接留白；仅当描述发生单行截断或包含换行时支持点击在原地展开详情浮层，Hover 显示同色下划线与 Grab 指针）。
  - Progress（`Resume` 与 `Play` 态均显示，`Disabled` 态隐藏）：Progress Label 为 `#x / yy  台词内容`，Progress Bar 比例为 `x / yy`（`yy` 为当前搜索与筛选下的有效台词数，与下方 Toolbar 统计一致；`Resume` 态对应命中的目标台词及其在当前搜索、筛选、排序下的序号 `x`，`Play` 态统一为 `#1 / yy` 及当前第 1 条有效台词；序号与台词内容之间以 2 个英文空格分隔，超出单行或遇换行均在末尾以 `...` 截断）。
  - Action Row：`Resume` / `Play`（已同步状态下当前搜索与筛选无有效台词时为 Disabled `Play`；未刷新冻结状态下后台在当前搜索与筛选下已无有效台词时点击拦截并弹出右下角 3 秒 `No Available Cues` Toast）、`Add Cues`（图标 `plus`，采用与 `Library` 二级详情页 `View in Files` 同规格的图标 + 文字次按钮，宽窗 `Button / Neutral`、窄窗 `Button / Cover Summary`，无论摘录集是否为空或后台是否正在索引均常驻可用，不展示悬停 Tooltip，点击打开 `L-06.13 Add Cues Dialog Layout`）、`More`（图标 `dots-three`，弹出菜单项与分组详见 `C-04.1 Context Menu`；确认删除当前摘录集后自动退回 Excerpt 一级界面）。

#### Spacing

- Page Padding Inline：`--spacing-8`
- Cover Padding Top：`--spacing-5`
- Cover Padding Bottom：`--spacing-2`
- Pinned Toolbar Padding Top：`--spacing-5`（吸顶时与顶栏底边保持页面标准顶部留白，并保留不透明页面底色遮挡后方滚动内容；未滚动时叠加 `Cover Summary` 底部 `--spacing-2` 内边距，与封面简介之间总间距为 `28px`）
- Pinned Region Item Gap：`--spacing-3`
- Page Padding Bottom：`--spacing-5`，与 Workbench Titled Page Layout 一致

#### Scrolling

- Vertical Scroll Context：Single Page Viewport
- Cover Summary：Scrollable
- Toolbar 与 Table Header：Pinned
- Vertical Scrollbar：Page Viewport Trailing Edge

#### States

- Default
- Empty List：列表无有效内容（含新建空列表、台词清空或列表内仅剩不可用台词），正文居中展示 Empty State（图标 `excerpt`）
- Unknown：在二级界面以外删除摘录集后返回该页（如进入播放页后在 `Command Panel -> Recent Excerpt Lists` 删除摘录集再退出播放页，或通过顶栏历史导航回到已删除摘录集），页面正文居中展示 Empty State（图标 `excerpt-question`），文案 `This excerpt list is no longer in the library.`（再次点击顶栏后退返回 `Excerpt` 一级界面）

### L-05.4 Search / Excerpt Toolbar Layout

#### Structure

1. Default：
   - Row 1：从左到右依次为 Search Field（占位提示 `Search cues`；自适应撑满整行剩余宽度）、Filter Trigger（带 18px 图标与 `Filter` / `筛选` 文本）、Sort Trigger（图标为 `arrows-down-up`，文字为当前选中的排序方式；点击展开与按钮左边缘对齐的 Radio Menu）
   - Row 2（与下方表格左外框左对齐）：Result Count（Search 为 `xx results`，未输入搜索词时不显示；Excerpt 为 `yy cues`，仅统计当前搜索与筛选下的有效台词）
2. Select Mode：
   - Row 1（与下方表格等宽，左侧与表格左外框对齐）：从左到右依次为 Selected Count（按总可选行数是否为 `1` 显示 `x / 1 row selected` 或 `xx / yy rows selected`，可选行数不含 Unavailable 行，样式同 Result Count 且保持完整显示不截断）、Selection Banner 文案（`点击行选择，Shift+点击连选` / `Click a row to select, Shift+click for a range`，宽度不足时优先缩减并尾部省略 `...`）、靠右对齐表格右外框的 `Exit Selection` 按钮（Button / Neutral，带 18px `sign-out` 图标）
   - Row 2（与下方表格左外框左对齐，单行空间不足时自动换行）：前 3 个通用 Neutral 按钮从左到右固定为 `Export to Anki`（图标 `export`）、`Copy Deep Links`（图标 `link-simple`）、`Copy Table`（图标 `copy`）；Search 表格其后接 `Save to Excerpt List`（Neutral，图标 `arrow-right`），Excerpt 表格其后依次接 `Move to`（Neutral，图标 `arrow-right`）、`Duplicate to`（Neutral，图标 `arrow-right`）、`Remove Cue`（Destructive，图标 `bookmark-simple-slash`）；上述 7 个批量操作按钮不设快捷键与 Tooltip

#### Components

- Search Field
- Status Indicator / Workbench Status Indicator
- Button / Neutral
- Button / Destructive
- Menu
- Information Badge / Task Count Badge

#### Sizes

- Row Height：`--height-control`
- Row Gap：`--spacing-2`
- Item Gap：`--spacing-4`
- Bottom Gap：`--spacing-2`
- Width：Fill Parent Content Width

#### States

- Default：Row 1 展示搜索、筛选与排序控件，Row 2 左对齐展示 Result Count
- Select Mode：隐藏搜索、筛选与排序控件；Row 1 展示已选计数、批量选择提示文案与靠右的 Neutral「退出选择」按钮，Row 2 左对齐展示批量操作按钮组
- Filter Dialog Open
- Calculating

### L-05.5 Search / Excerpt Table Layout

#### Structure

1. Fixed Header
2. Scrollable Body
3. Horizontal Scrollbar

#### Components

- Table
- Table Header Cell
- Table Header Cell / Selection
- Table Row
- Table Cell / Text
- Table Cell / Interactive Text
- Checkbox / Table Selection Checkbox
- Scrollbar / Horizontal

#### Layout

- Fixed Header 与 Scrollable Body 使用相同宽度和水平边界，横向滚动时同步移动。
- Horizontal Scrollbar：Page Viewport Bottom Edge，长度与 Table 宽度一致。
- 空状态（无数据）时 Fixed Header 隐藏（高度为 0，不显示列名与分割线），正文在剩余可视空白区域居中展示 Empty State。

#### Ordering

- Search：支持 `默认排序`（`Default Order`，默认；按文件夹、视频、Data 中的字幕顺序、Cue 时间升序）、`时长：从短到长`（`Duration: Shortest to Longest`）、`时长：从长到短`（`Duration: Longest to Shortest`）、`字符数量：从少到多`（`Character Count: Fewest to Most`）、`字符数量：从多到少`（`Character Count: Most to Fewest`）；按单条台词精确毫秒时长或字符数排序时，相同条件下均按 `默认排序` 正序兜底，首屏与搜索完成后的顺序一致，搜索进行中切换排序立即重新搜索。排序选择持久化保存，并与 Command Panel 搜索结果保持一致
- Excerpt：支持 `添加时间：从早到晚`（`Date Added: Oldest to Newest`，默认）、`添加时间：从晚到早`（`Date Added: Newest to Oldest`，与 `添加时间：从早到晚` 互为倒序；批量保存时按保存前列表从上到下的顺序写入）、`时长：从短到长`（`Duration: Shortest to Longest`）、`时长：从长到短`（`Duration: Longest to Shortest`）、`字符数量：从少到多`（`Character Count: Fewest to Most`）、`字符数量：从多到少`（`Character Count: Most to Fewest`）；按单条台词精确毫秒时长或字符数排序时，相同条件下均按 `添加时间：从早到晚` 正序兜底（表格第 5 列表头列名保持 `Date Added` / `添加日期` / `加入日期`）。各 Excerpt List 的搜索词、筛选与排序相互独立（筛选与排序持久化保存，搜索词重启后清空）

#### Sizes

- Header Height：`--height-table-header`
- Row Minimum Height：`--min-height-table-row`
- Row Padding Block：`--padding-table-row-y`
- Cell Padding Leading：`--padding-table-cell-leading`
- Cell Padding Trailing：`--padding-table-cell-trailing`

#### Column Widths

- Selection
  - Mode：Fixed
  - Width：`50pt`
  - Alignment：Horizontal Center
- Display Title
  - Mode：Weighted
  - Weight：`3`
  - Minimum Width：`180pt`
- Cues
  - Mode：Weighted
  - Weight：`6`
  - Minimum Width：`240pt`
- Time Range（格式同 `C-13.1` `Time Range`）
  - Mode：Weighted
  - Weight：`2`
  - Minimum Width：`220pt`
- Date Added
  - Presence：Excerpt
  - Mode：Weighted
  - Weight：`2`
  - Minimum Width：`120pt`
- Overflow：Horizontal Scroll

#### States

- No Folders（仅 Search）：`File` 无任何已入库文件夹时隐藏页内 Toolbar 与表头，整页居中展示带 `Go to Files` 按钮的 Empty State（图标 `folder-hint`，文案 `Add a folder to get started.`）
- Empty Query：Search 已有已入库文件夹但未输入搜索词，表头隐藏，正文居中展示 Empty State（图标 `search-hint`，文案 `Enter keywords to search cues.`）
- Calculating
- Results：有数据，正常展示表头与数据行
- Select Mode
- Empty Results：Search 或 Excerpt 搜索/筛选结果为 0 条，表头隐藏，正文居中展示 Empty State（图标 `search-no-results`）

## 3.6 Dialogs

### L-06.1 Edit Cover Dialog Layout

#### Structure

1. Header
   1. Title：`Edit Cover`
   2. Close Button
2. Cover Region
   - Default：Cover / Editor Action
   - Image Selected：Cover Crop Editor
3. Support Text
4. Footer
   1. Cancel
   2. Save

#### Components

- Dialog
- Cover
- Cover Crop Editor
- Button / Neutral
- Button / Primary

#### Sizes

- Width：`--width-dialog-small`
- Cover Region：内容宽度，`--aspect-library-cover`

#### Spacing

- Region Gap：`--gap-cover-dialog-region`
- Footer Action Gap：`--spacing-4`

#### States

- Preview
  - Content：Current Cover or Default Cover
- Hovering Cover Action
- Crop Editing
- Saving

### L-06.2 Excerpt List Editor Dialog Layout

#### Structure

1. Header
   1. Title：`New Excerpt List` 或 `Edit Excerpt List`
   2. Close Button
2. Main Region
   1. Cover Region
      1. Cover / Editor Action
      2. Cover Crop Editor
      3. Support Text
   2. Form Region
      1. Excerpt List Name Field
      2. Description Field
3. Footer
   1. Cancel
   2. Save

#### Components

- Dialog
- Cover
- Cover Crop Editor
- Text Field
- Text Area
- Button / Neutral
- Button / Primary

#### Layout

- Width：窗口宽度不小于 `--width-dialog-x-large` 加两侧 `--margin-dialog-window-x` 时为 `--width-dialog-x-large`，否则为 `--width-dialog-small`
- Main Region：`--width-dialog-x-large` 时 Two Columns, Top Aligned；`--width-dialog-small` 时 One Column，Cover Region 在上，Form Region 在下，间距为 Column Gap
- Cover Width：`--width-dialog-small` 减两侧 `--inset-dialog`，两种排版相同
- Form Region Width：Two Columns 时为剩余宽度；One Column 时与 Cover Width 相同
- Description Field 的 Container 高度：Two Columns 时底边与 Cover 下方 Support Text 第 1 行底边对齐；One Column 沿用同一高度

#### Spacing

- Region Gap：`--gap-cover-dialog-region`
- Column Gap：`--spacing-6`
- Cover to Support Text Gap：`--spacing-3`
- Field Gap：`--spacing-2`
- Footer Action Gap：`--spacing-4`

#### States

- New
- Edit
- Validation Error
- Saving

### L-06.3 Rename Dialog Layout

#### Structure

1. Header（顶部固定）
   1. Title：`Rename Folder` 或 `Rename Files`
   2. Close Button
2. Info Region（中间自适应滚动区）：Settings 风格分组卡片
   - `Rename Folder`：`Folder Info`（Location、Folder Count、Video Count、Subtitle Count）
   - `Rename Files`：`File Info`（Current Name、Extensions、Folder Path、Video Count、Subtitle Count）
3. Footer（底部固定）
   1. New Name Field（纵向标签、单行输入框与下方提示/报错共用槽位）
   2. Actions：`Cancel`、`Rename`

#### Components

- Dialog
- Text Field
- Spinner
- Scrollbar / Vertical
- Button / Neutral
- Button / Primary

#### Layout

- Width：`--width-dialog-large`
- 采用顶部固定 Header、中间仅 Info Region 自适应滚动（内容未超出窗口可用高度时紧贴内容且无滚动条；仅矮窗口或长文本折行溢出时独立垂直滚动，滚动条位于右侧 `--inset-dialog` 通道内并保留上下 `--spacing-1` 防裁切余量）、底部固定 `New Name` 与操作按钮的纵向单列结构。
- Info Region 复用 `L-06.8` 的只读属性分组卡片（小标题 `--font-size-body`、字重 `600`、左右内边距 `--spacing-4`；卡片内各只读行四边内边距均为 `--spacing-4`，无最小行高约束，行内右侧属性值多行自然折行）：
  - `Rename Folder` 的 `Folder Info` 4 行数据口径与 `L-06.8 Folder Info` 一致（远程路径解码展示；根目录汇总其路径范围内含入库配对视频的全部媒体文件夹去重数，非根目录扁平文件夹沿用单层口径且含在库视频时显示 `1`）；
  - `Rename Files` 的 `File Info` 5 行依次展示公共名 `Current Name`、按「当前视频排第 1、其余配对字幕按 Data 既定字幕顺序」保留的带前导 `.` 后缀并以 `, ` 连接的 `Extensions`、解码后的父文件夹路径 `Folder Path`、视频数 `Video Count`（现行逻辑为 `1`）及配对字幕数 `Subtitle Count`。
- `New Name` 标签独占一行，样式同上方分组小标题（`--font-size-body`、字重 `600`、左内边距 `--spacing-4`）；输入框下方间距 `--spacing-1`、左内边距 `--padding-field-x` 处为提示与报错共用槽位（`--font-size-caption`，至少 1 行，多行自然折行）：默认展示柔和灰色（`--color-text-muted`）修改真实名称提示文案；点击 `Rename` 在弹窗内直接执行（不计入 `Tasks` 且不弹 Toast）——前置格式校验未通过时当场以红色（`--color-danger-text`）报错文案覆盖提示并显示红框（不进入转圈与禁用态），通过前置格式校验进入后台改名与写库期间主按钮变为 Disabled、左侧展示 `Spinner` 且文案切换为 `Renaming`（同时暂时禁用输入框、`Cancel`、右上角关闭按钮与 `Esc`），成功时直接关闭弹窗，冲突拦截或执行/写库失败时停止转圈、恢复控件可用并停留在弹窗内展示红框与红色报错文案（切换应用语言时实时更新文案，均不自动转移焦点）；用户在输入框内重新编辑文字发生任意变化时（输入法未上屏组字期间不提前触发）红框与报错立即消失并恢复默认灰色提示，待下次点击 `Rename` 时重新校验。

#### Spacing

- Region Gap：`--spacing-4`
- Group Title to Card / Field Gap：`--spacing-2`
- Field to Hint / Validation Message Gap：`--spacing-1`
- Footer Action Gap：`--spacing-4`

#### States

- Default
- Validation Error
- Renaming（输入框、`Cancel`、右上角关闭按钮、`Esc` 与主按钮均为 Disabled，主按钮内左侧展示 `Spinner` 且文案切换为 `Renaming`）

### L-06.4 WebDAV / SMB / FTP / NFS Folder Dialog Layout

#### Structure

1. Step 1: Connection
   1. Header：`WebDAV Folder`、`SMB Folder`、`FTP Folder` 或 `NFS Folder` + Close Button
   2. Form Region：
      - `WebDAV Folder`：`Address Field`、`Username Field`、`Password Field`（密文掩码）
      - `SMB Folder`：`Address Field`、`Port Field`（默认预填 `445`）、`Username Field`、`Password Field`（密文掩码）
      - `FTP Folder`：`Address Field`、`Port Field`（默认预填 `21`）、`Username Field`、`Password Field`（密文掩码）
      - `NFS Folder`：`Address Field`
   3. Footer：`Cancel`、`Connect`
2. Step 2: Folder Browser
   1. Header：`WebDAV Folder`、`SMB Folder`、`FTP Folder` 或 `NFS Folder` + Close Button
   2. Breadcrumb Navigation
   3. Browser Card List
   4. Footer：左侧 `Back`；右侧 `Cancel`、`Add Current Folder` / `Add 1 Folder` / `Add N Folders`

#### Components

- Dialog
- Text Field
- Breadcrumb Navigation
- Watch Status Badge
- Spinner
- Empty State
- Scrollbar / Vertical
- Button / Neutral
- Button / Primary

#### Layout

- Step 1 Width：`--width-dialog-medium`；Form Region 为左 Label（宽度取当前应用语言下该表单最长单行标签的自然宽度）、右输入框的双列水平布局；`Address` 必填（粘贴百分号编码链接时即时还原为可读字符；`WebDAV Folder`、`SMB Folder`、`FTP Folder` 与 `NFS Folder` 未带对应协议前缀时点击 `Connect` 自动补全 `http://`、`smb://`、`ftp://` 或 `nfs://` 解析，不修改输入框内容；`NFS Folder` 支持斜杠路径或 `主机:/导出路径` 写法并由后台自动连接标准 `2049` 端口），`SMB Folder` 与 `FTP Folder` 的 `Port` 必填且分别默认预填 `445` 与 `21`，`Username` 与 `Password` 选填（留空以匿名/访客方式访问），均无占位提示；仅最下方输入框下预留 1 行 Validation Message（左边缘与输入框内文本左对齐），成功加载初始目录列表前的任何报错均停留在 Step 1 显示红字。
- Step 2 Width：`--width-dialog-x-large`，Height：`--height-task-panel`；Header、Breadcrumb 与 Footer 固定，中间列表垂直滚动，滚动条位于右侧 `--inset-dialog` 通道内（从 Header 下方跨过 Breadcrumb 贯通至 Footer 上方）。
- Breadcrumb Navigation：以 Step 1 所填地址对应的目录名称或主机名称为起点（不展示或回退至更上层父目录）。
- Browser Card List：仅展示文件夹（或 SMB 顶层共享文件夹、NFS 顶层导出目录）、受支持的视频与字幕文件（文件夹在上、文件在下，按名称排序）。文件夹行拆分为左侧文件夹主卡片与右侧独立的 `>` 进入按钮（间距 `--spacing-4`）：左侧主卡片复用 `L-04.6 File Card Layout` 单行形态（高度 `68px`、内边距 `--spacing-4`、图标底容器 `36×36px`、标题 `--font-size-body` Medium 单行尾部截断；已添加文件夹在主卡片内部右侧展示复用 `Watch Status Badge` `Finished` 样式的 `Added` / `已添加` / `已加入` 胶囊标签）；右侧 `>` 按钮与主卡片等高（圆角 `--radius-control`、边框 `--color-border-control`、水平内边距 `--padding-control-x`、居中 `caret-right` 图标 `--size-card-chevron`，右边缘与底部主按钮右边缘对齐）。文件卡片无右侧 `>` 按钮，右边框与上方文件夹主卡片右边框对齐。
- 交互与选中态：文件卡片与已添加文件夹（或其子目录）主卡片本体不可点击选中，无 Hover 与 Pressed 效果。未添加文件夹主卡片支持单击切换同层级多选（未选中时默认背景 `--color-table-bg`、Hover `--color-row-hover`、Pressed `--color-file-folder-card-bg-pressed`、边框 `--color-border-control`；选中时复用 `Filter Chip` 选中态样式，背景 `--color-filter-chip-selected-bg`、Hover `--color-filter-chip-selected-bg-hover`、Pressed `--color-filter-chip-selected-bg-pressed`、边框 `--color-filter-chip-selected-content`）。所有文件夹（含未添加与已添加文件夹）右侧独立的 `>` 按钮均支持单击进入下一级子目录（默认背景 `--color-table-bg`、Hover `--color-row-hover`、Pressed `--color-file-folder-card-bg-pressed`；图标默认 `--color-text-muted`，Hover 与 Pressed 为 `--color-text-primary`）。进入子目录、点击面包屑跳转或点击 `Back` 返回 Step 1 时清空当前选中项；`Back` 返回 Step 1 时保留已输入的表单内容，仅关闭弹窗时清空。

#### Spacing

- Region Gap：`--spacing-4`（Step 2 列表滚动区顶、底无额外 `--spacing-1` 光圈预留，紧贴上方面包屑与下方 Footer 各 `--spacing-4` 边界裁切）
- Step 1 Field Gap：`--spacing-5`（仅作用于相邻输入行之间，不增加末行到底部按钮区的距离）
- Step 2 Card Gap / Enter Button Gap：`--spacing-4`
- Label to Field Gap：`--spacing-4`
- Footer Action Gap：`--spacing-4`

#### States

- Step 1 - Default
- Step 1 - Validation Error
- Step 1 - Connecting（全部输入框与主按钮为 Disabled，主按钮内左侧展示 `Spinner` 且文案切换为 `Connecting`；`Cancel`、右上角关闭按钮与 `Esc` 保持可随时取消关闭）
- Step 2 - Loaded（未选中子文件夹时底部主按钮显示 `Add Current Folder`，点击添加当前目录自身；选中 1 个或多个子文件夹时分别显示 `Add 1 Folder` / `Add N Folders`，点击按从上到下顺序依次入队添加；当未选中任何文件夹，且处于 `SMB Folder` 主机顶层共享文件夹列表、`NFS Folder` 主机顶层导出目录列表、当前目录自身已添加、或当前层级下所有子文件夹均已添加时，主按钮为 Disabled）
- Step 2 - Loading Subfolder（列表区居中展示 `Spinner`，`Add` 为 Disabled）
- Step 2 - Load Failed / Empty（列表区居中展示 `Empty State`：无可用项为图标 `folder`，子目录加载失败为图标 `folder-question` 且 `Add` 为 Disabled）

### L-06.5 Export to Anki Dialog Layout

#### Structure

1. Header
   1. Title：`Export to Anki`
   2. Close Button
2. Form Region
   1. Card Columns（`Front`、`Back` 并列两列）
      1. Front：标题行（`Front` 标题与右侧紧邻的 `+` 添加按钮）与下方白色卡片放置区
      2. Back：标题行（`Back` 标题与右侧紧邻的 `+` 添加按钮）与下方白色卡片放置区
   2. File Name Field
   3. Location Field：Text Field 与 Icon Button / Default（`folder-open`）
3. Footer
   1. Cancel
   2. Export

#### Components

- Dialog
- Dropdown Menu
- Text Field
- Icon Button
- Button / Neutral
- Button / Primary

#### Layout

- Width：`--width-dialog-large`
- Form Region 单列，占满内容宽度；超出窗口高度时中间表单区域垂直滚动，Header 与 Footer 固定。
- Card Columns：包含 `Front` 与 `Back` 两列等宽卡片列（间距 `--spacing-5`）：
  - 顶部标题行：`Front` / `Back` 标题（`--font-size-body`，字重 `600`，左内边距 `--spacing-2` 与卡片内数据对象左边缘对齐），右侧紧邻 `+` 按钮（间距 `--spacing-1`，容器 `--size-anki-export-add-button: 24px`，图标 `--size-anki-export-add-icon: 16px`）。
  - 下方白色卡片容器：固定高度 `--height-anki-export-card-box`（`312px`，固定容纳全部 7 个数据对象），背景 `--color-bg-control`，边框 `--color-border-control`，圆角 `--radius-control`，内边距 `--spacing-2`；为空时不显示占位提示。
- 数据对象添加、删除与拖拽交互：
  - 同一面（`Front` 或 `Back`）内不重复添加同一数据对象；不同面之间可独立添加同一数据对象。
  - 当该面剩余未添加项 $\ge 2$ 个时，点击 `+` 在按钮正下方左对齐弹出 `Dropdown Menu`，按固定标准顺序展示剩余未添加项，点击后追加至该面末尾；当仅剩 1 个未添加项时，点击 `+` 不弹出菜单，直接将该项追加至末尾；当 7 个数据对象全部添加后，`+` 按钮变为 `Disabled`。
  - 数据对象高度 `--height-filter-chip`（`32px`），左侧为 6 点拖拽手柄（`dots-six-vertical`，`--size-anki-export-drag-handle: 12px`），右侧为删除按钮（`✕`，容器 `--size-anki-export-badge-remove-button: 20px`，图标 `--size-anki-export-badge-remove-icon: 12px`，圆角 `--radius-anki-export-badge-remove-button: 9999px`，右缘与顶/底各距条目边缘 `6px` 等距，Hover 时显示 `--color-bg-hover` 背景，Pressed 时显示 `--color-bg-pressed` 背景，图标颜色保持 `--color-text-muted` 不变）。
  - 数据对象仅在所属白色卡片内部沿垂直方向（一维）上下拖拽排序；拖拽中数据对象本体呈半透明（`--opacity-anki-export-dragging: 0.5`）跟随移动，越过相邻项时实时换位。
- 导出排版（所见即所得）：卡片正面与背面内容严格按 Front、Back 区域内自上而下的视觉顺序渲染；未放入卡片的不导出。
- File Name 与 Location 为左 Label（宽度取当前应用语言下该表单最长单行标签的自然宽度）、右输入框的双列水平布局；Location 为单行 Text Field，两项下方均预留 1 行 Validation Message（左边缘与输入框内文本左对齐）；文件夹按钮（`32×32px` 容器，图标 `folder-open`）位于 Location 输入框右侧，容器左边缘距 Location 输入框右边框 `--spacing-1`（`4px`），且容器右边缘向右超出上方 File Name 输入框右边框 `--spacing-1`（`4px`）。
- 默认：Front 放置 `Audio`，Back 放置 `Cue Text`；Location 为上次选择的文件夹。卡片布局与 Location 重新启动后保留，Search 与 Excerpt 共用；File Name 每次打开时按本地时间重新生成为 `CueSeeker - yyyy-MM-dd HH-mm-ss.apkg`。

#### Spacing

- Region Gap：`--spacing-4`
- Group Gap：`--spacing-4`
- Field Gap：`--spacing-3`
- Label to Content Gap：`--spacing-2`
- Side Title to Add Button Gap：`--spacing-1`
- Label to Field Gap：`--spacing-4`
- Location Field to Folder Button Gap：`--spacing-1`
- Card Layout Column Gap：`--spacing-5`
- Badge Gap：`--spacing-3`
- Footer Action Gap：`--spacing-4`

#### States

- Default
- Validation Error
  - File Name 或 Location 为空或非法时报错。
  - 点击 Export 时若 Front 或 Back 为空则拦截导出，对应白色卡片边框变红（`--color-danger-text`）并在卡片内居中显示红色错误提示；添加任意数据对象后错误状态自动清除。

### L-06.6 Filter Dialog Layout

#### Structure

1. Header
   1. Title：`Filter`
   2. Close Button
2. Sections：Duration、Characters、Language、Watch Status、Folder，从上到下
   1. Section Header：图标、名称与选中数量
   2. Filter Chip：每个选项一个（Excerpt 下各选项计数仅统计有效台词）
3. Footer
   1. Reset
   2. Cancel
   3. Show：Search 空搜索词时按对话框内已选筛选条件数为 `Apply 0 filters` / `Apply 1 filter` / `Apply N filters`，非空搜索词时为 `Show 1 result` / `Show N results`；Excerpt 为 `Show 1 cue` / `Show N cues`（仅统计有效台词）；总数未知时为 Spinner 与 `Calculating`

#### Components

- Dialog
- Filter Chip
- Information Badge / Task Count Badge
- Spinner
- Button / Neutral
- Button / Primary

#### Layout

- Width：`--width-dialog-x-large`
- Height：`--height-filter-dialog`；Header 与 Footer 不动，Sections 滚动，内容不足时下方留空
- Section Header：图标 `--size-control-icon`；名称 `--font-size-control`、Medium；颜色 `--color-text-secondary`
- Filter Chip 从左到右排列，宽度不足时换行
- Characters 的 Filter Chip：字幕去除首尾空白后按字符宽度统计（全角与东亚宽字符计 2，其余字符计 1）
- Folder 的 Filter Chip：每个已索引文件夹一个，名称与顺序同 Library Overview Layout 的默认排序，Search 与 Excerpt 相同
- Reset 靠左，Cancel、Show 靠右；对话框内没有选中时 Reset 为 Disabled；总数未知时 Show 为 Disabled

#### Spacing

- Region Gap：`--spacing-4`
- Section Gap：`--spacing-4`
- Section Header Content Gap：`--spacing-2`
- Section Header to Chips Gap：`--spacing-2`
- Chip Gap：`--spacing-2`
- Chip Line Gap：`--spacing-2`
- Footer Action Gap：`--spacing-4`

#### States

- Default
- Calculating

### L-06.7 Confirmation Dialog Layout

#### Structure

1. Header
2. Message
3. Footer
   1. Cancel
   2. Confirm

#### Components

- Confirmation Dialog
- Button / Neutral
- Button / Primary or Destructive

#### Sizes

- Width：`--width-dialog-small`

#### Spacing

- Region Gap：`--spacing-4`
- Footer Action Gap：`--spacing-4`

#### States

- Default
- Destructive
- Confirm Disabled
- Submitting

### L-06.8 File Detail Dialog Layout

#### Structure

1. Header
   1. Title：文件夹为 `Folder Info`，视频/字幕文件为 `File Info`
   2. Close Button
2. Content
   1. File Header Row
      - `Folder Info`：静态文件夹图标与名称（最多 2 行，超出省略），随下方内容滚动
      - `File Info`：与 Header 一起固定在顶部不随下方滚动的配对文件下拉触发器（撑满内容宽，圆角 `--radius-settings-group`，边框 `--border-width-control`，内边距纵向 `--spacing-3`、横向 `--spacing-4`；Default 背景 `--color-table-bg`、边框 `--color-border-control`，Hover / Open 背景 `--color-bg-hover`、边框 `--color-border-control-hover`，Pressed 背景 `--color-bg-pressed`、边框 `--color-border-control-hover`），内部依次为文件大图标、文件名（最多 2 行，超出省略）与右侧 `caret-down`（`--size-card-chevron`，`--color-text-secondary`）。点击在正下方（间距 `--spacing-1`）弹出等宽下拉菜单，按「视频在上、配对字幕在下（按 Data 中的字幕顺序）」列出全部配对文件（包含当前文件；菜单项复用 `Action Menu Item`，无勾选标记，左侧 `18px` `video` / `subtitles` 图标对齐首行，右侧完整文件名多行自然折行、上下内边距 `--padding-settings-row-y`）；选择后切换详情并使下方滚动区回到顶部，弹窗打开期间配对列表与各文件详情保持冻结快照不变
   2. Property Groups：Settings 风格只读属性卡片组（各属性行四边内边距恒为 `--spacing-4`，无 `--min-height-settings-row` 最小行高约束，单行与多行折行上下留白一致）
      - Folder（Root Folder / Subfolder）：`Folder Info`（Location、Folder Count、Video Count、Subtitle Count；根目录按与 `Library` 一级总览一致的口径汇总其路径范围内直接含入库配对视频的全部媒体文件夹去重数及全部入库视频与字幕总数，非根目录扁平文件夹按单层口径统计且含入库配对视频时 `Folder Count` 为 `1`；从 `Library` 一/二级打开时同样按该文件夹是否为 `File` 一级已添加根目录区分口径）、`Index Info`（Added、Updated）
      - Video File：`Video`（Resolution `W × H`、Frame Rate、Codec、Bit Depth、Pixel Format、HDR、Color Primaries、Transfer Function、Mastering Display、MaxCLL、MaxFALL、Duration `MM:SS.SSS` / `HH:MM:SS.SSS`［四舍五入至最近 1 毫秒，缺失显示 `-`］；其中 HDR 至 MaxFALL 共 6 项仅在 HDR 视频中按实际有效项展示，HDR 行支持多标准组合与已知杜比视界 Profile 标注）、`Audio #N`（无有效音轨时不显示此分组；Codec、Channels、Sample Rate、Bit Depth、Language、Track Name，仅展示有效项）、`Associated Subtitles`、`Details`（File Size、Bitrate、Format 按内部实际容器格式展示且同容器家族保持原后缀对应名称、Location、Modified）
      - Subtitle File：`Subtitle Specifications`（Encoding、Raw Cues、Valid Cues）、`Associated Video`、`Details`（File Size、Format、Location、Modified）

#### Sizes

- Width：`--width-dialog-x-large`
- File Icon Size：`--size-detail-file-icon-container`（40×40px，无底框系统强调色同色深浅大图标）

#### Spacing

- Inset：`--inset-dialog`
- Region Gap：`--spacing-4`
- File Header Gap：`--spacing-4`

### L-06.9 Task Panel Layout

#### Structure

1. Header
   1. Title：`Tasks`
   2. Tabs：`Current`、`Completed`、`Incomplete`，与标题垂直居中、默认水平居中（间距与避让规则同 Recent 顶栏）；`Completed` 与 `Incomplete` 有未查看任务时各自在标签名称右上角显示上标 `Task Count Badge`（窄宽优先保持胶囊完整、直接裁切标签文字且无省略号与截断提示）
   3. Close Button
2. Task Card List

#### Components

- Dialog
- Tabs
- Tab
- Information Badge / Task Count Badge
- Icon Button / Dialog Close
- Empty State
- Scrollbar / Vertical

#### Sizes

- Width：`--width-dialog-x-large`
- Height：`--height-task-panel`

#### Opening

- 自动落位规则：`Current` 存在进行中或排队中任务时落 `Current`；`Current` 为空时一律落 `Completed`（落入 `Completed` 仅清零并隐藏 `Completed` 胶囊；若存在未查看的 `Incomplete` 任务，其右上角胶囊保留显示，直至用户主动切入 `Incomplete` 才清零消失）

#### Ordering

- Current：按发起时间正序（FIFO）排列，正在执行的在最上方
- Completed / Incomplete：按进入该状态的时间倒序（LIFO）排列，最新的在最上方

#### Spacing

- Region Gap：`--spacing-4`（列表滚动区顶部无 `--spacing-1` 光圈预留，滚动时紧贴 Header 下方 `--spacing-4` 边界裁切）
- Card Gap：`--spacing-4`
- Task Card List：卡片与左右边缘相距 `--inset-dialog`，滚到底时最后一张卡片与底边相距 `--inset-dialog`

#### States

- Current
- Completed
- Incomplete
- Empty：各标签页为空时独立在列表可视区域居中展示 Empty State（`Current` 使用 `task-check`，文案 `No tasks running or waiting.`；`Completed` 与 `Incomplete` 使用 `task-cross`，文案依次为 `No completed tasks yet.`、`No incomplete tasks.`）

### L-06.10 Task Card Layout

#### Structure / Current

1. Icon（Leading，36×36px 无底框系统强调色同色深浅大图标）
2. Line 1: Title（动作前缀 + 目标名称：`Export to Anki: [File Name]`、`Index: [Folder]`、`Add Folder: [Folder]`、`Remove Folder: [Folder]`；统一字重与字色，单行截断，无路径）
3. Line 2: Progress Text（In Progress 下 `Index` 与 `Add Folder` 不重复拼接文件夹名，阶段名与计数之间统一用两个半角空格分隔且数字无千分位：第 1 阶段 `Scanning files` 已扫描文件夹数为 `0` 时仅展示阶段名、`>= 1` 时实时展示 `Scanning files  1 folder` / `Scanning files  {n} folders`［简：`正在扫描文件  已扫描 {n} 个文件夹`，繁：`正在掃描檔案  已掃描 {n} 個資料夾`］；第 2 ~ 4 阶段 `Indexing subtitles`、`Reading video info`、`Generating covers` 在待处理总数为 `0` 时仅展示阶段名、`> 0` 时展示 `<阶段名称>  <已完成> / <总数>`；第 5 阶段 `Optimizing database` 仅展示阶段名；`Export to Anki` 展示已成功张数、总张数与失败张数；Queued 展示排队状态与数量）
4. Line 3: Progress Bar（仅 In Progress，16px 高度容器居中展示 4px Capsule 进度条；`Index` 与 `Add Folder` 按 5 阶段固定区间推进：第 1 阶段 `0% – 15%`、第 2 阶段 `15% – 55%`、第 3 阶段 `55% – 75%`、第 4 阶段 `75% – 95%`［全部封面完成停在 `95%`］、第 5 阶段 `95% – 100%`［无台词增删改无需整理空间时数据提交后直接跳至 `100%`］；`Export to Anki` 按已处理张数占总张数比例推进）

#### Structure / History

1. Icon（Leading，36×36px 无底框系统强调色同色深浅大图标）
2. Line 1: Title（同 Current 动作前缀 + 目标名称，统一字重与字色，单行截断，无路径）
3. Line 2: 数量与时间（Completed 与 Incomplete 格式一致；Export to Anki 在 Completed 下展示成功卡片数量，在 Incomplete 下展示总卡片数量）
4. Line 3: Error Message（仅 Incomplete，16px 高度容器内单行尾部截断展示单句失败原因）

#### Icon Mapping

- 导出为 Anki：`anki-star`（实心）
- Index：`arrow-clockwise`
- Add Folder：`folder-plus`
- Remove Folder：`folder-minus`

#### Components

- Progress Indicator / Bar

#### Sizes

- Baseline Height：68px（标准双行文本时）
- Padding：`--spacing-4`
- Icon Size：`--size-card-icon-container`（36×36px）
- Icon to Content Gap：`--spacing-4`
- Row Gap：`--spacing-1`
- Dynamic Row Height：`16px`
- Radius：`--radius-control`
- Background：`--color-table-bg`
- Hover Background：`--color-row-hover`（无整卡 Pressed 态；除右侧 `dots-three` 按钮外主体指针为 `Grab`，左键单击直接打开该任务的 `Task Info` 详情弹窗，支持原地拖选文字）
- Border Color：`--color-border-control`
- Alignment：
  - 基准态：以两行文本（Title 1 行 + Line 2 1 行 = 36px）为设计基准，图标底容器（36×36px）与文本列顶部对齐（距顶 16px）；右侧操作按钮（32px）垂直居中（上下各 18px，右边距 16px）
  - 展开态：当出现第 3 行（进度条或错误信息）时，左侧图标底容器（距顶 16px）与右侧按钮（距顶 18px）保持基准位置锁定，卡片向下延伸并保持底部 16px 边距

#### Text

- Title Font Size：`--font-size-body`
- Title Font Weight：`--font-weight-control`
- Title Color：`--color-text-primary`
- Detail Font Size：`--font-size-caption`
- Detail Color：`--color-text-muted`
- Error Color：`--color-danger-text`

#### Trailing Actions

- 统一使用 `dots-three` 纯图标按钮（32×32px，圆角 8px，图标 21px），Hover 及通过该按钮打开菜单时底色为 `--color-row-selected`，Pressed 底色为 `--color-row-action-bg-pressed`
- 弹出菜单（支持左键点击 `dots-three` 按钮或在卡片任意区域右键弹出，右键打开菜单期间卡片保持 Hover 背景而 `dots-three` 按钮不进入 `Open` 状态；菜单打开期间若任务状态变化离开当前标签页，菜单保持原位不消失，点击 `Get Info` 展示该任务最新状态）：
  - Current：`Get Info`（Neutral，图标 `info`）、`Remove Task`（Destructive 警告项，图标 `minus-circle`）
  - History（Completed / Incomplete）：`Get Info`（Neutral，图标 `info`）、`Delete Record`（Destructive 警告项，图标 `trash`）

#### States

- In Progress
- Queued
- Completed
- Incomplete

### L-06.11 Task Detail Dialog Layout

#### Structure

1. Header
   1. Title：`Task Info`
   2. Close Button
2. Content
   1. Task Header Row：任务图标与纯任务类型名称（`Export to Anki`、`Index`、`Add Folder`、`Remove Folder`；历史遗留 `Index All` 记录维持只读兼容展示）
   2. Property Groups：Settings 风格只读属性卡片组（各属性行四边内边距恒为 `--spacing-4`，无 `--min-height-settings-row` 最小行高约束），从上到下依次为业务信息分组、`Task Status` 分组，以及（仅 `Index`、`Add Folder` 与 `Remove Folder` 处于 `Completed` 时按需附于下方的）三个变更路径分组
      - Export to Anki：`Export Info`（File Name、Location、Card Count，以及 In Progress / Completed / Incomplete 状态下展示 Succeeded、Failed；Incomplete 状态下 Succeeded 固定为 0、Failed 固定为总数量）
      - Index & Add Folder：统一为 `Index Info`——Queued / In Progress / Incomplete 仅展示 `Location`；Completed 依次展示 `Location`、`Folder Count`、`Video Count`、`Subtitle Count`，三项数量在当前目标路径范围在库去重总数后附带本次任务增删改计数（未发生项填 `0`：`Folder Count` 为 `{total} ({x} added, {y} removed)`，`Video Count` 与 `Subtitle Count` 为 `{total} ({x} added, {y} removed, {z} modified)`；无变更明细快照的历史旧记录维持纯数字展示，历史旧 `Index All` 记录维持原有 `Index Info` 与 `Target Folders` 只读兼容展示）
      - Remove Folder：`Remove Info`——Queued / In Progress / Incomplete 仅展示 `Location`；Completed 固定依次展示 `Location`、`Removed Folder Count`、`Removed Video Count`、`Removed Subtitle Count` 共 4 行纯数字（严格统计本次实际移出媒体库的有效配对内容：已被仍在库的外层父根目录覆盖仅清理 `File` 一级列表时三项均为 `0`，内部包含已独立入库子根目录保留在库的部分不计入移除）
      - Task Status：
        - In Progress：Status、Current Stage（`Index` 与 `Add Folder` 格式同 `L-06.10` 第 2 行阶段文字，不重复带文件夹名）、Progress（胶囊进度条与百分比，Remove Folder 无此行）、Created、Started
        - Queued：Status、Created
        - Completed：Status、Created、Started、Completed
        - Incomplete：Status、Failure Reason（`--color-danger-text` 多行左对齐折行）、Created、Started（排队期间取消或中断未开始时为 `-`）、Ended
      - Change Groups（仅 `Index`、`Add Folder` 与 `Remove Folder` 在 `Completed` 下按顺序展示；某类别新增、移除、修改计数全为 `0` 时隐藏该分组）：各组内严格按「新增 → 移除 → 修改」分段排列（`Remove Folder` 仅含移除段），每段各自从 `#1` 开始编号（`#` 前保留 1 个半角空格），同段路径按扁平化文件夹/文件自然排序排列（`Remove Folder` 按移除前根目录列表排序），左侧行标题单行完整不折行，右侧展示解码后的完整路径并多行左对齐自然折行
        - `Folder Changes`：`Added #1, #2…`、`Removed #1, #2…`（对比任务前后目标路径范围内直接含在库有效配对视频的媒体文件夹路径集合，含根目录自身直属）
        - `Video Changes`：`Added #1, #2…`、`Removed #1, #2…`、`Modified #1, #2…`
        - `Subtitle Changes`：`Added #1, #2…`、`Removed #1, #2…`、`Modified #1, #2…`（视频与字幕仅在任务前后同一路径均在库且因自身大小/修改时间变化重索引或内部索引版本升级补齐自身入库属性时记为修改；单方更新不连带另一方，外部写入中跳过、同目录序号顺延、观看状态/进度或自定义封面变化不计入修改）

#### Sizes

- Width：`--width-dialog-x-large`
- Task Icon Size：`--size-detail-file-icon-container`（40×40px，无底框系统强调色同色深浅大图标）
- Progress Bar Width：`--width-task-detail-progress-bar`

#### Spacing

- Inset：`--inset-dialog`
- Region Gap：`--spacing-4`
- Task Header Gap：`--spacing-4`

### L-06.12 Software Update Dialog Layout

#### Structure

1. Header（顶部固定）：Title `Software Update` + Close Button
2. Version Banner Row（顶部固定）：左侧 `40×40px` App Icon + `CueSeeker X.Y.Z`（无 `v` 前缀，不重复显示当前版本），右侧安装包体积（`1000` 进制 `1` 位小数 `MB`）
3. Release Notes Region（中间自适应填充并内部独立滚动）：小标题 `Release Notes` + 圆角纯文本滚动卡片
4. Footer（底部固定）：上方可选进度条/错误提示区 + 下方右对齐 `Cancel` 与主操作按钮（`Download` / `Downloading…` / `Retry` / `Update` / `Updating…`）

#### Components

- Dialog
- Progress Indicator / Bar
- Spinner
- Scrollbar / Vertical
- Button / Neutral
- Button / Primary

#### Layout

- 挂载于独立 `Settings` 窗口对话框宿主层，Width：`--width-dialog-large`，固定高度模式（目标高 `--height-filter-dialog`，按 `C-10.1` 在设置窗口可用高度内夹紧）。
- Version Banner Row：App Icon 宽高 `--size-detail-file-icon-container`；版本标题字号 `--font-size-section-title`、字重 `600`、`--color-text-primary`（等宽数字）；右侧包体积字号 `--font-size-body`、`--color-text-muted`（等宽数字）。
- Release Notes Region：小标题 `--font-size-body`、字重 `600`、左内边距 `--spacing-4`；下方卡片背景 `--color-table-bg`、内边框 `1px` `--color-border-control`、圆角 `--radius-settings-group`，内部纵向滚动视口（上下内边距 `14px`、左 `--spacing-4`、右 `--spacing-5`）仅渲染当前应用语言对应的纯文本更新日志（`--font-size-body`、行高 `22px`、`--color-text-primary`，单版某语种为空时回退该版英文）：仅落后 1 个相邻版本时直接展示正文，跨 2 个及以上未安装版本时按从新到旧以 `vX.Y.Z` 单行小标题加正文组装并以空行分隔。
- Footer 状态与进度区：进度行左对齐 `已下载 / 总体积`（`--font-size-caption`、字重 `500`、`--color-text-secondary`）、右对齐百分比（`--color-text-muted`），下方间距 `--spacing-2` 为 `C-09.3` 胶囊进度条；错误提示行为 `16px` `warning` 图标与多行自然折行红字（`--font-size-caption`、`--color-danger-text`）。

#### Spacing

- Inset：`--inset-dialog`
- Region Gap：`--spacing-4`
- App Icon to Version Title Gap：`--spacing-3`
- Group Title to Release Notes Card Gap：`--spacing-2`
- Progress Meta / Bar / Error Gap：`--spacing-2`
- Footer Action Gap：`--spacing-4`

#### States

- Read-Only Location Blocked（打开弹窗检测到当前应用包无法原地替换时，下载前直接展示红字提示并禁用 `Download`）
- Ready to Download
- Downloading（主按钮 Disabled + `Spinner` `Downloading…`；关闭弹窗或关闭 `Settings` 窗口立即取消下载并清理临时文件）
- Download Failed（保留当前进度并显示红字提示，主按钮为 `Retry`）
- Downloaded（进度 `100%`，主按钮为 `Update`；本次运行内关闭弹窗保留缓存包，应用退出时清理）
- Updating / Verify or Install Failed（`Updating…` 期间禁用弹窗关闭按钮、`Cancel`、`Esc`、窗口关闭红灯与主动退出；预检失败解除锁定并显示红字与 `Retry`，校验通过后退出主进程原地保名替换并自动重启新版应用）

### L-06.13 Add Cues Dialog Layout

#### Structure

1. Header
   1. Title：`Add Cues`（`添加台词` / `加入台詞`）
   2. Close Button
2. Content
   1. Label：`Enter cue deep links`（`输入台词的深度链接` / `輸入台詞的深度連結`）
   2. Text Area（多行输入框，带占位提示）
   3. Validation Message（框下方预留 `1` 行基础高度的红色报错槽位）
3. Footer
   1. `Cancel`
   2. `Add` / `Adding`（`添加` / `添加中`、`加入` / `加入中`）

#### Components

- Dialog
- Text Area
- Spinner
- Button / Neutral
- Button / Primary

#### Layout

- Width：`--width-dialog-large`（`600px`），高度采用 `C-10.1` 随内容高度模式。
- Text Area：默认高度 `200px`，不设常规短字符上限，支持回车换行（不直接触发右下角主按钮）及内容溢出时内部纵向滚动条；每次打开均为空白草稿并在弹窗打开时自动聚焦多行文本框（校验失败与窗口切回均不重抢焦点）；打开期间按标准模态弹窗规则拦截外部唤起的 Deep Link。
- 校验、转圈与报错交互（参照 `L-06.3`）：点击主按钮后，若未提取到符合格式的台词深度链接（含空输入或纯空白），当场显示红框与红字报错且不进入转圈态；通过前置提取进入后台数据库核验与写入期间，主按钮变为 Disabled、左侧展示 `Spinner` 且文案切换为 `Adding`，同时禁用 `Text Area`、`Cancel`、右上角关闭按钮与 `Esc`；至少写入 `1` 条新台词时直接关闭弹窗、刷新摘录集界面并弹出右下角 `1.5s` 成功 Toast（`excerpt.add_cues.succeeded`）；若全部不在媒体库、全部已存在于当前摘录集、目标摘录集已不存在或写库失败，停止转圈并恢复控件可用，保留当前输入停留在弹窗内显示红框与对应红字报错；用户修改框内已上屏内容时（输入法未上屏组字期间不提前触发）红框与报错立即消失，切换应用语言时弹窗内全部文案（含当前红字报错）实时更新。

#### Spacing

- Inset：`--inset-dialog`
- Region Gap：`--spacing-4`
- Label to Container Gap：`--spacing-2`
- Container to Validation Message Gap：`--spacing-1`
- Footer Action Gap：`--spacing-4`

#### States

- Default
- Validation Error
- Adding（`Text Area`、`Cancel`、右上角关闭按钮、`Esc` 与主按钮均为 Disabled，主按钮内左侧展示 `Spinner` 且文案切换为 `Adding`）
