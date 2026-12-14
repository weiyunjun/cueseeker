# 说明
1. 本文档由人类维护，定义播放相关界面布局（`L-07` ~ `L-09`）：Player、Playback Overlay、Command Panel。
2. 播放页顶底栏显隐、浮层层级屏蔽与全屏规则详见 `/docs/human/design/ui/UI Interaction Rules.md`；字幕流与浮层文本选择规则详见 `/docs/human/design/ui/UI Text Selection Rules.md`。

# 3. Layouts（Part 2：Player, Overlay & Command Panel `L-07` ~ `L-09`）

## 3.7 Player

### L-07.1 Player Topbar Layout

#### Structure

1. Window Controls
2. Return Action
3. Flexible Spacer
4. Player Title
5. Flexible Spacer
6. Trailing Function Region
   1. Command Panel Entry
   2. Task Entry
   3. Settings Entry

#### Components

- Window Controls：系统原生红绿灯
- Icon Button / Default：返回 Workbench
- Player Title
- Icon Button / Default
- Icon Button / Task Entry
- Information Badge / Task Count Badge

#### Sizes

- Height：`--height-app-topbar`
- Task to Settings Gap：`--spacing-1`
- Padding Inline：Leading `--padding-player-topbar-x`，Trailing `--padding-app-topbar-trailing`
- Window Controls：与 App Topbar Layout 同一位置，起点 `--spacing-6`，在 `--height-window-controls-band` 控制带内垂直居中
- Return Action：与 Window Controls 同一水平中线
- Return Action Gap：`--gap-player-window-controls-return`
- Fullscreen：Window Controls 由系统标题栏显示，Return Action 起点改为 `--padding-player-topbar-x`
- 居中元素可用宽度：顶栏宽度减去左右占用较大一侧（含 `--spacing-3` 间距）的两倍，居中元素始终在顶栏中线上

#### Surface

- Gradient Start：`--color-player-topbar-gradient-start`
- Gradient End：`--color-player-topbar-gradient-end`

#### States

- Visible
- Hidden

### L-07.2 Player Bottom Control Bar Layout

#### Structure

1. Player Cue Queue Control Bar
   - Presence：仅台词队列播放（Search / Excerpt / 单条台词 Deep Link 来源）显示，显隐完全跟随 `Player UI`；视频列表播放（Library / Recent 来源）隐藏
2. Progress Region
3. Controls Row
   1. Left Control Group
   2. Flexible Spacer
   3. Right Control Group

#### Components

- Player Cue Queue Control Bar
- Player Progress Scrubber Layout
- Icon Button / Default
- Player Volume Control
- Player Speed Button

#### Sizes

- Height：`--height-player-bottom-control-bar`
- Controls Row Height：`--height-player-bottom-controls-row`
- Padding Inline：`--padding-player-chrome-x`
- Padding Bottom：`--padding-player-chrome-bottom`
- Progress Top Padding：`--padding-player-progress-top`
- Left Control Gap：`--spacing-1`
- Right Control Gap：`--spacing-1`
- Cue Queue Control Bar Leading：`--spacing-5`（配合容器内边距 `--padding-player-cue-control-bar` 与首项左内边距 `--padding-player-cue-progress-leading`，使队列进度首字符与下方进度条左侧当前时间在 `32px` 处严格左对齐）
- Cue Queue Control Bar Bottom to Progress Hit Area Gap：`--spacing-1`（位于 `Player Progress Time Capsule` 层级之下）

#### Surface

- Gradient Start（Bottom）：`--color-player-topbar-gradient-start`
- Gradient End（Top）：`--color-player-topbar-gradient-end`

#### States

- Visible
- Hidden

### L-07.3 Player Progress Scrubber Layout

#### Structure

1. Current Time
2. Player Progress Scrubber
3. Right Time Button（总时间 / 剩余时间切换）
4. Player Progress Time Capsule
   - Presence：Hover or Dragging

#### Components

- Player Time Display
- Player Progress Scrubber
- Player Progress Time Capsule

#### Sizes

