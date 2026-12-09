# 说明
1. 本文档由人类维护，定义业务与反馈组件（`C-08` ~ `C-13`）：Data Display、Feedback、Dialogs、Media、Player Controls、Playback Content。
2. 所有组件默认遵守 `/docs/human/design/ui/UI Design Rules.md`、`/docs/human/design/ui/UI Interaction Rules.md` 与 `/docs/human/design/ui/UI Text Selection Rules.md`。

# 2. Components（Part 2：Domain `C-08` ~ `C-13`）

## 2.8 Data Display

### C-08.1 Watch Status Badge

#### Shared

##### Anatomy

- Container
  - Radius：`--radius-chip`
  - Border Width：`--border-width-control`
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-caption`
  - Font Weight：`--font-weight-control`

##### Sizes

- Padding Inline：`--padding-chip-x`
- Padding Block：`--padding-chip-y`

##### States

- Unwatched
  - Background：`--color-watch-status-unwatched-bg`
  - Text Color：`--color-watch-status-unwatched-text`
  - Border Color：`--color-watch-status-unwatched-border`
- Watching
  - Background：`--color-watch-status-watching-bg`
  - Text Color：`--color-watch-status-watching-text`
  - Border Color：`--color-watch-status-watching-border`
- Finished
  - Background：`--color-watch-status-finished-bg`
  - Text Color：`--color-watch-status-finished-text`
  - Border Color：`--color-watch-status-finished-border`
- Disabled
  - Background：`--color-bg-disabled`
  - Text Color：`--color-text-disabled`
  - Border Color：`--color-border-disabled`

### C-08.2 Task Status Badge

#### Shared

##### Anatomy

- Container
  - Radius：`--radius-chip`
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-caption`

##### Sizes

- Padding Inline：`--padding-chip-x`
- Padding Block：`--padding-chip-y`

##### States

- In Progress
  - Background：`--color-watch-status-watching-bg`
  - Text Color：`--color-watch-status-watching-text`
- Queued
  - Background：`--color-watch-status-unwatched-bg`
  - Text Color：`--color-watch-status-unwatched-text`

### C-08.3 Information Badge

#### Shared

##### Anatomy

- Container
- Label

##### Sizes

##### States

#### Variants

##### Cover Badge

- Radius：`--radius-library-time-badge`
- Padding：`--padding-library-time-badge`
- Background：`--color-library-time-badge-bg`
- Font Family：`--font-family-base`
- Font Size：`--font-size-library-time-badge`
- Text Color：`--color-library-time-badge-text`
- States
  - Time：`MM:SS/MM:SS`（达 1 小时为 `HH:MM:SS`；未知总时长时仅显示已播放时间）
  - Count
  - Hidden

##### Task Count Badge

- Placement：Filter Trigger 内图标右侧 `--spacing-2` 处（同行垂直居中，右侧留白与图标上方留白相同）；Filter Dialog 的 Section Header 内名称右侧 `--spacing-2` 处（同行垂直居中）；Task Entry 内 `task-list` 方框可见墨迹右外沿右侧 `--gap-task-entry-badge-x` 处（右上角上标，统计未查看的 `Completed` 与 `Incomplete` 任务总数，顶边距按钮顶边 `--inset-task-count-badge-superscript-top`，按钮右侧留白 `--spacing-1`）；Task Panel 顶部 `Completed` / `Incomplete` 标签文字右缘右侧 `--gap-tab-badge-superscript-x` 处（右上角上标，顶边距标签点击热区框顶边 `--inset-task-count-badge-superscript-top`）
- Shape：1 位数为圆形，宽与高相等；2 位及以上为胶囊形，两端为正半圆
- Size：Filter Trigger 内为 `--size-control-icon`；Filter Dialog Section Header 内为 `--size-task-count-badge-compact`；Task Entry 与 Task Panel Tab 上标内为 `--size-task-count-badge-superscript`
- Padding Inline：1 位数为 0；2 位及以上在 Filter Trigger 内为 `--spacing-2`，在 Filter Dialog Section Header 内为 `--padding-task-count-badge-compact-x`，在 Task Entry 与 Task Panel Tab 上标内为 `--padding-task-count-badge-superscript-x`
- Background：在 Workbench 顶栏（`L-01.2`）与 Playback Overlay 顶栏（`L-08.2`）上随所属按钮状态三态联动（Default 为 `--color-overlay-surface-keycap-bg`，Hover / Open 为 `--color-overlay-surface-keycap-bg-hover`，Pressed 为 `--color-overlay-surface-keycap-bg-pressed`）；在 Player Chrome 上为 `--color-player-control-bg-hover`（按钮状态变化时不变）；其余页面与弹窗内（如 Filter 计数、Task Panel Tab 未读计数）为 `--color-badge-neutral-bg`（按钮状态变化时不变）
- Font Family：`--font-family-base`
- Font Size：Filter Trigger 内为 `--font-size-task-count-badge`；Filter Dialog Section Header 内为 `--font-size-caption`；Task Entry 与 Task Panel Tab 上标内为 `--font-size-task-count-badge-superscript`
- Font Weight：`--font-weight-task-count-badge`
- Text Color：`--color-text-secondary`；在 Player Chrome 上为 `--color-player-text-secondary`；按钮 Disabled 时为 `--color-text-disabled`（在 Player Chrome 上为 `--color-player-text-tertiary`）
- States
  - Count
  - Hidden：数量为 0

### C-08.4 Tag

#### Shared

##### Anatomy

- Container
  - Radius：`--radius-chip`
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-caption`

##### Sizes

- Padding Inline：`--padding-chip-x`
- Padding Block：`--padding-chip-y`

##### States

- Default
  - Background：`--color-chip-language-bg`
  - Text Color：`--color-chip-language-text`
- Disabled
  - Background：`--color-bg-disabled`
  - Text Color：`--color-text-disabled`

### C-08.5 Status Indicator

#### Shared

##### Anatomy

- Indicator

##### Sizes

##### States

- Default
- Hover（仅 File 可点击状态文字：文字颜色不变，显示与文字同色的下划线，Pointer 为 Grab）
- Disabled

#### Variants

##### Workbench Status Indicator

- Anatomy：Optional Leading Icon + Label
- Height：`--height-control`
- Font Family：`--font-family-base`
- Font Size：`--font-size-control`
- Line Height：`--line-height-status-indicator`
- Font Weight：`--font-weight-control`
- Text Color：`--color-text-secondary`
- Icon Size：`--size-control-icon`
- Gap：`--spacing-2`
- Selection：Enabled（详见 `UI Text Selection Rules.md`）
- Usage：File `Last Updated`、Search `xx results`、Excerpt `xx cues`、Select Mode `xx / yy rows selected`、Library `xx folders`、Excerpt `xx excerpt lists  yy cues`、Settings / About `Software Update`

##### Cue State Indicator

- Icon Size：`--size-control-icon`
- Icon Color：`--color-text-muted`
- Gap：`--spacing-2`
- States
  - Content Changed：位于目标字幕末行右侧，Hover 显示 `--color-row-selected` 圆角底块
  - Unavailable：占据 `Cues` 列左侧纵向槽位并与目标字幕首行垂直居中，目标字幕与 Cue Group 附加字幕统一右移对齐；Hover 仅填充图标圆圈内部为 `--color-row-selected`

### C-08.6 Tooltip

#### Shared

##### Anatomy

- Container
  - Background：`--color-bg-popover`；在 Player Chrome 上为 `--color-player-menu-bg`
  - Border Color：`--color-border-control`；在 Player Chrome 上无边框（`None`）
  - Border Width：`--border-width-control`（在 Player Chrome 上无）
  - Radius：`--radius-control`
  - Shadow：`--shadow-popover`；在 Player Chrome 上为 `--shadow-player-overlay`
  - Polarity：在 Player Chrome 上使用独立的 Player Chrome 固定样式（不随 Light / Dark Mode 变化）；其余界面（含 Playback Overlay 与 Command Panel）跟随当前 Light / Dark Mode
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-control`
  - Font Weight：`--font-weight-control`
  - Color：`--color-text-secondary`；在 Player Chrome 上为 `--color-player-text-primary`
