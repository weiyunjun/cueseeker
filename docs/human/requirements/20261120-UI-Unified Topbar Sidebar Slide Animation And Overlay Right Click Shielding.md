# 版本

main

# 关联设计

- `docs/human/design/ui/UI Index.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`

# 需求描述

本次改动严格遵循设计文档与 Token 体系，严禁硬编码与私自特殊实现：

1. **统一三处顶栏高度与垂直对齐（`L-01.2`、`L-07.1`、`L-08.2`）**：
   - 红绿灯窗口控制按钮的位置与样式保持不变（继续在 `--height-window-controls-band: 45px` 内垂直居中）。
   - 将 `--height-app-topbar` 与 `--height-workbench-topbar` 由 `54px` 统一调整为 **`45px`**，使 Workbench 顶栏、Playback Overlay 顶栏与播放页主画面顶栏的全部图标按钮（均为 `--size-icon-button: 32px`、`--size-control-icon: 21px`）、页面标题及居中标签均与红绿灯及 `C-05.2 Sidebar Toggle` 共享同一水平中线。

2. **Workbench 一体通栏顶栏、固定 `Sidebar Toggle` 与内容区留白调整（`L-01.2`、`L-01.3`、`L-05.3`）**：
   - 将 Workbench 顶栏改为横跨整个窗口顶部的一体通栏，`--color-app-topbar-bg` 由 Light `#FFFFFF` / Dark `#1C1C1F` 改为与 `--color-app-sidebar-bg` 一致的 **Light `#F6F7F9` / Dark `#111113`**，与下方页面内容区 `--color-bg-surface` 仅靠底色差异区分（不添加边界分隔线与内容区圆角）。
   - **仅固定 `C-05.2 Sidebar Toggle` 按钮位置**：无论宽/窄窗口、边栏展开或收起，`Sidebar Toggle` 始终固定在收起态位置（非全屏距红绿灯 `--gap-app-topbar-toggle-after-window-controls`，全屏距窗口左侧 `--spacing-3`），不再随宽窗口边栏展开向右移动。
   - **维持顶栏其余控件的既有水平位置与联动规则**：宽窗口展开边栏时，「后退 / 前进 / 页面标题」仍位于边栏右侧 `--spacing-6`（`24px`）处对齐下方内容区左缘、`Recent` 页标签仍居中于右侧内容区正上方，并随宽窗口边栏展开/收起与下方内容区同步平滑右移/左移；宽窗口收起与窄窗口下，「后退 / 前进 / 页面标题」位于 `Sidebar Toggle` 右侧 `--gap-app-topbar-content`（`12px`）处、`Recent` 页标签按整窗居中，窄窗口展开/收起浮层边栏时顶栏控件位置保持静止；右侧 `Task` 与 `Settings` 维持既有右边距 `--padding-app-topbar-trailing`。
   - Workbench 页面内容区顶部内边距（含二级详情页 `Cover Summary` 顶部留白，以及 `Excerpt` 二级详情页工具栏滚动吸顶后的顶部留白）统一调整为 **`--spacing-3`（`12px`）**，与左侧边栏顶部内边距 `--padding-app-sidebar-y`（`12px`）保持水平齐平；`Excerpt` 二级详情页未滚动时 `Cover Summary` 与工具栏之间的总间距保持 `--gap-cover-summary-to-toolbar`（`24px`）不变，工具栏吸顶期间其顶部留白保留页面不透明底色以遮挡后方滚动内容。

3. **Playback Overlay 顶栏分色与顶栏按钮/`Task` 数字圆标三态交互色（`C-03.2`、`C-08.3`、`L-08.2`）**：
   - 新增 `--color-playback-overlay-topbar-bg`（**Light `#E8E9EC`；Dark `#0C0C0D`**），作为 `Playback Overlay` 顶栏背景色，与内容区 `--color-subtitle-focus-overlay-bg`（Light `#F4F4F4`；Dark `#161616`）形成与 Workbench 一致的明暗分层，同时维持深色海拔阶梯（视频舞台 < Overlay 顶栏 < Overlay 内容区 < Command Panel）。
   - Workbench 顶栏与 Playback Overlay 顶栏的全部图标按钮（含 `Sidebar Toggle`、后退、前进、返回、`Command Panel`、`Task`、`Settings`）统一复用灰/暗表面半透明交互色：Hover / Open 使用 `--color-overlay-surface-shortcut-button-bg-hover`，Pressed 使用 `--color-overlay-surface-shortcut-button-bg-pressed`。
   - 上述两处顶栏的 `Task` 按钮数字圆标（`C-08.3 Task Count Badge`）改为随按钮状态同步三态联动：Default 使用 `--color-overlay-surface-keycap-bg`，Hover / Open 使用 `--color-overlay-surface-keycap-bg-hover`，Pressed 使用 `--color-overlay-surface-keycap-bg-pressed`（页面内 Filter 计数与播放页主画面顶栏维持既有配色不变）。