- Padding Inline：`--padding-player-chrome-x` + `--spacing-2`（左侧当前时间左边缘对齐 `32px` 边距；右侧时间按钮圆角底框围绕完整固定预留时间槽位［含左侧预留负号位］向外侧外扩 `--padding-player-time-button-x` 与上下各 `2px`，保持右侧时间文字右边缘始终对齐 `32px` 边距，不撑高 `18px` 进度条行）
- Time to Scrubber Gap：`--spacing-3`（以左右固定预留时间槽位内侧边缘起算，进度条轨道长度在播放推进及切换总时间/剩余时间前后恒定不变）
- Hit Area Height：`--height-player-progress-hit-area`
- Track Height：`--height-player-progress-track`
- Hover Track Height：`--height-player-progress-track-hover`

#### States

- Default
- Hover
- Dragging
- No Duration

### L-07.4 Playback Feedback Overlay Layout

#### Position

- Anchor：App 窗口左上角，不锚定视频画面
- Padding Top：`--height-app-topbar` 与 `--spacing-1` 之和；当 `Player Error Banner` 同时可见时，排列在 `Player Error Banner` 下方 `--spacing-1` 处
- Padding Leading：`--spacing-6`
- Layer：Above Video（仅在播放器画面展示；当 `Playback Overlay` 或 `Command Panel` 打开时隐藏）
- 不随 Player UI 隐藏

#### Timing

- Duration：Playback Feedback / Duration（按住播放页快进、快退、上一项、下一项快捷键或对应手柄输入期间暂停自动隐藏倒计时并保持双行反馈常显，直至松手后才开始 `1` 秒倒计时）
- 列表中没有有效项时在播放器画面导航（上一个、下一个、视频播完自动播放下一个；台词队列 Auto Switch 无有效项时在自动暂停后静默停住，不弹出提示）：由 Playback Feedback 单行呈现（持续 1 秒），台词队列来源统一为 `No Available Cues`，视频列表来源为 `No Available Videos`
- 加载状态（Spinner + `Loading` 文案）：常规操作 HUD 优先级高于加载状态；无操作 HUD 时等待画面超过 `--delay-playback-loading-feedback` 仍未就绪则显示加载状态，有操作 HUD 时待操作 HUD 结束后再按 `--delay-playback-loading-feedback` 计时，超时仍未就绪才显示加载状态；画面就绪或加载失败时立即消失

#### Components

- Playback Feedback

#### States

- Hidden
- Visible

### L-07.5 Player Error Banner Layout

#### Position

- Anchor：App 窗口左上角，不锚定视频画面
- Padding Top：`--height-app-topbar` 与 `--spacing-1` 之和
- Padding Leading：`--spacing-6`
- 窗口变窄使视频出现黑边时仍在顶栏之下，可落在黑边上；全屏同此规则
- Layer：Above Video, Playback Overlay and Command Panel
- 不随 Player UI 隐藏

#### Lines

| 行 | 出现条件 | 文案 |
| --- | --- | --- |
| 视频 | 视频文件无法加载 | `Couldn’t load the video file: <绝对路径>` |
| 视频 | 播放器的其它错误 | `Playback error: <播放器给出的原因>` |
| 字幕 | 字幕文件无法读取 | `Couldn’t load the subtitle file: <绝对路径>` |
| 无效项 | 播放或打开不在数据库中的项 | `This item is no longer in the library.` |

- 文案不区分 ASS 与 SRT，也不出现渲染器等内部名称

#### Timing

- Duration：Player Error Banner / Duration，自出现起计时；对应的视频或字幕被替换时提前消失，两者以先到者为准。视频那一行的来源是当前视频，字幕那一行的来源是当前字幕，切换视频同样视为替换
- 同一行出现新的报错时替换旧的并重新计时
- 焦点、指针与窗口是否可见都不影响计时；暂停、播放、拖动进度、开关 Playback Overlay 同样不影响
- 各行均消失时框消失

#### Components

- Player Error Banner

#### States

- Hidden
- Entering
- Visible
- Exiting

## 3.8 Playback Overlay

### L-08.1 Playback Overlay Layout

#### Structure

1. Overlay Surface
2. Playback Topbar
3. View Content Region
4. Playback Footer

#### Components