- Shortcut
  - Presence：Optional
  - Component：Keycap / Popover Surface；在 Player Chrome 上为 Keycap / Player Chrome
  - Gap：`--spacing-1`
  - 修饰键（⌃、⌥、⇧、⌘）与主键各占一个 Keycap
- Content Gap：`6px`（说明文字与右侧 `Shortcut` 按键帽组之间的水平间距）

##### Sizes

- Single-line Height：`--height-control`（上下内边距恒定 `7px`，多行折行时保持一致）
- Padding Inline：无 `Shortcut` 时左右均为 `--padding-control-x`（`14px`）；右侧带 `Shortcut` 按键帽（高 `--height-keycap`: `22px`）时右侧内边距收紧为 `7px`（使按键帽上、下、右三边留白严格等距 `7px`）
- Maximum Width：`--width-tooltip-max`（`320px`；所有不带 `Shortcut` 的 Tooltip 单行未超出时按内容自然宽度包裹，超出 `320px` 时自动多行左对齐折行，针对无空格超长文件名或路径支持字符级断行）

##### Placement

- Anchor Gap：`--spacing-2`
- Topbar Safe Boundary：主窗口与独立 `Settings` 窗口所有界面（含全屏与非全屏），可放置区域顶部安全上界统一收紧至顶栏下沿（`--height-app-topbar` / `--height-workbench-topbar`: `45px`），绝不进入顶栏或遮挡红绿灯
- Viewport Margin：窗口左、右、底边缘 `--spacing-2`
- Default：目标上方居中；上方空间不足以使气泡完整落于 `45px` 顶栏下沿以下时翻转至目标下方居中（顶栏内部按钮与截断标题的 Tooltip 向下弹出时同样严格位于 `45px` 顶栏下沿以外）；左右超出窗口安全边距时水平内移

##### States

- Hidden
- Visible

### C-08.7 Section Title

#### Shared

##### Anatomy

- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-section-title`
  - Color：`--color-text-primary`
  - Font Weight：Semibold

##### Sizes

##### States

- Default
- Disabled
  - Text Color：`--color-text-disabled`

### C-08.8 Workbench Page Title

#### Shared

##### Anatomy

- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-page-title`
  - Font Weight：`--font-weight-page-title`
  - Color：`--color-text-primary`
- Trailing Count：None

##### States

- Default

### C-08.9 Keycap

#### Shared

##### Anatomy

- Container
  - Border：None
  - Radius：`--radius-keycap`
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-caption`
  - Font Weight：`--font-weight-control`
  - Color：`--color-text-muted`；在 Player Chrome 上为 `--color-player-text-primary`

##### Sizes

- Height：`--height-keycap`
- Minimum Width：`--height-keycap`
- Padding Inline：`--spacing-1`

##### Interaction

- Hit Testing：None
- Text Selection：None

##### States

- Default
- Hover
  - 跟随所属 Shortcut Action Button 或 Shortcut Field
- Pressed
  - 跟随所属 Shortcut Action Button 或 Shortcut Field

#### Variants

##### Overlay Surface

- Default
  - Background：`--color-overlay-surface-keycap-bg`
- Hover
  - Background：`--color-overlay-surface-keycap-bg-hover`
- Pressed
  - Background：`--color-overlay-surface-keycap-bg-pressed`

##### Popover Surface

- Default
  - Background：`--color-popover-surface-keycap-bg`
- Hover
  - Background：`--color-popover-surface-keycap-bg-hover`
- Pressed
  - Background：`--color-popover-surface-keycap-bg-pressed`

##### Player Chrome

- Default
  - Background：`--color-player-keycap-bg`

## 2.9 Feedback

### C-09.1 Toast

#### Shared

##### Anatomy

- Container
  - Background：`--color-bg-popover`
  - Border Color：`--color-border-control`
  - Border Width：`--border-width-control`
  - Radius：`--radius-toast`
  - Shadow：`--shadow-popover`
- Icon
  - Presence：Optional
  - Color：`--color-text-secondary`
  - 与 Message 第一行垂直居中
- Message
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-toast`
  - Line Height：`--line-height-toast`
  - Font Weight：`--font-weight-toast`
  - Color：`--color-text-secondary`
  - 超出可用宽度换行，各行左对齐，不进入 Icon 所占宽度

##### Motion

- Duration：`--duration-toast-motion`
- Content Duration：`--duration-toast-content`
- Height Duration：`--duration-toast-height`
- Distance：`--distance-toast-motion`
- Easing：`--easing-toast-motion`

##### Presentation Inputs

- Position
  - Default：Bottom Right
- Duration
  - Default：`1.5s`（轻提示）/ `3s`（报错与警示）
- Motion
  - Default：Toast Motion

##### Sizes

- Width：`--width-toast`
- Icon Size：`--size-toast-icon`
- Padding Inline：`--padding-control-x`
- Padding Block：`--spacing-4`
- Icon to Message Gap：`--spacing-2`

##### States

- Entering
- Visible
- Exiting

### C-09.2 Empty State

#### Shared

##### Anatomy

- Icon：68×68px 无外边框双色调大图标（共 14 枚，其中 `search-hint`、`collage-hint`、`excerpt-hint`、`folder-hint` 与 `task-check` 为系统强调色，其余 9 枚为中性灰色系且角标区域镂空透底，详见 [`Empty State Icon Registry.md`](Empty%20State%20Icon%20Registry.md)）
  - `search-hint`：圆角卡片底板（`--color-empty-icon-search-card`）+ 5 段水平文本线（`--color-empty-icon-search-line`）+ 右下镂空放大镜（镜面 `--color-empty-icon-magnifier-fill`，外圈与手柄 `--color-card-icon-accent-foreground`）
  - `collage-hint`：右上后景叠层圆角框（`--color-empty-icon-collage-back`，被前景框带间隙镂空裁切）+ 左下前景相框底板（`--color-empty-icon-search-card`）+ 左上太阳圆点（`--color-empty-icon-search-line`）+ 底部双峰山脉剪影（`--color-card-icon-accent-foreground`）
  - `excerpt-hint`：强调色单层圆角燕尾书签底板（`--color-empty-icon-collage-back`）
  - `folder-hint`：强调色文件夹后盖顶签（`--color-card-icon-accent-folder-tab`）+ 前盖主体（`--color-card-icon-accent-base`）
  - `search-no-results`：圆角卡片底板（`--color-empty-icon-base`）+ 左上圆头 `✕` 号（`--color-empty-icon-foreground`）+ 右下镂空放大镜（镜面 `--color-empty-icon-badge-fill`，外圈与手柄 `--color-empty-icon-foreground`）
  - `video`：圆角视频框底板（`--color-empty-icon-base`）+ 居中实心播放三角（`--color-empty-icon-foreground`）
  - `excerpt`：单层圆角燕尾书签底板（`--color-empty-icon-mid`）
  - `folder`：文件夹后盖顶签（`--color-empty-icon-mid`）+ 前盖主体（`--color-empty-icon-base`）
  - `folder-question`：`folder` 右下角镂空叠加圆环 `?` 角标（圆内填充 `--color-empty-icon-badge-fill`，外圈与问号 `--color-empty-icon-foreground`）
  - `video-question`：`video` 右下角镂空叠加圆环 `?` 角标
  - `excerpt-question`：`excerpt` 右下角镂空叠加圆环 `?` 角标
  - `subtitle-question`：圆角字幕卡片底板（`--color-empty-icon-base`）+ 两排圆头实心字幕横条（`--color-empty-icon-foreground`）+ 右下镂空叠加圆环 `?` 角标
  - `task-check`：强调色实心圆角正方形底板（`--color-card-icon-accent-base`）+ 居中圆头 `✓`（`--color-card-icon-accent-foreground`）
  - `task-cross`：实心圆角正方形底板（`--color-empty-icon-base`）+ 居中圆头 `✕`（`--color-empty-icon-foreground`）
