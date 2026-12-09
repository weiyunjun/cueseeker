# 版本

`main`

# 关联设计

- `docs/human/design/ui/UI Index.md`
- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/Icon Registry.md`
- `docs/human/design/ui/Tooltip Usage Registry.md`

# 需求描述

重构播放页左下角台词队列控制栏（`C-12.7 Player Cue Queue Control Bar` / `L-07.2`）的视觉主次层级与布局：移除右上角固定显示图钉（Pin）按钮并统一随 `Player UI` 显隐，改为「上排只读信息层（`18px` 等大队列进度 + 整行统一调淡来源）+ 下排低频控制层（前置小圆勾无框开关 + 一体化低压暗框居中步进器）」的上下主次分层结构。

## 1. 设计变量（Tokens）与注册表变更

播放器播控表面在系统 Light Mode 与 Dark Mode 下保持固定深色中性值不变（`--font-size-player-cue-progress: 18px` 维持原值不变，与 `Playback Feedback` 字号保持一致）：

| 变更类型 | Token | 变更前 | 变更后 | 说明 |
| --- | --- | --- | --- | --- |
| **新增** | `--color-player-cue-control-active` | — | Light / Dark `rgba(255,255,255,0.80)` | 下排已开启开关（实心圆勾与文字）及启用态 Stepper 毫秒数字前景 |
| **新增** | `--color-player-cue-stepper-bg` | — | Light / Dark `rgba(255,255,255,0.05)` | 间隔时间 Stepper 启用态一体化外框底色 |
| **新增** | `--color-player-cue-stepper-border` | — | Light / Dark `rgba(255,255,255,0.12)` | 间隔时间 Stepper 启用态外框 `1px` 内描边 |
| **新增** | `--color-player-cue-stepper-bg-disabled` | — | Light / Dark `rgba(255,255,255,0.02)` | 间隔时间 Stepper 禁用态外框底色 |
| **新增** | `--color-player-cue-stepper-border-disabled` | — | Light / Dark `rgba(255,255,255,0.06)` | 间隔时间 Stepper 禁用态外框 `1px` 内描边 |
| **新增** | `--height-player-cue-info-row` | — | `22px` | 上排只读信息行（队列进度 + 来源信息）高度 |
| **新增** | `--size-player-cue-toggle-icon` | — | `16px` | 开关前置圆形勾选图标（`circle` / `check-circle`）方框尺寸 |
| **新增** | `--size-player-cue-stepper-button` | — | `22px` | `28px` 高一体化 Stepper 内嵌左右 `−` / `+` 按钮宽高 |
| **修改** | `--height-player-cue-control-bar` | `78px` | `--height-player-cue-info-row`、`--height-player-cue-control`、`--gap-player-cue-control-bar-row` 与两倍 `--padding-player-cue-control-bar` 之和（`72px`） | 移除 `28px` 图钉按钮并改为上下分层后的容器总高（`22 + 28 + 6 + 2×8 = 72px`） |
| **删除** | `--color-player-cue-toggle-border` | `rgba(255,255,255,0.16)` | — | 开关改为无常驻外框样式 |
| **删除** | `--color-player-cue-toggle-border-hover` | `rgba(255,255,255,0.26)` | — | 同上 |
| **删除** | `--color-player-cue-toggle-border-disabled` | `rgba(255,255,255,0.08)` | — | 同上 |
| **删除** | `--color-player-cue-toggle-selected-bg` | `rgba(255,255,255,0.18)` | — | 开关已开启态无常驻填充底色，且图钉按钮已移除 |
| **删除** | `--color-player-cue-toggle-selected-bg-hover` | `rgba(255,255,255,0.25)` | — | 同上 |
| **删除** | `--color-player-cue-toggle-selected-bg-pressed` | `rgba(255,255,255,0.32)` | — | 同上 |
| **删除** | `--color-player-cue-toggle-selected-border` | `rgba(255,255,255,0.74)` | — | 移除旧胶囊已开启态亮白描边 |
| **删除** | `--color-player-cue-toggle-selected-border-hover` | `rgba(255,255,255,0.88)` | — | 同上 |
| **删除** | `--size-player-cue-pin-icon` | `16px` | — | 移除右上角图钉固定按钮 |
| **删除** | `--padding-player-cue-toggle-x` | `10px` | — | 小圆勾开关改为复用 `--spacing-1`（左 `4px`）与 `--spacing-2`（右 `8px`） |

- **图标与提示注册表清理**：从图标名录移除 `push-pin`（`Regular` 与 `Fill`），补充 `circle`（`Regular`）与 `check-circle`（`Fill`）在 `C-12.7 Toggle Button`（`16px`）的使用位置；从 Tooltip 注册表移除 `player.control.cue_queue_pin` 场景。
- **既有变量保留复用**：`--color-player-cue-toggle-bg-hover`（`0.10`）与 `--color-player-cue-toggle-bg-pressed`（`0.16`）继续保留，供进度条右侧时间切换按钮（`C-12.2`）与本组件小圆勾开关悬停/按下底色共用。

## 2. 移除图钉（Pin）按钮与显隐统一（`L-07.2` / `C-12.7`）

1. 彻底移除控制栏右上角 `Pin Button`、其悬停提示、无障碍节点以及跨会话/重启持久化的固定显示开关状态。
2. 台词队列控制栏仅在台词队列播放（Search / Excerpt / 单条台词 Deep Link 来源）显示，视频列表播放（Library / Recent 来源）隐藏；其显隐完全跟随 `Player UI`（`Player UI` 因 3 秒指针静止、指针移出窗口暴露区或进入全屏而隐藏时，台词队列控制栏同步隐藏，不再独立常驻）。

## 3. 上下主次分层布局、等大进度与来源统一调淡（`C-12.7`）

1. **容器与上下双排结构**：
   - 外框维持背景 `--color-player-menu-bg`、无外边框、圆角 `--radius-player-cue-control-bar`（`10px`）、四周内边距 `--padding-player-cue-control-bar`（`8px`）、总高 `--height-player-cue-control-bar`（`72px`）、距窗口左边缘 `--spacing-5`（`20px`）、底边位于进度条热区上方 `--spacing-1`（`4px`）。
   - 内部由「左全高 + 右双排」改为**上下主次两排**，两排垂直间距 `--gap-player-cue-control-bar-row`（`6px`），无分隔线：
     - **上排（只读信息行，高 `--height-player-cue-info-row: 22px`，总宽严格贴合下排固有总宽）**：左内边距 `--padding-player-cue-progress-leading`（`4px`，使队列进度首字符落在 `20 + 8 + 4 = 32px` 处，与下方进度条左侧当前时间严格左对齐）；从左到右依次顺排 `Queue Progress` 与 `Source Display`（来源信息左起紧跟在进度右侧，不右对齐），两者固定间距 `--spacing-5`（`20px`）并在 `22px` 行高内垂直居中对齐；进度位数增减或长来源文本均不撑宽控制栏外框。
     - **下排（控制行，高 `--height-player-cue-control: 28px`）**：从左到右依次排列 `Auto Pause` 开关 → `Auto Switch` 开关 → `Gap Stepper`，三项间距统一为 `--spacing-2`（`8px`）。
2. **队列进度（Queue Progress）保持 `18px` 等大双色对比**：
   - 保持只读等宽连续阿拉伯数字（无千分位逗号、斜杠两侧无空格，既有有效/离库取值矩阵不变）；分子、斜杠 `/` 与总条数分母统一保持等大字号 `--font-size-player-cue-progress`（`18px`）、字重 `600`（与 `Playback Feedback` 视觉规范一致），其中当前序号（分子）为全卡唯一常驻最高亮白 `--color-player-text-primary`（`0.94`），斜杠 `/` 与总条数（分母）为 `--color-player-text-secondary`（`0.62`）。
3. **来源信息（Source Display）整行统一调淡与全角中文冒号保真**：
   - 格式维持 `<来源标签>` + `<14px 类别图标>` + `<单行来源内容>`（只读，不可点击、选词或聚焦；英文 `Source:` 后保留 `--spacing-1: 4px`，简体中文 `来源：` 与繁体中文 `來源：` 均保持完整全角冒号字宽渲染不被半角压缩且冒号后不额外加间距，图标与来源内容间距 `--spacing-1: 4px`）；
   - **整行三部分（标签、类别图标、来源内容）统一使用 `--color-player-text-secondary`（`0.62`）**、字号 `--font-size-caption`（`12px`）、字重 `500`；来源内容超出上排剩余可用宽度时单行尾部省略（`…`），仅在实际发生截断时悬停 1 秒展示播放页深色 Tooltip 补全完整原文本（播放期间先切过无需截断的短来源、再切到发生截断的长来源时，截断 Tooltip 仍须正常恢复触发）。

## 4. 前置小圆勾无框开关与一体化居中步进器（`C-12.7`）

1. **`Auto Pause` 与 `Auto Switch` 前置小圆勾轻量开关**：
   - 高度 `--height-player-cue-control`（`28px`），圆角 `--radius-player-cue-control`（`6px`），无外边框（`Border: None`）；左内边距 `--spacing-1`（`4px`，首开关 `16px` 图标方框左缘对齐 `32px` 垂直轴）、右内边距 `--spacing-2`（`8px`）；左侧前置圆形勾选图标（`--size-player-cue-toggle-icon: 16px`）与右侧标签文字（`--font-size-caption: 12px`，字重 `--font-weight-control: 500`）间距 `--spacing-1`（`4px`）。同时归属按下态白名单与选中态白名单，7 态视觉矩阵如下：

| 开关状态 | 背景填充 | 前置图标（`16px`） | 图标与文字颜色 |
| --- | --- | --- | --- |
| **未开启 · Default** | `Transparent` | `circle`（Regular） | `--color-player-text-secondary` |
| **未开启 · Hover** | `--color-player-cue-toggle-bg-hover` | `circle`（Regular） | `--color-player-text-primary` |
| **未开启 · Pressed** | `--color-player-cue-toggle-bg-pressed` | `circle`（Regular） | `--color-player-text-primary` |
| **已开启 · Selected** | `Transparent` | `check-circle`（Fill，镂空勾透出深色底） | `--color-player-cue-control-active` |
| **已开启 · Selected + Hover** | `--color-player-cue-toggle-bg-hover` | `check-circle`（Fill，镂空勾透出深色底） | `--color-player-text-primary` |
| **已开启 · Selected + Pressed** | `--color-player-cue-toggle-bg-pressed` | `check-circle`（Fill，镂空勾透出深色底） | `--color-player-text-primary` |
| **禁用 · Disabled** | `Transparent` | `circle`（Regular） | `--color-player-text-tertiary` |

2. **`Gap Stepper` 一体化低压暗框与数字居中（对齐 `C-01.4 Number Field` 规范）**：
   - **容器与内嵌按钮**：外框高度 `--height-player-cue-control`（`28px`）、圆角 `--radius-player-cue-control`（`6px`）、内描边宽度 `--border-width-control`（`1px`）、内部无竖向分隔线、四周外内距复用 `--padding-number-stepper`（`3px`，即含 `1px` 内描边后框内四周留白 `2px`）；左右内嵌 `minus` / `plus` 步进按钮宽高 `--size-player-cue-stepper-button`（`22×22px`）、圆角复用 `--radius-number-stepper-button`（`4px`）、图标尺寸 `--size-player-cue-stepper-icon`（`14px`）。
   - **动态总宽与数字区等距居中**：固定总宽按 `2 × --padding-number-stepper (3px)` + `2 × --size-player-cue-stepper-button (22px)` + `2 × --spacing-2 (8px)` + `--font-size-player-time (12px)` 等宽数字字体下最大 5 位数字（`10000`）实测宽度 + `--spacing-1 (4px)` + `12px` 常规字体 `ms` 单位实测宽度动态计算；中间区域右侧 `ms` 单位（`12px` 常规字重 `400`）固定距右侧 `+` 按钮 `--spacing-2`（`8px`）不随位数变化移动，**左侧从 `−` 按钮右缘至 `ms` 左缘的完整剩余空间作为只读等宽数字区（`12px` 等宽字体，字重 `600`），数字在该区间内严格水平居中**（保持只读不可点击聚焦打字，步长 `100 ms`，范围 `0 ~ 10000 ms`）：

| Stepper 状态 | 外框背景与 `1px` 内描边 | 数字颜色 | `ms` 单位颜色 | 两侧 `−` / `+` 按钮 |
| --- | --- | --- | --- | --- |
| **启用态（`Auto Switch` 开启）** | 背景 `--color-player-cue-stepper-bg`；描边 `--color-player-cue-stepper-border` | `--color-player-cue-control-active` | `--color-player-text-secondary` | Default 透明底 + `--color-player-text-secondary`；Hover `--color-player-control-bg-hover` + `--color-player-text-primary`；Pressed `--color-player-control-bg-pressed` + `--color-player-text-primary`；触及 `0` / `10000` 极值禁用为透明底 + `--color-player-text-tertiary` |
| **禁用态（`Auto Switch` 关闭）** | 背景 `--color-player-cue-stepper-bg-disabled`；描边 `--color-player-cue-stepper-border-disabled` | `--color-player-text-tertiary` | `--color-player-text-tertiary` | 透明底 + `--color-player-text-tertiary`（无 Hover / Pressed） |

3. **无障碍遍历顺序**：台词队列控制栏内 `Tab` 焦点顺序更新为 **`Auto Pause` → `Auto Switch` → 步进器 `−` → 步进器 `+`**（跳过禁用态按钮及只读进度、来源与毫秒文本）。

## 5. 防退步边界

- **既有联动与实时播放规则不变**：与 `Settings -> Play` 实时双向同步、`gap` / `非 gap` 状态即时与延后生效矩阵、队列末尾与全失效静默停住规则、来源快照锁定规则、各保留控件悬停 Tooltip 文案以及操作静默（不触发 `Playback Feedback` 或 `Toast`）均保持不变。
- **周边播控组件不变**：`C-12.2` 进度条右侧时间切换按钮、`Playback Overlay`、`Command Panel` 与 `Settings -> Play` 页面布局外观保持不变；进度条悬停时间胶囊与关键帧缩略图层级继续高于台词队列控制栏；`Player UI` 显示期间指针停留在控制栏圆角矩形内防 3 秒自动隐藏及点击控制栏空白不穿透触发视频播放/暂停的规则不变。

# 验收标准

1. **上下分层主次视觉、对齐与宽度稳定**：
   - 从 Search 搜索结果、Excerpt 摘录集与单条台词 Deep Link 分别进入播放页：左下角控制栏无右上角图钉按钮，呈「上排左侧 `18px` 等大双色队列进度（亮白当前序号 + 灰白 `/总数`）、固定间隔 `20px` 后左起紧跟整行统一灰白的 `来源：+ 图标 + 内容`（简繁中文全角 `：` 保持完整全角字宽不被挤压且后方无额外空格，英文 `Source:` 后保留 `4px` 间距）；下排两个前置小圆勾无框开关 + 右侧一体化暗框 Stepper」的 `72px` 高上下双排结构。
   - 上排队列进度首字符与下方进度条左侧当前时间首字符严格在 `32px` 垂直左对齐；切换个位数至多位数进度（如 `9/396` ↔ `100/396`）或播放超长搜索词/摘录集队列时，控制栏外框宽度始终由下排控件锁死不跳动；先播放未截断的短来源队列、再切换到发生尾部省略的超长来源队列时，悬停 1 秒仍能正常弹出深色完整原文本 Tooltip，未截断来源不弹 Tooltip。
2. **随 `Player UI` 同步显隐**：
   - 在台词队列播放页将指针移出控制栏并静止满 3 秒、移出播放窗口或进入全屏：台词队列控制栏随顶栏、底栏与进度条同步隐藏，移动指针同步唤出；切换到 Library / Recent 视频播放时控制栏隐藏。
3. **小圆勾无框开关、一体化居中 Stepper 与无障碍遍历**：
   - 检查 `自动暂停` 与 `自动切换`：双开时无任何常驻矩形边框或底色块，左侧显示镂空勾实心圆 + 柔和亮白文字；关闭时为空心圆 + 次级灰白文字；悬停与按住时浮现圆角半透明底色并提亮图文；关闭 `自动暂停` 时 `自动切换` 与 Stepper 联动置灰禁用，悬停 1 秒分别弹出对应禁用提示，且与 `Settings -> Play` 实时双向同步。
   - 检查 Stepper：呈无内竖线的 `28px` 高低压暗框与内嵌 `22×22px` 小圆角 `−` / `+` 按钮；点击 `−` / `+` 从 `0 ms` 步进至 `500 ms`、`10000 ms` 时，右侧 `ms` 始终固定距 `+` 按钮 `8px` 不移动，数字始终在 `−` 右缘至 `ms` 左缘之间水平居中、无抖动，点击数字区不聚焦且不可手动输入。
   - 在播放页按 `Tab` 进入控制栏无障碍遍历：光圈按「`自动暂停` → `自动切换` → `−` → `+`」顺序依次落位并自动跳过禁用项与只读文本。