- Playback Topbar Layout
- Playback Current Layout
- Playback Playlist Layout
- Playback Collage Editor Layout
- Playback Footer Layout

#### Surface

- Background：`--color-subtitle-focus-overlay-bg`
- Shadow：`--shadow-player-overlay`

#### Sizes

- Content Padding Inline：`--spacing-8`
- Content Scroll Viewport & Vertical Padding：全部模块的滚动视口与垂直滚动条均 100% 撑满 `45px` 顶栏分割线至 `Playback Footer` 顶部分割线（零外缩进，中间滚动时内容直达上下分割线裁切）；滚动内容首尾对称保留顶部 `--spacing-5`（`20px`）与底部 `--spacing-5`（`20px`）内边距

#### States

- Closed
- Opening
- Current
- Playlist
- Collage
- Covered
  - 触发：Command Panel 或模态 Dialog 打开
  - 内容照常显示，不接受指针、滚轮与键盘
  - 打开上层时自动收起已展开的菜单
- Closing

### L-08.2 Playback Topbar Layout

#### Structure

1. Window Controls
2. Return Action
3. Tabs
4. Trailing Function Region
   1. Command Panel Entry
   2. Task Entry
   3. Settings Entry

#### Components

- Window Controls：系统原生红绿灯
- Icon Button / Default：返回 Playback
- Icon Button / Default
- Icon Button / Task Entry
- Information Badge / Task Count Badge
- Tabs
- Tab

#### Surface

- Background：`--color-subtitle-focus-overlay-bg`
- Bottom Divider：下沿贯通整窗的 `--border-width-control`（`1px`）`--color-border-divider` 分隔线

#### Sizes

- Height：`--height-app-topbar`
- Tabs：默认在顶栏水平居中；空间不足时保持与左、右按钮区至少 `--spacing-3` 间距并向空余一侧偏移

#### Spacing

- Trailing Margin：`--padding-app-topbar-trailing`
- Trailing Gap：`--spacing-1`
- Window Controls 与 Return Action：与 Player Topbar Layout 同一位置

#### Keyboard

- `Tab` / `Shift + Tab`：按无障碍顺序遍历组件（详见 [`UI Accessibility Rules.md`](UI%20Accessibility%20Rules.md)）

#### States

- Current
- Playlist
- Collage

### L-08.3 Playback Footer Layout

#### Structure

1. Status
2. Action Region

#### Components

- Shortcut Action Button
- Keycap
- Menu / Dropdown Menu

#### Sizes

- Minimum Height：`--min-height-playback-footer`
- Padding Block：`--spacing-2`
- Padding Inline：`Playback Overlay` 各界面跟随各自上方内容区水平边界对齐；`Command Panel` 一级界面左右均为 `--spacing-5`（`20px`）；`Command Panel` 三个二级界面（`Search Results`、`Recent Videos`、`Recent Excerpt Lists`）左边距为 `--spacing-8`（`32px`，使左侧状态文字与上方内容区域最左侧文字严格左对齐）、右边距为 `--spacing-5`（`20px`）
- Status to Action Minimum Gap：`--spacing-3`
- Action Gap：`--spacing-2`（多排折行时的行间距为 `--spacing-1`）

#### Layout

- 上沿贯通容器左右绘制 `--border-width-control`（`1px`）`--color-border-divider` 分隔线（`Playback Overlay` 各界面处于整页空状态时不显示底栏及顶部分割线）
- 单行完整宽度可容纳时，`Status` 在左侧左对齐，动作按钮组在右侧右对齐（`Command Panel Root` 无 `Status`，动作按钮组直接靠右对齐）
- 单行可用宽度不足时不拆左右双列，按整行折行：第一排左侧保留 `Status`（左对齐），右侧在剩余宽度内按从左到右顺序放入可容纳的前几个动作按钮并靠右对齐（极端窄度下第一排容不下首个按钮时仅保留 `Status`）；超出按钮按顺序折入占满底栏完整可用宽度的后续排且每排均靠右对齐，底栏高度随排数自动增高，所有文字与按钮完整展示不省略

#### Actions