- Message
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-body`
  - Font Weight：`400`
  - Text Color：`--color-text-muted`
- Action
  - Presence：Optional（无文件夹引导空状态、File 一级空状态与 Excerpt 一级无摘录集空状态显示）
  - Component：Button / Neutral

##### Sizes

- Width：跟随所在页面、弹窗或浮层的内容区宽度（不单独设窄上限），高度随内容自适应
- Icon Size：`--size-empty-state-icon`
- Icon to Text Gap：`--gap-empty-state-icon-to-text`
- Message to Action Gap：`--gap-empty-state-icon-to-text`
- Alignment：在承载容器剩余可用空间内水平、垂直居中

##### States

- Default

### C-09.3 Progress Indicator

#### Variants

##### Bar

- Track Color：`--color-library-progress-track`
- Fill Color：`--color-library-progress-fill`
- Height：`--height-task-progress-bar`
- Radius：Capsule
- States
  - Determinate

### C-09.4 Spinner

#### Shared

##### Anatomy

- Track
  - Shape：Ring
  - Color：`--color-spinner-track`
- Indicator
  - Shape：四分之一圆弧
  - Color：`--color-spinner-indicator`

##### Sizes

- Size：`--size-spinner`
- Stroke Width：`--width-spinner-stroke`

##### Motion

- Type：Indicator Continuous Rotation；Track 静止
- Duration：`--duration-spinner-motion`
- Easing：`--easing-spinner-motion`

##### States

- Indeterminate

### C-09.5 Playback Feedback

#### Shared

##### Anatomy

- Container
  - Background：`--color-player-menu-bg`
  - Border：None
  - Radius：`--radius-playback-feedback`
  - Shadow：None
- Icon
  - Presence：Optional
  - Color：`--color-player-text-primary`
  - 与 Label 第一行垂直居中
- Spinner
  - Presence：Optional（仅加载态显示，位于 Label 左侧并与第一行垂直居中）
  - Track Color：`--color-playback-feedback-spinner-track`
  - Indicator Color：`--color-playback-feedback-spinner-indicator`
- Label
  - Presence：Required（加载态文案为 `Loading`；常规反馈与列表无可用项警告为单行，快进/快退与播放列表上一项/下一项切换及对应首尾边界反馈为上下两行，第二行与第一行保持相同字号、行高、字重、颜色及等宽数字）
  - Font Size：`--font-size-playback-feedback`
  - Line Height：`--line-height-playback-feedback`
  - Font Weight：`--font-weight-control`
  - Color：`--color-player-text-primary`
  - 数字等宽；超出最大宽度换行，各行左边缘严格左对齐，不进入 Icon / Spinner 所占宽度

##### Motion

- None（瞬时显隐）

##### Presentation Inputs

- Duration

##### Sizes

- Width：随内容，不超过 Maximum Width
- Icon Size：`--size-playback-feedback-icon`
- Spinner Size：`--size-playback-feedback-spinner`
- Padding Inline：`--padding-control-x`
- Padding Block：`--spacing-2`
- Icon to Label Gap：`--spacing-3`
- Maximum Width：`--width-playback-feedback-max`
- Viewport Margin Inline：`--spacing-6`

##### States

- Hidden
- Visible

### C-09.6 Player Error Banner

#### Shared

##### Anatomy

- Container
  - Background：`--color-player-error-bg`
  - Border：None
  - Radius：`--radius-player-error`
  - Shadow：None
- Line Stack
  - 视频那一行在上，字幕那一行在中间，无效项那一行在最下；只有一条时框内只有一行
- Line
  - Icon
    - Icon：`warning`
    - Size：`--size-player-error-icon`
    - Color：`--color-player-error-content`
    - 与 Message 第一行垂直居中
  - Message
    - Font Family：`--font-family-base`
    - Font Size：`--font-size-player-error`
    - Line Height：`--line-height-player-error`
    - Font Weight：`--font-weight-control`
    - Color：`--color-player-error-content`
    - 完整绝对路径不截断，超出最大宽度换行，各行左对齐，不进入 Icon 所占宽度

##### Motion

- Duration：`--duration-toast-motion`
- Easing：`--easing-toast-motion`

##### Presentation Inputs

- Duration
  - Default：`5s`
- Motion
  - Default：Toast Motion

##### Sizes

- Width：随内容，不超过 Maximum Width
- Maximum Width：窗口宽度减两侧各一个 `--spacing-6`
- Padding Inline：`--padding-player-error-x`
- Padding Block：`--padding-player-error-y`
- Icon to Message Gap：`--spacing-2`
- Line Gap：`--spacing-2`

##### States

- Hidden
- Entering
- Visible
- Exiting

## 2.10 Dialogs

### C-10.1 Dialog

#### Shared

##### Anatomy

- Scrim
  - Color：`--color-dialog-scrim`
  - 覆盖整个窗口，红绿灯除外；系统文件选择框与系统警告框打开期间保持常驻
- Container
  - Placement：窗口正中
  - Background：`--color-bg-dialog`
  - Radius：`--radius-dialog`
  - Shadow：`--shadow-dialog`
  - Outline：`--color-dialog-outline`，容器外侧 1 物理像素
  - Edge Highlight：`--color-dialog-edge-highlight`，容器内侧 `1px`
- Header
  - Title
    - Font Family：`--font-family-base`
    - Font Size：`--font-size-dialog-title`
    - Font Weight：`--font-weight-dialog-title`
    - Color：`--color-text-primary`
- Content
- Footer
- Close Button
  - Placement：容器右上角，不占 Header 行
  - Component：Icon Button / Dialog Close

##### Sizes

- Window Margin & Topbar Clearance：水平窗口外边距为 `--margin-dialog-window-x`（左右各 `24px`，可用宽 = `窗口宽 - 48px`）；对称纵向窗口外边距等于 `--height-app-topbar`（`45px`）+ `--gap-dialog-window-topbar`（`24px`）= `69px`（上下共 `138px`，可用高 = `窗口高 - 138px`），确保窗口正中居中时静止态顶边在所有窗口与全屏/非全屏状态下均严格位于顶栏下沿至少 `24px` 之外，绝不接触顶栏或红绿灯
- Width：`--width-dialog-small`、`--width-dialog-medium`、`--width-dialog-large`、`--width-dialog-x-large` 之一；实际显示宽度取 `min(设定宽, 窗口宽 - 2 × --margin-dialog-window-x)`
- Height：
  - 固定高度类（Layout 显式规定设定高时）：高度不随内容变化，取 `min(设定高, --max-height-dialog, 窗口高 - 2 × (--height-app-topbar + --gap-dialog-window-topbar))`；内容不足时下方留白或空状态居中，超出时 Header 与 Footer 固定、中间内容垂直滚动
  - 随内容高度类（Layout 未规定设定高时）：高度随内容自然贴合，并受 `--max-height-dialog`（`720px`）与窗口可用高度双重封顶，取 `min(内容自然高度, --max-height-dialog, 窗口高 - 2 × (--height-app-topbar + --gap-dialog-window-topbar))`；超出上限时 Header 与 Footer 固定、中间内容垂直滚动
  - 右侧纵向滚动条位于 `--inset-dialog` 通道内，从 Header 下方贯通至 Footer 上方（无 Footer 时至弹窗底边，内容区顶部固定的子头部不缩短滑轨），且不遮挡内容
- Scroll Focus Ring Clearance：所有可滚动弹窗（含自适应高度、固定高度与含顶部固定子头部的滚动弹窗）均在滚动视口内部默认预留 `--spacing-1`（`4px`）上下无障碍外圈光圈防裁切内边距（无 Footer 的弹窗底部维持 `--inset-dialog`，仅顶部预留 `--spacing-1`），并等量从滚动区紧邻的外部区域间距中扣减，保证未滚动时的视觉总间距、空状态/加载态居中位置及全高滚动条滑轨长度均保持不变
- Visual Inset：`--inset-dialog`，四边相等
  - 量到看得见的边：文字的水平边取文本框边缘，文字的上边取 cap 顶；有边框或背景的控件取可见边缘；纯图标按钮取图标字形的墨迹边缘
  - 覆盖：标题与正文的左缘、正文的折行边界、最右侧按钮的右缘、最下方按钮的下缘、关闭按钮字形的右缘与顶缘

##### Motion

- 打开：历时 `--duration-dialog-motion`。Scrim 按 `--easing-dialog-scrim` 淡入；Container 从上方 `--distance-dialog-motion` 处按 `--easing-dialog-enter` 滑入，并在 `--duration-dialog-fade-in` 内按 `--easing-dialog-fade-in` 淡入至完全显示
- 关闭：历时 `--duration-dialog-motion`。Scrim 按 `--easing-dialog-scrim` 淡出；Container 按 `--easing-dialog-exit` 反向滑回上方 `--distance-dialog-motion` 处，并在 `--duration-dialog-fade-out` 内按 `--easing-dialog-fade-out` 淡出
- 叠加同步：`Covered` 遮罩按 `--easing-dialog-scrim` 历时 `--duration-dialog-motion` 平滑过渡
- 减少动态效果：系统开启 Reduce Motion 时，Scrim 与 Container 统一退化为历时 `--duration-dialog-reduce-motion` 的原位纯淡入淡出，不发生位移
- Container 连同阴影、边线与内部内容保持整体统一过渡

##### States

- Closed
- Open
- Covered
  - 触发：上层对话框打开
  - Container 上叠加 Scrim，页面不重复压暗
- Disabled

### C-10.2 Confirmation Dialog

#### Shared

##### Anatomy

- Container：Dialog
- Title
- Message
- Cancel Action：Button / Neutral
- Confirm Action
  - Component：Button
  - Variant：Primary or Destructive

##### Sizes

- Action Gap：`--spacing-4`

##### States

- Closed
- Open
- Confirm Disabled
- Submitting

## 2.11 Media

### C-11.1 Cover

#### Shared

##### Anatomy

- Cover Region
  - Aspect Ratio：`--aspect-library-cover`
  - Radius：`--radius-library-cover`
  - Placeholder Background：`--color-library-cover-placeholder-bg`
- Image
- Placeholder
  - 居中中性双色调图标（尺寸 `--size-library-cover-placeholder-icon`，与 `C-09.2 Empty State` 同源造型）：
    - 视频默认封面：圆角视频框底板（`--color-library-cover-placeholder-icon-base`）+ 居中实心播放三角（`--color-library-cover-placeholder-icon-foreground`）
    - 文件夹默认封面：文件夹后盖顶签（`--color-library-cover-placeholder-icon-mid`）+ 前盖主体（`--color-library-cover-placeholder-icon-base`）
    - Excerpt List 默认封面：单层圆角燕尾书签底板（`--color-library-cover-placeholder-icon-mid`）
- Badge Slot
  - Presence：Optional
  - Placement：左下角，距左、下边缘各 `--spacing-2`（位于 Progress Slot 上方）
- More Action Slot
  - Component：Icon Button / Default（Icon `dots-three`（Fill））
  - Placement：右下角，距右、下边缘各 `--spacing-2`（与 Badge Slot 同一水平高度）
  - Presence：仅在所属卡片指针 Hover 或通过该按钮打开菜单期间显示；Disabled 态不显示
- Progress Slot
  - Presence：Optional

##### Sizes

- Aspect Ratio：`--aspect-library-cover`

##### Editor Action

- Default Content：Loaded Cover or Default Cover
- Hover
  - Overlay：Full Cover
  - Overlay Color：`--color-library-cover-edit-overlay`
  - Radius：`--radius-library-cover`
  - Icon：Edit
  - Icon Size：`--size-library-cover-edit-overlay-icon`
  - Label：`Choose Image`
  - Content Color：`--color-library-cover-edit-overlay-content`
  - Content Layout：Icon above Label
  - Content Gap：`--spacing-2`
  - Content Alignment：Center
- Focused
  - Additional Visual：None
- Crop Editing
  - Component：Cover Crop Editor
  - Hover Overlay：None

##### States

- No Cover
- Default Cover
- Loading：透明空白（隐藏 Badge Slot 与 Progress Slot）
- Loaded：底图、Badge Slot 与 Progress Slot 同步显示
- Disabled

### C-11.2 Cover Summary

#### Structure

1. Cover
2. Content
   1. Title
   2. Supporting Content
      1. Primary Metadata
      2. Secondary Metadata
   3. Progress（Optional）
      1. Progress Label
      2. Progress Bar
   4. Action Row
      1. Resume or Play Action
         - Split Form：Button / Primary
         - Backdrop Form：Button / Cover Summary
      2. Secondary Action（Optional）
         - Split Form：Button / Neutral
         - Backdrop Form：Button / Cover Summary
      3. More Action
         - Icon：`dots-three`
         - Split Form：Button / Neutral（`--height-control` × `--height-control`）
         - Backdrop Form：Button / Cover Summary（`--height-control` × `--height-control`）

#### Sizes

- Width：Parent Available Width
- Form Switch Width：`--width-cover-summary-form-switch`
- Content Height：两种形态相同，等于 Split Form 的 Cover Height
- Title to Supporting Content Gap：`--gap-cover-summary-title-meta`
- Supporting Content Line Gap：`--gap-cover-summary-meta-lines`
- Progress Label to Track Gap：`--gap-cover-summary-progress-label`
- Progress Width：`--width-cover-summary-progress`
- Progress Track Height：`--height-cover-summary-progress-track`
- Progress to Action Row Gap：`--gap-cover-summary-progress-actions`
- Action Row Gap：`--spacing-4`
- Split Form
  - Cover Size：`--width-cover-summary-split-cover` with `--aspect-library-cover`
  - Cover Radius：`--radius-library-cover`
  - Cover to Content Gap：`--gap-cover-summary-split`
  - Content Minimum Width：`--min-width-cover-summary-split-content`
  - Height：Cover Height
- Backdrop Form
  - Height：`--height-cover-summary-backdrop`
  - Radius：`--radius-cover-summary`
  - Content Width：`min(Padded Available Width, clamp(--min-width-cover-summary-content, --preferred-width-cover-summary-content, --max-width-cover-summary-content))`
  - Content Padding Inline：`--padding-cover-summary-backdrop-inline`
  - Content Padding Block：`--padding-cover-summary-backdrop-block`

#### Layout

- 可用宽度不小于 Form Switch Width 时使用 Split Form，否则使用 Backdrop Form。
- Split Form：Cover 在左并锁定尺寸，Content 在右占满剩余宽度，无背景与 Scrim。
- Backdrop Form：Cover 填满组件边界并由组件 Radius 裁切，Content 压在 Cover 上；呈现默认封面时仅显示占位底色与 Scrim，不显示占位图标。
- Cover 保持原始比例，使用 Aspect Fill 与 Center Crop，Hover 时不显示封面编辑遮罩。
- Backdrop Form 高度固定，最窄宽度下不裁剪，宽度越大上下裁剪越多。
- 两种形态的 Content 高度相同，Title 与 Supporting Content 在上，Progress 与 Action Row 在左下角（无 Progress 时 Action Row 保持贴底对齐）。
- 形态切换时组件高度只变化一次，不随宽度连续变化，在实时可用宽度跨过 Form Switch Width 当帧切换（手动拖拽与窗口/Sidebar 尺寸过渡规则一致）。
- 禁止拉伸、补边、扩图、镜像、重绘或修改封面文件。
- Content 位于左侧并保持左对齐。
- Progress Track 与 Fill 使用 Capsule 圆角；Split Form 下 Track 为 `--color-border-control`、Fill 为 `--color-library-progress-fill`；Backdrop Form 下 Track 为 `--color-cover-summary-text`（`24%` 不透明度）、Fill 为 `--color-cover-summary-text`。
- Backdrop Form 的 Scrim 覆盖左侧文字区域，并按照 Cover Summary Scrim 从左向右衰减至透明。
- Scrim 默认在 `--cover-summary-scrim-transparent` 位置完全透明。
- 当 Content 右边缘及其 Padding 超过默认透明位置时，Scrim 终点随 Content 延伸，最大不超过组件右边缘；中间渐变位置同比例延展。
- Outer Background and Border：None
- Split Form 分别适配 Light Mode 与 Dark Mode；Backdrop Form 两种模式使用同一套视觉规则。

#### Typography

- Title
  - Font Size：`--font-size-cover-summary-title`
  - Font Weight：`--font-weight-cover-summary-title`
  - Line Height：`--line-height-cover-summary-title`
  - Color：Split Form `--color-text-primary`；Backdrop Form `--color-cover-summary-text`
  - Maximum Lines：`1`
  - Overflow：Tail Truncation（实际发生单行尾部省略时支持点击原地展开详情浮层，Hover 显示同色下划线与 Grab 指针；完整显示时为普通 I-beam 静态可选文本）
- Supporting Content
  - Font Size：`--font-size-body`
  - Line Height：`--line-height-cover-summary-description`
  - Color：Split Form `--color-text-secondary`；Backdrop Form `--color-cover-summary-text` with `--opacity-cover-summary-description`
  - Text Hierarchy：Secondary
  - Each Item Maximum Lines：`1`
  - Each Item Overflow：Tail Truncation（`Library` 二级路径与 `Excerpt` 二级第 1 行统计发生省略时悬停展示完整原文 Tooltip；主标题与 `Excerpt` 描述由点击详情浮层承载，不弹 Tooltip）
  - Interactive Item Hover：可点击文本在 Hover 时显示与当前文字同色的下划线，Pointer 为 Grab（文本选词与拖拽分流详见 `UI Text Selection Rules.md`）
- Title / Description Detail Popover（当单行截断的 Title 或未完整显示的 Secondary Metadata 描述被点击/无障碍触发展开时，同一时刻最多展开 1 个）
  - Position & Size：首行文字水平起点、垂直基线及折行宽度与展开前对应行严格重合（零跳变），外框向左右外扩 `--padding-cover-summary-description-popover-x`、向上下外扩 `--padding-cover-summary-description-popover-y`，下外框最高延伸至 Action Row 下外沿；圆角 `--radius-control`，外边框 `--border-width-control`（在 `Excerpt` 二级已部分上滚、点击标题时若浮层上外沿会越过 `45px` 顶栏下沿，自动回滚页面至顶部后再展开）
  - Surface：Split Form 背景 `--color-bg-popover`、边框 `--color-border-control`、阴影 `--shadow-popover`；Backdrop Form 背景 `--color-cover-summary-description-popover-backdrop-bg`、边框 `--color-cover-summary-text`（`--opacity-cover-summary-button-border`）、阴影 `--shadow-player-overlay`
  - Content & Interaction：标题浮层使用 `--font-size-cover-summary-title`、`--font-weight-cover-summary-title`、固定行高 `--line-height-cover-summary-title` 与 Title 颜色；描述浮层使用 `--font-size-body`、固定行高 `--line-height-cover-summary-description` 与 Supporting Content 颜色；多行自然折行并保留换行，支持 `I-beam` 划选复制，超出最大高度时右侧悬浮显示 `C-07.1 Scrollbar / Vertical`；点击容器外部或按 `Esc` 收起（遵循菜单模态屏蔽规则）
- Progress Label
  - Font Size：`--font-size-caption`
  - Font Weight：`500`
  - Color：同 Supporting Content
  - Maximum Width：`--width-cover-summary-progress`
  - Maximum Lines：`1`
  - Overflow：Tail Truncation

#### States

- Resume：存在当前命中的最近播放记录，显示 Progress 区域，主按钮为 `Resume`。
- Play：有可播放内容但无当前命中的最近播放记录，主按钮为 `Play`（Progress 区域按所在页面规则显示或隐藏）。
- Disabled：没有可播放内容，隐藏 Progress 区域，主按钮为 Disabled 状态的 `Play`。

### C-11.3 Cover Crop Editor

#### Shared

##### Anatomy

- Image Region
- Crop Region
  - Aspect Ratio：`--aspect-library-cover`
  - Border Color：`--color-library-cover-crop-accent`
- Corner Handles
  - Border Color：`--color-library-cover-crop-accent`
  - Fill：`--color-bg-surface`
- Outside Mask
  - Color：`--color-library-cover-crop-mask`

##### Sizes

- Crop Aspect Ratio：`--aspect-library-cover`

##### States

- Default
- Moving
- Resizing
- Disabled

### C-11.4 Cover Progress

#### Shared

##### Anatomy

- Track
  - Color：`--color-library-progress-track`
- Fill
  - Color：`--color-library-progress-fill`

##### Sizes

- Height：`--height-library-progress-bar`

##### States

- Hidden
- In Progress
- Finished
- Unknown Duration

### C-11.5 Media Card

#### Shared

##### Anatomy

- Interaction Surface
  - Radius：`--radius-library-media-card-hover`
  - 判定区域为整张卡片的矩形，四角在内；Radius 只作用于背景外观
  - Pointer：Grab（封面右下角 `dots-three` 按钮除外）
- Content Slot
  - Title：最多显示 2 行，超出尾部省略 `...`，顶部左对齐；同一排卡片的标题区高度由该排最高标题决定（全排均为 1 行时按 1 行高度占位；任一卡片折为 2 行时整排均按 2 行高度占位，1 行标题顶部对齐下方留空），不同排互不影响

##### Sizes

- Interaction Padding：`--padding-library-media-card-hover`

##### States

- Default
- Hover
  - Background：`--color-library-media-card-hover-bg`（Workbench 界面 Duration `--duration-library-cover-hover`，easeOut；Playback 界面不带动画）
  - 随所在窗口未遮挡暴露区域内且未隐藏指针的当前位置更新（无论窗口是否获焦；滚动期间按 `300ms` 防抖，键盘/手柄移动 Selected 时立即清除并抑制 Hover 直至鼠标实际移动，菜单或上层界面打开期间冻结，关闭解除冻结后无需移动鼠标立即按当前指针位置重算）；右键点击只触发 Hover，不改变 Selected
- Selected
  - Background：`--color-library-media-card-selected-bg`（不带动画）
  - Playback 界面的卡片网格强制始终保持一张卡片处于 Selected（离开网格或退出无障碍后仍保留）；Workbench 界面的卡片网格无强制常驻 Selected，仅在无障碍光圈位于卡片网格内时联动使对应卡片处于 Selected，脱离网格或退出无障碍后立即取消 Selected
  - 同一张卡片同时处于 Selected 与 Hover 时，只显示 Selected 背景，不叠加
  - 仅初始默认 Selected、无障碍进入/移动及方向键/手柄导航改变 Selected 时，若卡片含上下 `--spacing-1` 外圈光圈余量未完整位于滚动可视区域内，则同步最小滚动使其完整可见（回到含顶部时间分组标题的首排时归零露出分组标题），不带动画
- Disabled

## 2.12 Player Controls

### C-12.1 Player Speed Button

#### Shared

##### Anatomy

- Container
  - Radius：`--radius-control`
- Label
  - Font Size：`--font-size-player-time`
  - Font Weight：`600`
  - Color：`--color-player-text-primary`
  - 数字等宽

##### Sizes

- Height：`--size-icon-button`
- Padding Inline：`--padding-player-speed-button-x`

##### States

- Default
  - Background：Transparent
- Hover
  - Background：`--color-player-control-bg-hover`
- Pressed
  - Background：`--color-player-control-bg-pressed`
- Open
  - 触发：挂靠的倍速菜单打开
  - Background：`--color-player-control-bg-hover`
- Disabled
  - Text Color：`--color-player-text-tertiary`

### C-12.2 Player Time Display

#### Shared

##### Anatomy

- 统一时间格式（由当前视频总时长按秒向下取整是否达 `1` 小时统一决定，同步作用于左侧当前时间、右侧总时间/剩余时间、`C-12.4` 时间胶囊与 `C-09.5` 快进/快退第二行）：
  - 总时长达 `1` 小时（`>= 3600` 秒）：全程补零 `HH:MM:SS`（不足 `1` 小时的进度显示 `00:MM:SS`，超百小时按实际小时位数补齐前导零）
  - 总时长不到 `1` 小时（`< 3600` 秒），或 `No Duration` / 加载失败态：全程补零 `MM:SS`
- Current Time（左侧只读当前时间）
  - 槽位与对齐：按当前视频时间格式最大字符宽度固定预留等宽槽位（`5` 或 `8+` 字符宽），槽位内**左对齐**（`No Duration` 或加载失败显示 `00:00`）
  - Font Design：Monospaced
  - Font Weight：`600`
  - Color：`--color-player-text-primary`
- Right Time Button（右侧时间模式切换按钮）
  - 模式与格式（跨应用重启本地持久化，默认**总时间**；不设 `Settings -> Play` 选项）：
    - 总时间：`MM:SS` 或 `HH:MM:SS`（拖动进度条期间保持总时长不变；`No Duration` 或加载失败显示 `00:00`）
    - 剩余时间：`-MM:SS` 或 `-HH:MM:SS`（拖动进度条期间随目标时间实时更新剩余秒数；`No Duration` 或加载失败显示 `-00:00`）
  - 槽位与对齐：按**「负号 + 当前视频时间格式最大字符宽度」**固定预留等宽槽位（`6` 或 `9+` 字符宽），槽位内**右对齐**（显示总时间时左侧留出 `1` 个等宽负号空位）；按钮点击热区及 `Hover` / `Pressed` 圆角底框完整包住整个固定预留槽位
  - Font Design：Monospaced
  - Font Weight：`600`
  - Color：`--color-player-text-primary`
  - Border：None
  - Radius：`--radius-player-cue-control`

##### Sizes

- Font Size：`--font-size-player-time`
- Right Time Button Height：`--height-player-time-button`
- Right Time Button Padding Inline：`--padding-player-time-button-x`

##### Interaction

- Right Time Button Click：在总时间与剩余时间之间单击切换（`No Duration` 与加载失败态仍可切换；不触发 HUD、Toast 或 Tooltip，指针保持默认箭头，不可划选文字）

##### States（Right Time Button，不设 `Selected` 与 `Disabled`）

- Default
  - Background：Transparent
- Hover
  - Background：`--color-player-cue-toggle-bg-hover`
- Pressed
  - Background：`--color-player-cue-toggle-bg-pressed`

### C-12.3 Player Progress Scrubber

#### Shared

##### Anatomy

- Hit Area
- Track
  - Color：`--color-player-progress-track`
- Fill
  - Color：`--color-player-progress-fill`
- Preview Track
  - Color：`--color-player-progress-hover-track`
- Thumb
  - Color：`--color-player-progress-fill`
- Time Capsule
  - Presence：Hover or Dragging
  - Component：Player Progress Time Capsule

##### Sizes

- Hit Area Height：`--height-player-progress-hit-area`
- Track Height：`--height-player-progress-track`
- Hover Track Height：`--height-player-progress-track-hover`
- Thumb Size：`--size-player-progress-thumb`
- Radius：Capsule

##### States

- Default
- Hover
- Dragging
- Disabled
- No Duration

### C-12.4 Player Progress Time Capsule

#### Shared

##### Anatomy

- Thumbnail
  - Radius：`--radius-library-cover`
  - Aspect Ratio：当前视频实际宽高比
  - Content：指示时间点所属的关键帧画面（画面就绪前隐藏，切换关键帧时无过渡替换）
- Container
  - Background：`--color-player-menu-bg`
  - Radius：`--radius-field`
- Time Label
  - 格式：随当前视频总时长统一为 `MM:SS` 或 `HH:MM:SS`（同 `C-12.2`）
  - Font Design：Monospaced
  - Font Size：`--font-size-player-progress-time`
  - Font Weight：`600`
  - Color：`--color-player-text-primary`

##### Sizes

- Thumbnail Width：`--width-player-progress-thumbnail`
- Thumbnail Bottom to Capsule Gap：`--spacing-1`
- Height：`--height-player-progress-time-capsule`
- Padding Inline：`--padding-player-progress-time-capsule-x`
- Bottom to Hit Area Gap：`--spacing-1`
- Window Edge Clamp Inset：`--spacing-1`（缩略图与时间胶囊以指示位置为中心，靠近窗口左右边缘时各自按自身宽度独立限位）

##### States

- Hidden
- Visible On Hover
- Visible On Drag

### C-12.5 Player Volume Control

#### Shared

##### Anatomy

- Container
  - Radius：`--radius-control`
- Volume Button：Icon Button / Default
- Slider Track
  - Color：`--color-player-progress-track`
- Slider Fill
  - Color：`--color-player-error-content`
- Slider Thumb
  - Color：`--color-player-error-content`
- Volume Value
  - Font Size：`--font-size-player-time`
  - Font Design：Monospaced
  - Font Weight：`600`
  - Color：`--color-player-text-primary`

##### Sizes

- Height：`--size-icon-button`
- Slider Width：`--width-player-volume-slider`
- Track Height：`--height-player-progress-track`
- Thumb Size：`--size-player-volume-thumb`
- Value Width：`--width-player-volume-value`
- Slider to Value Gap：`--spacing-1`
- Trailing Padding：`--padding-player-volume-trailing`

##### Motion

- Expand / Collapse Duration：`--duration-player-volume-expand`

##### Interaction

- Volume Button Click：Toggle Mute（按住静音按钮移出整个音量控件时退回默认外观并收起音量条，未松手移回恢复）
- Container Hover：Expanded
- Slider Drag：Change Volume（拖动音量滑块期间持续保持音量条展开，且不触发静音按钮 `Pressed` 态）

##### States

- Collapsed
  - Background：Transparent
- Expanded
  - Background：`--color-player-control-bg-hover`
- Volume Button Pressed
  - 仅左侧静音喇叭按钮区域（`--size-icon-button` × `--size-icon-button`，圆角 `--radius-control`）Background：`--color-player-control-bg-pressed`；拖拽右侧音量滑块不触发按钮 Pressed
- Muted
- Unmuted
- Dragging
- Disabled

### C-12.6 Player Title

#### Shared

##### Anatomy

- Label
  - Content：已入库记录中当前视频的实际文件名（含完整扩展名；远程目录视频展示解码后的可读文件名；应用内重命名后原地同步更新，应用外被改名或移走时不读磁盘重算、保持入库记录的文件名不变）
  - Font Size：`--font-size-body`
  - Font Weight：`600`
  - Color：`--color-player-text-primary`
  - Shadow：`--shadow-player-topbar-title`

##### Sizes

- Maximum Width：顶栏的居中元素可用宽度（无固定最大宽度上限）

##### States

- Default
- Truncated：超出顶栏居中元素可用宽度时，完整保留右侧 `1～2` 级保留后缀（按 [`../workbench/Library and File.md` §3.1](../workbench/Library%20and%20File.md) 与配对字幕提取公共名称与保留后缀；打开时视频已不在库则取最后 `1` 级扩展名兜底，播放中途离库保持已展示名称与拆分边界冻结），仅在左侧公共名称尾部以 `…` 单行省略（极端窄宽下连保留后缀自身都放不下时对整体做单行尾部省略兜底）

### C-12.7 Player Cue Queue Control Bar

#### Shared

##### Anatomy

- Container
  - Background：`--color-player-menu-bg`
  - Border：None
  - Radius：`--radius-player-cue-control-bar`
  - 内部为「左侧独占两排全高 + 右侧上下两排」结构，左右两列间无垂直分隔线
- Left Column — Queue Progress
  - 垂直居中独占两排全高；只读等宽数字（`<当前序号>/<有效队列总条数>`，连续阿拉伯数字无千分位逗号、斜杠两侧无空格；分子 `--color-player-text-primary`，`/` 与分母 `--color-player-text-secondary`），Font Size `--font-size-player-cue-progress`，Font Weight `600`，不接受点击、选词或聚焦
- Right Column — Row 1（宽度严格贴合 Row 2 固有总宽，不被长来源文本撑宽）
  - Source Display（只读，不接受点击、选词或聚焦）：`<来源标签>` + `<类别图标>` + `<单行来源内容>`
    - 标签：英文 `Source:`（后接 `--spacing-1` 间距）、简体中文 `来源：`、繁体中文 `來源：`（全角冒号自带视觉留白，后不额外加间距）；颜色 `--color-player-text-secondary`，Font Size `--font-size-caption`，Font Weight `500`
    - 类别图标：Icon Size `--size-player-cue-source-icon`，颜色 `--color-player-text-secondary`，与来源内容间距 `--spacing-1`（搜索结果 `magnifying-glass`、摘录集 `bookmark-simple`、单条台词 Deep Link `link-simple`）
    - 来源内容：颜色 `--color-player-text-primary`，Font Size `--font-size-caption`，Font Weight `500`，单行尾部省略（`…`）
  - Pin Button（固定显示纯图标按钮，位于右侧第一排最右 / 控制栏右上角）
    - Border：None；Width / Height `--height-player-cue-control`；Radius `--radius-player-cue-control`；Icon Size `--size-player-cue-pin-icon`（`push-pin`，未固定 Regular / 已固定 Fill）
- Right Column — Row 2
  - Toggle Button（`Auto Pause`、`Auto Switch`）
    - Radius：`--radius-player-cue-control`
    - Border Width：`--border-width-control`（内描边）
    - Label：Font Size `--font-size-caption`，Font Weight `600`
  - Gap Stepper
    - Step Buttons（`minus`、`plus`）：Width / Height `--height-player-cue-control`，Radius `--radius-player-cue-control`，Icon Size `--size-player-cue-stepper-icon`
    - Value Label：只读等宽数字（`<N> ms`），Font Size `--font-size-player-time`，Font Weight `600`，居中对齐，不接受输入或聚焦

##### Sizes

- Height：`--height-player-cue-control-bar`
- Padding：`--padding-player-cue-control-bar`
- Column Gap：`--spacing-4`
- Row Gap：`--gap-player-cue-control-bar-row`
- Row 1 Gap（Source Display to Pin Button）：`--spacing-2`
- Source Icon / English Label Gap：`--spacing-1`
- Row 2 Item Gap：`--spacing-3`
- Control Height：`--height-player-cue-control`
- Progress Leading Padding：`--padding-player-cue-progress-leading`
- Toggle Padding Inline：`--padding-player-cue-toggle-x`
- Gap Value Width：按等宽字体下最大位数（`10000`）+ 空格与 `ms` 的实测宽度加上左右各 `--spacing-1` 水平留白动态计算

##### Interaction

- 与 `Settings -> Play` 中的台词队列播放设置实时双向同步，联动约束与基于 `gap` / `非 gap` 状态的即时生效规则详见 [`Playback Core.md`](../playback/Playback%20Core.md)（`Auto Pause` 关闭时 `Auto Switch` 自动关闭并进入 `Disabled`；`Auto Switch` 关闭时 `Gap Stepper` 整体进入 `Disabled`）
- 来源信息随台词队列创建时快照锁定（搜索词 / 摘录集名 / `Deep Link`），不被后续未发起播放的命令面板输入或后台删除列表篡改；来源内容仅在实际发生截断时悬停 1 秒展示完整原文本 Tooltip
- Pin Button 切换固定显示状态并持久化保存（不纳入 `Settings -> Play`）；固定开启后与主 Player UI 显隐解耦（详见 [`UI Interaction Rules.md`](UI%20Interaction%20Rules.md) `# 10`）
- 步进按钮步长 `100ms`，范围 `0 ~ 10000 ms`
- 操作本组件内任意控件均不触发 `Playback Feedback` 或 `Toast`