4. **宽/窄窗口边栏布局与统一滑入/滑出动画（`L-01.1`）**：
   - 无论宽窗口并排（`Docked`）还是窄窗口浮层（`Overlay`），边栏均位于 `45px` 顶栏正下方（不再切分或遮盖顶栏，顶部内边距维持 `--padding-app-sidebar-y: 12px`）。
   - 修复宽窗口下边栏收起时下方瞬间消失的问题，并将窄窗口浮层边栏的淡入淡出改为与宽窗口完全一致的纯水平滑入/滑出动画（不透明、不叠重影，时长沿用 `--duration-sidebar-motion: 0.18s`）：展开时从窗口左侧边缘平滑向右滑入，收起时平滑向左滑出；窄窗口浮层态右侧仍保留 `1px` `--color-border-muted` 分隔线与 `--shadow-popover` 阴影。

5. **窄窗口浮层边栏右键穿透修复（`UI Interaction Rules.md` §2.8）**：
   - 窄窗口下展开浮层边栏期间，在边栏覆盖的左侧区域内全面屏蔽下层页面的右键触发：在浮层边栏上右键不再穿透弹出下层 `Recent`、`Library`、`Excerpt`、`File` 卡片的右键菜单，也不再穿透聚焦下层搜索输入框或触发底层视图右键响应；若右侧露出区已打开菜单，在浮层边栏上右键仍按既有菜单模态规则仅关闭该菜单且不穿透打开底层菜单。

6. **其余交互维持不变**：
   - 窄窗口（`< --min-width-workbench-page-content + --width-app-sidebar`）自动收起且不自动展开、顶栏空白区拖拽移动与双击缩放窗口、进出播放页不卡顿、无障碍焦点遍历顺序、Hover 抑制规则以及独立设置窗口外观均维持现状。

# 验收标准

1. **三处顶栏高度与对齐**：Workbench、Playback Overlay 与播放页主画面顶栏高度均为 `45px`；红绿灯位置与样式不变；顶栏全部图标按钮尺寸统一为 `32×32px`，按钮、标题与居中标签与红绿灯及 `Sidebar Toggle` 垂直中线完全对齐，播放页与 Playback Overlay 切换时顶部按钮零上下跳动。
2. **Workbench 一体顶栏、水平排布与 `12px` 留白**：Light / Dark 下 Workbench 顶栏与边栏同色且与内容区底色清晰区分；`Sidebar Toggle` 在宽/窄窗口及展开/收起下始终固定不动；宽窗口展开边栏时，「后退 / 前进 / 页面标题」与下方内容区左缘对齐、`Recent` 标签居中于右侧内容区正上方，且展开/收起时与内容区同步平滑移动；宽窗口收起及窄窗口下，「后退 / 前进 / 页面标题」位于 `Sidebar Toggle` 右侧且 `Recent` 标签按整窗居中，窄窗口展开/收起浮层边栏时顶栏不动；各页面内容区（含二级详情页封面简介）顶部距顶栏底边均为 `12px`，与边栏第一项顶部齐平；`Excerpt` 二级详情页未滚动时封面简介与搜索栏间距仍为 `24px`，向下滚动至吸顶后搜索栏及批量选择工具栏顶部均距顶栏底边保持 `12px` 且不透出后方内容。
3. **顶栏按钮交互色、`Task` 三态与 Playback Overlay 分色**：Light / Dark 下 Workbench 顶栏所有按钮（含 `Sidebar Toggle`）Hover 与 Pressed 层次清晰；有未完成任务时，Workbench 与 Playback Overlay 顶栏 `Task` 按钮中的数字圆标在 Default、Hover / Open、Pressed 下与按钮底色同步加深且始终清晰可辨；Playback Overlay 顶栏与内容区分色自然，Command Panel 弹出层级不受影响。
4. **宽/窄窗口统一滑入/滑出动画**：宽窗口下点击 `Sidebar Toggle` 展开与收起边栏，左侧边栏均以 `0.18s` 平滑向右滑入 / 向左滑出，不再出现收起瞬间消失；窄窗口下点击 `Sidebar Toggle` 展开与收起浮层边栏，动画表现与宽窗口完全一致，位于顶栏下方不遮盖顶栏，右侧保留 `1px` 分隔线与阴影；拖动窗口跨过 `840px` 边界无闪烁与阴影/遮挡残留；退出播放页返回 Workbench 依然流畅无卡顿。
5. **窄窗口浮层边栏右键零穿透**：拉窄主窗口至边栏自动收起，在 `Recent`、`Library`、`Excerpt`、`File` 与 `Search` 页面展开浮层边栏，在浮层边栏覆盖区域内右键点击，下层卡片不弹出右键菜单、下层搜索框不获得焦点；右侧已打开菜单时在浮层边栏右键仅关闭该菜单且不穿透；右侧未遮挡区域及边栏自身导航项交互均保持正常。