| 所在界面 | Status | 有可选中条目时的右侧动作（从左到右） | 空状态 / 无可选中条目表现 |
| --- | --- | --- | --- |
| Playback Current | 字幕条数 | Play `Return` → Save to Excerpt List `S` → More `M` | 整页空状态隐藏底栏与顶部分割线 |
| Playback Playlist / Subtitle Playlist | 字幕条数 | Play `Return` → Save to Excerpt List `S` → More `M` | 整页空状态隐藏底栏与顶部分割线 |
| Command Panel / Search Results | 结果数 | Play `Return` → Save to Excerpt List `S` → More `M` | `0` 条结果或加载中尚未产出结果时仅显示左侧状态计数（未产出计数时留空），隐藏全部动作按钮且不响应动作快捷键 |
| Playback Playlist / Video Playlist | 视频数 | Play / Resume `Return` → More `M` | 整页空状态隐藏底栏与顶部分割线 |
| Command Panel / Recent Videos | 视频数 | Play / Resume `Return` → More `M` | `0` 条记录（含无文件夹引导空状态）时仅显示左侧 `0 videos`，隐藏全部动作按钮且不响应动作快捷键 |
| Command Panel / Recent Excerpt Lists | 摘录集数 | Play / Resume `Return` → More `M` | `0` 条记录（含无文件夹引导空状态）时仅显示左侧 `0 excerpt lists`，隐藏全部动作按钮且不响应动作快捷键 |
| Playback Collage | 已选台词条数 / 选择上限 `100`（英文 `xx / 100 cues selected`，简中 `已选 xx / 100 条台词`，繁中 `已選 xx / 100 條台詞`） | Select `Return` → Copy Collage `P` → Export Collage `S` | 字幕不在库中的整页空状态隐藏底栏与顶部分割线；已选 `0` 条属正常编辑态，完整显示底栏 |
| Command Panel Root | None | Close `Esc` → Open `Return`（选中 Paste Current Cue 时为 Paste `Return`） | 常驻完整显示 |

- 视频与摘录集 `3` 个卡片网格界面（`Video Playlist`、`Recent Videos`、`Recent Excerpt Lists`）首按钮随当前选中卡片状态在 `Play` 与 `Resume` 间实时切换（判定规则与工作台卡片菜单一致；选中 `0` 条有效台词的摘录集时显示 `Play`）
- `Save to Excerpt List` 打开 `Excerpt Destination Submenu` 选择目标列表，不直接保存；结果由主窗口右下角 Toast 呈现，成功时 Icon 为实心书签，失败或已存在时 Icon 为 warning
- `More` 以该按钮为锚点展开 `Dropdown Menu`（打开期间按钮呈 `Open` 态，各界面菜单项定义详见 [`UI Components - Controls.md` `C-04.1`](UI%20Components%20-%20Controls.md)，双菜单互切与子项全态快捷键规则详见 [`UI Interaction Rules.md` §3.1 & §7](UI%20Interaction%20Rules.md)）；底栏 `More` 或 `Save to Excerpt List` 菜单打开期间，在独立 `Settings` 窗口切换 `Show Cue Group` 或 `Application Language` 时菜单保持打开，在当前选中条目存在 `Cue Group Text` 时同步原地增删 `Copy Cue Group Text` 与 `Copy Cue Group Deep Link`（无 `Cue Group Text` 时保持不出现）、刷新多语言文案，并同步更新菜单可选范围、宽高与挂靠在对应底栏按钮最新位置上的弹出坐标
- 对不在数据库中的项执行 `Save to Excerpt List`、`Copy Cue Deep Link` 或 `Copy Cue Group Deep Link` 时拦截，由主窗口右下角 Toast 呈现（持续 3 秒），Icon 为 warning，文案 `Cue Not in Library`，面板保持打开；执行 `Play` 时关闭浮层，进入黑屏播放界面并由 `Player Error Banner` 报错；从 `Playback Overlay` 正常执行 `Play` 进入播放时不显示 `Play` `Playback Feedback`
- 在 `Command Panel` 的 `Recent Excerpt Lists` 中打开在当前搜索与筛选下没有有效台词的摘录集时拦截，由主窗口右下角 Toast 呈现（持续 3 秒），Icon 为 warning，文案 `No Available Cues`，面板保持打开
- 表中字母为默认键位，Keycap 显示 `Settings -> Shortcuts` 中的当前生效键位，修饰键（`⌃ → ⌥ → ⇧ → ⌘`）与主键各占一个 Keycap；快捷键已清空或处于同界面冲突时不显示 Keycap