##### States

- Queue Progress（数据源与 `Playback Overlay -> Playlist` 台词队列一致）
  - 当前台词位于有效队列中：`<1-based 当前序号>/<有效队列总条数>`（单条台词 Deep Link 有效时为 `1/1`）
  - 当前台词已不在媒体库中，队列仍有有效项：`-/有效队列剩余条数`
  - 当前台词已不在媒体库中，且队列有效条数为 `0`：`-/0`
- Source Display
  - Default：完整展示单行来源内容，无 Tooltip
  - Truncated：超出 Row 1 可用宽度时单行尾部省略，悬停 1 秒展示播放页深色 Tooltip 补全完整原文本
- Pin Button
  - Default（Off）：`push-pin` Regular；Background `Transparent`；Icon `--color-player-text-secondary`
  - Hover（Off）：`push-pin` Regular；Background `--color-player-control-bg-hover`；Icon `--color-player-text-primary`
  - Pressed（Off）：`push-pin` Regular；Background `--color-player-control-bg-pressed`；Icon `--color-player-text-primary`
  - Selected（On）：`push-pin` Fill；Background `--color-player-cue-toggle-selected-bg`；Icon `--color-player-text-primary`
  - Selected + Hover（On）：`push-pin` Fill；Background `--color-player-cue-toggle-selected-bg-hover`；Icon `--color-player-text-primary`
  - Selected + Pressed（On）：`push-pin` Fill；Background `--color-player-cue-toggle-selected-bg-pressed`；Icon `--color-player-text-primary`