#### States

- Default

### L-08.4 Playback Current Layout

#### Structure

1. Subtitle Region
   1. Playback Cue Reel / Focus Cue Reel
   2. Vertical Scrollbar

#### Components

- Playback Cue Reel / Focus Cue Reel
- Subtitle Focus Cue
- Playback Cue Metadata
- Scrollbar / Vertical

#### Sizes

- Maximum Content Width：`--width-subtitle-focus-content-max`
- Cue Gap：`--gap-subtitle-focus-cue`

#### Cue Timeline

- Marker：None
- Metadata Ordinal：None

#### States

- Loading
- Ready
- Empty：当前字幕不在数据库中时，居中显示 Empty State（图标 `subtitle-question`），文案 `This subtitle is no longer in the library.`
- Scrolling
- Settling

### L-08.5 Playback Playlist Layout

#### Structure / Subtitle Playlist

1. Subtitle Region
   1. Playback Cue Reel / Cue Result Reel
   2. Vertical Scrollbar

#### Structure / Video Playlist

1. Library Episode Grid（滚动视口与垂直滚动条 100% 撑满顶栏横线至底栏横线，滚动内容内部顶部与底部内边距均为 `--spacing-5`（`20px`），向上与向下键盘/手柄/无障碍定位距离均为 `--spacing-5`（`20px`））

#### Components

- Playback Cue Reel / Cue Result Reel
- Playback Cue Result
- Playback Cue Metadata
- Scrollbar / Vertical
- Library Episode Grid Layout
- Recent Watching Card Layout

#### Cue Timeline / Subtitle Playlist

- Marker：None
- Metadata Ordinal：Cue Playlist 1-based Position，形如 `#238`

#### States

- Subtitle Playlist
- Video Playlist
- Loading
- Ready
- Empty：播放列表中没有仍在数据库中的项时，居中显示 Empty State（Subtitle Playlist 图标为 `subtitle-question`，Video Playlist 图标为 `video-question`），文案 `No indexed items in this playlist.`

### L-08.6 Playback Collage Editor Layout

#### Structure

1. Collage Preview Region
2. Subtitle Selection Region

#### Collage Preview Region

1. Collage Image Viewport
2. Vertical Scrollbar

#### Subtitle Selection Region

1. Playback Cue Reel / Focus Cue Reel
2. Vertical Scrollbar

#### Components

- Empty State
- Playback Cue Reel / Focus Cue Reel
- Subtitle Focus Cue
- Checkbox / Playback Selection Checkbox
- Playback Cue Metadata
- Scrollbar / Vertical

#### Sizes

- Region Width：1fr / 1fr
- Region Padding Inline：`--spacing-8`
- Content Scroll Viewport & Vertical Padding：左右两栏滚动视口与垂直滚动条均 100% 撑满顶栏横线至底栏横线（零外缩进，中间滚动时预览图与字幕均直达上下横线裁切），且两栏垂直滚动条均贴齐各自半栏父容器右边缘内侧（左栏滚动条位于右侧 `--spacing-8` 留白区外沿，不与截图画面及悬停放大边缘重合）；左栏长截图滚动文档内部顶/底内边距与右栏字幕卷轴首/尾内边距均为 `--spacing-5`（`20px`）；右侧新勾选台词（取消勾选、初始默认勾选、切换标签页与窗口缩放除外）且对应截图组合成上屏后，若该组未完整位于左侧视口上下各 `--spacing-5`（`20px`）留白范围内，按无障碍同款最小幅度规则沿用 `--duration-subtitle-focus-scroll` 与 `--easing-subtitle-focus-scroll` 平滑滚入可视区（左侧手动滚轮或拖拽滚动条立即打断接管）

#### Cue Timeline

- Marker：Checkbox / Playback Selection Checkbox
- Metadata Ordinal：None

#### States

- Loading Preview
- Ready
- Empty Selection：未勾选任何字幕（已选条数为 0）时，左侧预览区容器内居中显示 Empty State（图标 `collage-hint`），文案 `Select subtitles to build a collage.`
- Empty：当前字幕不在数据库中时，居中显示 Empty State（图标 `subtitle-question`），文案 `This subtitle is no longer in the library.`
- Rendering
- Selection Limit Reached：已选满 `100` 条上限时，未勾选台词隐藏左侧圆形 `Checkbox` 且不绘制与未勾选台词相邻的垂直连接线（仅紧邻上下两条均已勾选的 `Checkbox` 之间保留连接线；左侧勾选框槽位水平留空宽度保持不变），所有台词正文与元数据维持常规焦点/非焦点颜色不变，焦点移动与滚动导航完整保留（点击未勾选行或对其按 `Return` / 点 `Select` 不新增勾选，对已勾选行照常取消勾选）
- Exporting
- Group Hovered
  - 指针所在的截图组整体放大：Scale `--scale-collage-group-hover`，Duration `--duration-collage-group-hover`，easeOut
  - 放大部分水平可越过图片边缘与相邻组、垂直可越过相邻组及首尾内边距区域自然展开，并以顶栏横线与底栏横线为上下硬边界（不越过上下分界横线）；其余画面不变

## 3.9 Command Panel

### L-09.1 Command Panel Root Layout

#### Structure / Empty Query

1. Search Field（占位提示 `Search cues`）
2. Option List
   1. Paste Current Cue（存在可用台词时显示，标题右侧单行显示当前台词）
   2. Recent Videos
   3. Recent Excerpt Lists
   4. Return to Workbench
   5. Quit CueSeeker
3. Footer

#### Structure / Filled Query

1. Search Field
2. Option List
   1. Search Action（精确结果数统计完成后，右侧 Trailing Slot 显示 `xx results`）
   2. Paste Current Cue（存在可用台词时显示，标题右侧单行显示当前台词）
   3. Recent Videos
   4. Recent Excerpt Lists
   5. Return to Workbench
   6. Quit CueSeeker
3. Footer

#### Components

- Search Field
- Menu Item / Action Menu Item
- Playback Footer Layout
- Scrollbar / Vertical

#### Sizes

- Placement & Window Margin：与 `C-10.1 Dialog` 共用同一套窗口正中居中与外边距规则（水平 `--margin-dialog-window-x`，对称纵向 `--height-app-topbar` + `--gap-dialog-window-topbar`，静止态顶边距顶栏下沿至少 `24px`）
- Width：`min(--width-command-panel-max, 窗口宽 - 2 × --margin-dialog-window-x)`（任意窗宽下与 `L-06.6 Filter` 完全同宽）
- Height：固定高度模式，取 `min(--height-command-panel-max, 窗口高 - 2 × (--height-app-topbar + --gap-dialog-window-topbar))`（一级与所有二级视图保持固定高度不随内容增减跳变；一级根视图顶部搜索框容器顶/底内边距均为 `--spacing-5`（`20px`），下方选项滚动视口上沿紧贴搜索框容器下沿、下沿直通底栏横线，选项滚动内容顶部内边距 `0px`、底部内边距 `--spacing-5`（`20px`），保持首项距搜索框 `--spacing-5`（`20px`）、滚到底末项距底栏横线 `--spacing-5`（`20px`），窗口高度不足时垂直滚动并在键盘/无障碍切换选中项时自动按顶部 `0px`（距搜索框 `20px`）、底部 `20px` 滚入可视区）
- Content Padding：`--spacing-5`
- Option Item Height：`--height-command-panel-item`
- Option Item Radius：`--radius-action-menu-item`
- Option Item Gap：`0px`（选项紧贴排列，无障碍选中时绘制内边距光圈）

#### Surface

- Background：`--color-bg-dialog`
- Radius：`--radius-dialog`
- Shadow：`--shadow-dialog`
- Outline：`--color-dialog-outline`，容器外侧 1 物理像素
- Edge Highlight：`--color-dialog-edge-highlight`，容器内侧 `1px`
- Scrim：`--color-command-panel-scrim`