- Toggle Button
  - Default（Off）：Background `Transparent`；Border `--color-player-cue-toggle-border`；Label `--color-player-text-secondary`
  - Hover（Off）：Background `--color-player-cue-toggle-bg-hover`；Border `--color-player-cue-toggle-border-hover`；Label `--color-player-text-primary`
  - Pressed（Off）：Background `--color-player-cue-toggle-bg-pressed`；Border `--color-player-cue-toggle-border-hover`；Label `--color-player-text-primary`
  - Selected（On）：Background `--color-player-cue-toggle-selected-bg`；Border `--color-player-cue-toggle-selected-border`；Label `--color-player-text-primary`
  - Selected + Hover（On）：Background `--color-player-cue-toggle-selected-bg-hover`；Border `--color-player-cue-toggle-selected-border-hover`；Label `--color-player-text-primary`
  - Selected + Pressed（On）：Background `--color-player-cue-toggle-selected-bg-pressed`；Border `--color-player-cue-toggle-selected-border-hover`；Label `--color-player-text-primary`
  - Disabled：Background `Transparent`；Border `--color-player-cue-toggle-border-disabled`；Label `--color-player-text-tertiary`
- Gap Stepper
  - Enabled：Value Label 数字 `--color-player-text-primary`、`ms` 单位 `--color-player-text-secondary`（与左侧队列总条数同色）；两侧按钮 Default `Transparent`、Hover `--color-player-control-bg-hover`、Pressed `--color-player-control-bg-pressed`，到达 `0 ms` 或 `10000 ms` 边界时对应按钮进入 `Disabled`（图标色 `--color-player-text-tertiary`）
  - Disabled（`Auto Switch` 关闭）：两侧按钮与中间 Value Label（数字与 `ms`）均为 `--color-player-text-tertiary`