#### Layer

- 位于 Playback Overlay 之上，独立浮于底层播放页之上（打开、关闭或在一/二级视图间切换绝不改变底层视频画面与底部播控栏的几何尺寸和位置）
- 打开期间独占指针、滚轮与键盘
- 打开时自动关闭下层已展开的菜单

#### States

- Empty Query
- Filled Query
- Navigating
- Opening Secondary

### L-09.2 Command Panel Secondary Layout

#### Structure

1. Header
   1. Back Action
   2. Title
   3. Filter Trigger：仅 Search Results
   4. Sort Trigger：仅 Search Results
2. Content Region
3. Footer

#### Components

- Icon Button
- Section Title
- Button / Neutral
- Menu
- Information Badge / Task Count Badge
- Playback Footer Layout
- Scrollbar / Vertical

#### Sizes

- Header Height：`--height-command-panel-header`
- Header Item Gap：`--spacing-3`
- Content Horizontal Padding：`--spacing-5`
- Content Scroll Viewport & Vertical Padding：二级视图全部页面的滚动视口与垂直滚动条均 100% 撑满头部横线至底栏横线（零外缩进，中间滚动时内容直达头部横线与底栏横线裁切）；`Recent Videos` 与 `Recent Excerpt Lists` 滚动内容内部顶/底内边距及向上/向下定位距离均为 `--spacing-5`（`20px`，回到首排卡片时归零露出首个时间分组标题），`Search Results` 字幕卷轴首/尾内边距对称设为 `--spacing-5`（`20px`）

#### Layout

- Header 下沿贯通弹窗左右绘制 `--border-width-control`（`1px`）`--color-border-divider` 分隔线（一级根视图顶部搜索框下方不绘制横线）
- Header 内 Title 位于 Back Action 右侧左对齐，占满右侧按钮区（或右内边缘）之外的剩余宽度，单行超出时尾部截断

#### Variants

- Recent Videos
  - Content：Recent Watching Card Grid（按 Recent Layout 时间分组展示；无记录时，若 `File` 无任何已入库文件夹则居中展示带 `Go to Files` 按钮的 `folder-hint` Empty State，点击退出播放页并进入工作台 `File` 一级界面；否则居中展示图标 `video` 的 Empty State，文案 `No recent videos yet.`）
- Recent Excerpt Lists
  - Content：Excerpt List Card Grid（按 Recent Layout 时间分组展示；无摘录集时，若 `File` 无任何已入库文件夹则居中展示带 `Go to Files` 按钮的 `folder-hint` Empty State，点击退出播放页并进入工作台 `File` 一级界面；否则居中展示图标 `excerpt` 的 Empty State，文案 `No recent excerpt lists yet.`）
- Search Results
  - Header：右侧依次为 Filter Trigger、Sort Trigger，样式与交互同 Search / Excerpt Toolbar Layout 的 Search
  - Content：Command Panel Search Results Layout

### L-09.3 Command Panel Search Results Layout

#### Structure

1. Playback Cue Reel / Cue Result Reel（全量按需展示，不设条数上限；首屏 100 条就绪后即刻渲染，全量就绪后在原结果集尾部平滑扩展，不中断当前焦点、滚动与文本选区）
2. Vertical Scrollbar（全量结果尚未就绪前隐藏且不响应拖拽，待全量就绪后按真实总条数呈现）

#### Components

- Playback Cue Reel / Cue Result Reel
- Playback Cue Result
- Playback Cue Metadata
- Scrollbar / Vertical

#### Cue Timeline

- Marker：None
- Metadata Ordinal：Search Result 1-based Position，形如 `#238`

#### States

- Loading
- Results（Footer Status 统一显示 `xx results`，单数 `1 result`，无“仅显示前 100 条”后缀；从一级界面同词同 Filter 且索引未变更进入时，若一级已算出精确总数则在全量加载期间立即承接显示，全量完成后自动同步最新精确总数，切换 Filter/排序、划词重搜或搜索失败时不残留旧总数）
- Empty：无匹配结果时居中展示 Empty State（图标 `search-no-results`）
- Scrolling
- Settling