## 2.13 Playback Content

### C-13.1 Playback Cue Metadata

#### Shared

##### Anatomy

1. Ordinal
   - Presence：Optional
2. Display Title
3. Time Range

##### Sizes

- Cue Gap：`--spacing-2`
- Item Gap：`--spacing-3`
- Font Family：`--font-family-base`
- Font Size：`--font-size-playback-cue-metadata`
- Line Height：`--line-height-playback-cue-metadata`
- Font Weight：`--font-weight-playback-cue-metadata`

##### Appearance

- Background / Border / Radius / Padding：None

##### States

- Unselected
  - Text Color：`--color-playback-cue-metadata-unselected`
- Selected
  - Text Color：`--color-playback-cue-metadata-selected`

##### Layout

- Placement：Below the complete Visual Line Stack

### C-13.2 Subtitle Focus Cue

#### Shared

##### Anatomy

- Cue Container
- Visual Line Stack
  - Primary Cue Text
- Cue Metadata
  - Presence：Optional
  - Component：Playback Cue Metadata

##### Sizes

- Padding Block：`--padding-subtitle-focus-cue-y`
- Font Family：`--font-family-base`
- Font Size：`--font-size-subtitle-focus-cue`
- Line Height：`--line-height-subtitle-focus-cue`
- Font Weight：`--font-weight-subtitle-focus-cue`
- Internal Visual Line Gap：`--gap-subtitle-focus-internal-line`

##### States

- Unselected
  - Text Color：`--color-subtitle-focus-cue-unselected`
- Selected
  - Text Color：`--color-subtitle-focus-cue-selected`

### C-13.3 Playback Cue Result

#### Shared

##### Anatomy

- Visual Line Stack
  - Primary Cue
  - Cue Group
    - Presence：Optional
- Cue Metadata
  - Presence：Optional
  - Component：Playback Cue Metadata

##### Sizes

- Padding Block：`--padding-subtitle-focus-cue-y`
- Primary Font Size：`--font-size-subtitle-focus-cue`
- Primary Line Height：`--line-height-subtitle-focus-cue`
- Primary Font Weight：`--font-weight-subtitle-focus-cue`
- Cue Group Font Size：`--font-size-subtitle-focus-cue-group`
- Cue Group Line Height：`--line-height-subtitle-focus-cue-group`
- Cue Group Font Weight：`--font-weight-subtitle-focus-cue-group`
- Internal Visual Line Gap：`--gap-subtitle-focus-internal-line`

##### States

- Unselected
  - Primary Color：`--color-subtitle-focus-cue-unselected`
  - Cue Group Color：`--color-subtitle-focus-cue-unselected`
- Selected
  - Primary Color：`--color-subtitle-focus-cue-selected`
  - Cue Group Color：`--color-subtitle-focus-cue-group-selected`

### C-13.4 Playback Cue Reel

#### Shared

##### Anatomy

- Viewport
- Cue Stack
  - Timeline Marker
    - Presence：Optional
  - Cue Content
  - Connector
    - Presence：Optional
- Focus Anchor
- Selected Placement
- Vertical Scrollbar：Scrollbar / Vertical

##### Sizes

- Maximum Content Width：`--width-subtitle-focus-content-max`
- Viewport Vertical Inset：`Playback Overlay`（`Current`、`Subtitle Playlist`、`Collage Editor` 右侧字幕流）顶部缩进 `--spacing-5`（`20px`）、底部缩进 `--spacing-4`（`16px`）；`Command Panel -> Search Results` 顶部与底部对称缩进 `--spacing-4`（`16px`）；垂直滚动条仍从顶栏/头部横线贯通至底栏横线，呼吸带正常响应滚轮，顶/底栏不误触发
- Cue Gap：`--gap-subtitle-focus-cue`
- Marker to Cue Gap：`--spacing-6`
- Connector Width：`--width-playback-cue-timeline-connector`
- Connector to Marker Gap：`--spacing-2`

##### Edge Clamping & Oversized Cues

- 首尾贴边不强制居中：选中项位于列表开头区域时，第 1 条顶部自然贴齐视口顶边（`Playback Overlay` 为顶栏横线下方 `--spacing-5`，`Command Panel -> Search Results` 为头部横线下方 `--spacing-4`）起排，向下切换前几条时画面保持贴顶不动、仅高亮下移，直至目标字幕中心越过视口垂直中线后恢复居中跟滚；选中项位于列表末尾区域、末条底部到达视口底边（底栏横线上方 `--spacing-4`）时对称贴底停住；总内容不足一屏时整体从视口顶边起排且隐藏滚动条。
- 两端连续选词：画布贴顶或贴底停住后，继续通过键盘、滚轮/触控板或拖拽滚动条滑动仍可平滑将焦点推进至第 1 条与最后 1 条并正常完成松手落焦与交互。
- 超长字幕完整排版与整屏步进：单条字幕不截断高度，完整展示全部折行与底部 `Playback Cue Metadata`。通过方向键、手柄或带刻度鼠标滚轮单步导航时，从上方进入超长字幕对齐视口顶边展示开头首屏，从下方退回对齐视口底边展示末尾末屏（初始默认落于超长字幕时对齐顶边展示首屏）；焦点位于超长字幕且滚动方向仍有未露出内容（含剩余不足一屏）时，每次保持当前焦点不变并整行对齐滚动一整屏（视口边缘截断某行文字或元数据时将该行对齐新视口内侧，仅在列表首末边界贴边夹紧），剩余不足一屏滚完后该字幕末尾或开头停在视口上半区或下半区并自然露出相邻字幕，后续在目标未越过视口垂直中线前仅移动焦点不回滚。若窗口拉高使仍有部分内容被切在视口上下边缘外的当前选中字幕恢复为不超过一屏，首次朝被裁切侧单步导航先保持焦点滚回该字幕完整显示位置，再下一步才切往相邻字幕。
- 连续滑动与滚动条松手停靠：触控板双指滑动与拖拽滚动条松手停稳时，若位于超长字幕内部、列表首尾贴边区或视口内仍含部分超长字幕的未居中衔接区，画面原地停住不回弹（后续方向键或刻度滚轮直接从当前停留位置接续起算）；仅在常规短字幕居中区就近居中停靠。

##### Motion

- Scroll：历时 `--duration-subtitle-focus-scroll`，按 `--easing-subtitle-focus-scroll` 过渡
- Focus Fade：导航使焦点字幕改变时，原 `Selected`（或正在淡入）字幕在 `--duration-subtitle-focus-fade-out` 内按 `--easing-subtitle-focus-fade` 过渡为 `Unselected` 颜色；导航期间所有字幕保持 `Unselected` 颜色，停止导航满 `--delay-subtitle-focus-fade-in` 后，目标字幕在 `--duration-subtitle-focus-fade-in` 内按 `--easing-subtitle-focus-fade` 过渡为 `Selected` 颜色（Primary Cue、Cue Group 与 Playback Cue Metadata 同步过渡）；同一字幕内部翻屏或回滚、初始呈现与首尾边界原地导航保持 `Selected` 颜色，不播放过渡

##### States

- Empty
- Loading
- Ready
- Scrolling
- Dragging Scrollbar
- Settling

#### Cue Timeline Layout

- Presence：仅当配置 `Timeline Marker` 时显示；未配置时 `Cue Content` 直接与行左边缘对齐
- Leading Element：Timeline Marker
- Vertical Alignment：Timeline Marker 与 Primary Cue 第一视觉行的可见字形中心位于同一水平线
- Connector：Connect Adjacent Timeline Markers
- Connector Color：`--color-playback-cue-timeline-muted`

#### Timeline Marker Variants

##### Collage Selection

- Component：Checkbox / Playback Selection Checkbox
- Size：`--size-playback-collage-checkbox`
- Checkbox Appearance and States：Unchanged

#### Scrollbar Mapping

- Position Domain：Fractional Cue Ordinal（末条字幕超出一屏时延伸覆盖末条尾部；总内容超出视口即显示滚动条，含列表仅 1 条超长字幕的场景）
- Cue Weight：Equal

#### Variants

##### Focus Cue Reel

- Cue Content：Subtitle Focus Cue

##### Cue Result Reel

- Cue Content：Playback Cue Result
