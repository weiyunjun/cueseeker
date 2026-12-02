# 版本

`main`

# 关联设计

- `docs/human/design/playback/Playback Core.md`
- `docs/human/design/playback/Playback Edge Cases.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/Icon Registry.md`
- `docs/human/design/ui/Tooltip Usage Registry.md`

# 需求描述

优化台词队列播放（Search 与 Excerpt 来源）中「自动暂停」「自动切换」与「自动切换间隔」的实时生效规则，引入显式的 `gap` / `非 gap` 状态划分；同时将播放页左下角台词队列控制栏（`C-12.7 Player Cue Queue Control Bar`）升级为「左侧放大队列进度独占两排全高 + 右侧上排来源信息与固定显示图钉按钮、下排开关与步进器」的布局，支持在 `Player UI` 隐藏期间固定保持控制栏显示。

## 1. 自动暂停、自动切换与间隔时间的新生效规则（播放控制栏与设置页双向统一）

以下规则对播放页台词队列控制栏与 `Settings -> Play` 两处操作实时双向同步且完全一致，取代原先「修改后需切到下一条台词才生效」的旧规则：

1. **前置状态定义**：
   - **`gap` 状态**：`Auto Pause` 与 `Auto Switch` 均处于开启状态时，当前台词自然播放到句尾自动暂停时间戳触发 `Auto Pause` 后（且当前队列存在可切换的下一条有效台词、未打开 `Playback Overlay` 或 `Command Panel`），直至自动切换行为实际发生前的这段等待状态。进入 `gap` 状态时锁定本轮使用的间隔时长。
   - **`非 gap` 状态**：除 `gap` 状态之外的所有时刻（包括播放中、手动暂停、未开启 `Auto Switch` 时的句尾暂停、队列末尾或无可用项时的静默暂停，以及被打断退出等待后的状态）。
   - **`0ms` 间隔的状态处理**：当自动切换间隔设为 `0ms` 时，采用**逻辑瞬态**处理——状态机仍完整经历「`非 gap` → 进入 `gap` 状态 → 下一调度周期立即执行自动切换 → 退出回 `非 gap` 状态」，不人为额外增加 `1ms` 延迟，并保留同等的取消与状态校验语义。
2. **各操作在不同状态下的行为矩阵**：

| 用户操作（控制栏或 `Settings -> Play`） | 处于 `非 gap` 状态 | 处于 `gap` 状态 |
| --- | --- | --- |
| **开启 `Auto Pause`** | **立即生效**：播放位置位于当前台词自动暂停时间戳之前时，自然播放到达该时间戳且不处于暂停状态时必须触发自动暂停；若当前播放位置已到达或越过该时间戳则不立刻暂停，重播或拖动回到该时间戳之前再自然播到即触发自动暂停 | （本状态中已开启） |
| **关闭 `Auto Pause`**（连带自动关闭并禁用 `Auto Switch` 与步进器） | **立即生效**：当前台词之后经过句尾时间戳不再自动暂停 | **立即生效**：连带触发关闭 `Auto Switch`，立即阻止切换下一条、清空已走过的间隔时间并切换回 `非 gap` 状态（画面停留在当前句尾暂停） |
| **开启 `Auto Switch`** | **立即生效**：当前台词后续触发 `Auto Pause` 时即按当前间隔进入 `gap` 状态并自动切换；若当前已因先前自动暂停停在句尾（处于 `非 gap` 状态），**不**立刻补切下一条 | （本状态中已开启） |
| **关闭 `Auto Switch`** | **立即生效**：当前台词后续触发 `Auto Pause` 后不切换下一条 | **立即生效**：不切换下一条、清空已走过的间隔时间并立即切换回 `非 gap` 状态（画面停留在当前句尾暂停） |
| **修改自动切换间隔时间** | **立即生效**：当前台词下次进入 `gap` 状态时采用新间隔 | **延后生效**：本轮正在进行的等待仍按进入本轮 `gap` 状态时锁定的旧间隔走完；退出本次 `gap` 状态后（自动切至下一条，或因关闭开关/手动操作退回 `非 gap` 后）新间隔开始生效 |

## 2. 设计变量（Tokens）与图标名录变更

播放器播控表面保持固定深色中性值不变（颜色 Tokens 无增删改）：

1. **修改既有 Tokens**：
   - `--height-player-cue-control-bar`：由 `40px` 改为两倍 `--height-player-cue-control` + `--gap-player-cue-control-bar-row` + 两倍 `--padding-player-cue-control-bar`（**`78px`**）。
   - `--padding-player-cue-control-bar`：`6px` → **`8px`**。
   - `--padding-player-cue-progress-leading`：`6px` → **`4px`**（配合左距 `--spacing-5: 20px` 与容器内边距 `8px`，使队列进度首字符继续严格落在 `32px` 处与下方进度条左侧当前时间左对齐）。
2. **新增 Tokens**：
   - `--font-size-player-cue-progress`：**`18px`**（左侧队列进度数字字号）。
   - `--gap-player-cue-control-bar-row`：**`6px`**（右侧上下两排间距）。
   - `--size-player-cue-pin-icon`：**`16px`**（右上角固定按钮图钉图标尺寸，线宽 `1.20px`）。
   - `--size-player-cue-source-icon`：**`14px`**（来源行类别图标尺寸，线宽 `1.15px`）。
3. **复用既有 Tokens 与图标名录补充**：
   - 左右列间距复用 `--spacing-4`（`16px`），第二排控件间距复用 `--spacing-3`（`12px`），第一排来源区与图钉按钮间距复用 `--spacing-2`（`8px`），来源图标与内容间距复用 `--spacing-1`（`4px`）；来源文字字号复用 `--font-size-caption`（`12px`，字重 `500`）。
   - 图标名录新增 1 组图钉图标 `push-pin`（未固定态为描边 `Regular`，已固定态为实心 `Fill`，尺寸 `16px`）；来源行复用已有的 `magnifying-glass`（搜索结果）、`bookmark-simple`（摘录集）与 `link-simple`（Deep Link）描边图标（尺寸 `14px`）。

## 3. 台词队列控制栏重构：左全高大数字、来源展示与固定显示（`L-07.2` / `C-12.7`）

1. **左全高 + 右双排结构（无垂直分隔线）**：
   - 容器保持圆角 `--radius-player-cue-control-bar`（`10px`）、背景 `--color-player-menu-bg`、四周内边距 `8px`、总高 `78px`、距窗口左边缘 `--spacing-5`（`20px`）、底边位于进度条热区上方 `--spacing-1`（`4px`）。
   - **左侧列（独占两排全高，无竖向分隔线）**：垂直居中展示只读等宽队列进度（如 `1/396`、`1/1`、`-/80`、`-/0`），左额外内边距 `4px`；分子与 `/` 及分母**整体统一放大至 `18px`**（字重 `600`，分子 `--color-player-text-primary`，`/` 与分母 `--color-player-text-secondary`）。左侧与右侧列间距 `16px`。
   - **右侧列（两排，排间距 `6px`）**：
     - **第一排（高 `28px`，宽度严格贴合第二排控件总宽，不被长来源撑宽）**：左侧为只读来源信息，右侧（即整个控制栏右上角）为固定显示纯图标按钮，两者间距 `8px`。
     - **第二排（高 `28px`）**：从左到右保持 `Auto Pause` 胶囊 → `Auto Switch` 胶囊 → 间隔时间步进器（间距 `12px`）不变。
2. **右侧第一排「来源」展示与通用截断 Tooltip**：
   - 格式固定为 **`<来源标签>` + `<14px 类别图标>` + `<单行来源内容>`**（标签与图标使用 `--color-player-text-secondary`，来源内容使用 `--color-player-text-primary`，均为只读、不可点击选词或聚焦）：
     - 标签文案：英文 `Source:`（后接 `4px` 间距）、简体中文 `来源：`、繁体中文 `來源：`。
     - 三类来源规则（数据随本次台词队列创建时快照锁定，不被后续未发起播放的命令面板输入或后台删除列表篡改）：
       - **搜索结果**（含工作台搜索、命令面板搜索结果及自动播放的搜索链接）：`magnifying-glass` 图标 + 启动本队列时的搜索词。
       - **摘录集**：`bookmark-simple` 图标 + 启动本队列时的摘录集名称。
       - **Deep Link**（单条台词外部链接，`1/1` 队列）：`link-simple` 图标 + `Deep Link`。
   - **单行尾部省略与悬停补全**：来源内容超出右侧第一排可用宽度时单行尾部省略（`…`）；遵循全应用通用截断 Tooltip 规则——**仅在实际发生截断时**，鼠标悬停 1 秒后以播放页深色 Tooltip 展示完整的来源内容原文本（未截断时不弹出 Tooltip）。
3. **右上角固定显示纯图标按钮（图钉）与显隐解耦**：
   - **外观与状态**（归属按下态白名单与选中态白名单，无外边框，尺寸 `28×28px`，圆角 `6px`）：
     - 未固定（Off）：`push-pin` 描边图标；Default 透明底 + `--color-player-text-secondary`；Hover `--color-player-control-bg-hover` + `--color-player-text-primary`；Pressed `--color-player-control-bg-pressed` + `--color-player-text-primary`。
     - 已固定（On）：`push-pin` 实心图标 + `--color-player-text-primary`；Selected `--color-player-cue-toggle-selected-bg`；Selected + Hover `--color-player-cue-toggle-selected-bg-hover`；Selected + Pressed `--color-player-cue-toggle-selected-bg-pressed`。
   - **悬停提示（1 秒延迟，三语）**：
     - 未固定：英文 `Keep Cue Queue Control Bar Visible` / 简中 `固定显示台词队列控制栏` / 繁中 `固定顯示台詞隊列控制欄`。
     - 已固定：英文 `Unpin Cue Queue Control Bar` / 简中 `取消固定台词队列控制栏` / 繁中 `取消固定台詞隊列控制欄`。
   - **持久化与作用域**：固定开关跨播放会话与应用重启持久化保存，仅在播放页台词队列控制栏操作，**不在 `Settings -> Play` 中新增设置项**。
   - **固定开启后的显隐与交互规则**：
     - 仅在台词队列播放（Search / Excerpt 来源）生效；视频列表播放（Library / Recent 来源）依然隐藏控制栏。
     - 当 `Player UI` 因 3 秒静止、指针移出播放窗口或进入全屏而隐藏时，顶栏、底栏、进度条、红绿灯与已打开的播控菜单照常隐藏，**已固定的台词队列控制栏原地保持显示（不上下位移）且正常响应交互**；点击控制栏圆角矩形内任意位置（含进度数字、来源与留白）均不穿透触发视频单击播放/暂停。
     - 打开 `Playback Overlay` 或 `Command Panel` 时，上层浮层正常覆盖整个播放页（包含已固定的台词队列控制栏），控制栏不浮于浮层之上。
   - **无障碍遍历顺序**：台词队列控制栏内 `Tab` 遍历顺序更新为 **固定显示图钉按钮 → `Auto Pause` → `Auto Switch` → 步进器 `-` → 步进器 `+`**（跳过禁用态按钮及只读队列进度、来源文案与毫秒数字）。

## 4. 防退步边界

- **不修改 `Playback Overlay` 与 `Command Panel` 底栏**：本次仅改造播放页左下角台词队列控制栏（`C-12.7`），不改动任何浮层或命令面板的底栏结构与文案。
- **既有打断与末尾静默规则不变**：在 `gap` 状态中手动继续播放、拖动进度条/快进快退、重播当前台词（Repeat）、打开 `Playback Overlay` / `Command Panel`、手动切上/下一条均照常取消本次自动切换并退回 `非 gap` 状态；队列末尾（如 `396/396`、`1/1`）或全队列失效（`-/0`）触发自动暂停后仍静默停住、不进入 `gap` 状态且不弹边界提示；手动点上/下一条仍照常弹导航与边界提示。
- **进度条预览层级不变**：悬停播放进度条弹出的时间胶囊与关键帧缩略图预览仍位于台词队列控制栏层级之上。
- **操作静默原则不变**：点击图钉、开关或步进按钮均不弹出 `Playback Feedback` 或 `Toast`。

# 验收标准

1. **自动暂停、自动切换与间隔时间实时规则（含设置页双向同步）**：
   - 关闭 `Auto Pause` 进入台词队列播放，在当前台词尚未播到句尾前点击控制栏（或 `Settings -> Play`）开启 `Auto Pause`：到达本句尾时间戳时立即触发自动暂停；反之开启状态下在到达句尾前关闭 `Auto Pause`，经过句尾时不暂停、顺畅继续播放。若当前已播过本句尾再开启 `Auto Pause`，不立刻暂停，按重播或拖回句尾前再播到句尾时照常自动暂停。
   - 将间隔时间设为 `3000ms`、开启 `Auto Pause` 与 `Auto Switch`，等待当前台词播完进入 `gap` 状态：
     - 在倒计时中途点击关闭 `Auto Switch`（或关闭 `Auto Pause`）：画面保持停在句尾，等待超过 `3` 秒仍不会切到下一条；此时直接停在句尾再重新点开 `Auto Switch`，不会立刻补切下一条，按重播再次播完本句后才按开启态自动切换。
     - 再次进入 `gap` 状态（`3000ms`），中途将间隔改为 `500ms`：本轮仍完整走完约 `3` 秒才切到下一条，切到下一条台词播完后改按 `500ms` 切换。
     - 在非 `gap` 状态（播放中未到句尾）开启 `Auto Switch` 或修改间隔时间：当前台词播到句尾时立即按最新开关和最新间隔生效。
   - 将间隔时间设为 `0ms` 且两者开启：单句播到句尾后无缝切至下一条；播至队列最后一条或 `1/1` 单条 Deep Link 时自动暂停后静默停住。
   - 在 `Settings -> Play` 中执行上述全部开关与间隔调整，表现与播放页控制栏完全一致且实时双向同步。
2. **台词队列控制栏左大右双排布局与来源展示**：
   - 分别从搜索结果（长搜索词与短搜索词）、摘录集（长列表名与短列表名）和单条台词 Deep Link 进入播放页：控制栏呈「左侧 `18px` 大号队列进度独占两排全高 + 右侧上排 `来源：` + 对应图标 + 单行来源 + 右上角图钉按钮、下排两胶囊与步进器」结构，左右之间 `16px` 纯留白无竖线，右侧排间距 `6px`，左侧数字首字符与下方进度条左侧当前时间在 `32px` 处严格左对齐。
   - 切换超长搜索词/摘录集名时，控制栏不被横向撑宽，来源单行尾部省略，鼠标悬停 1 秒弹出深色 Tooltip 显示完整原文本；短词/短名/`Deep Link` 未截断时悬停不弹 Tooltip；中途打开命令面板输入新词但不播放后关闭，控制栏来源仍保持原队列搜索词不变。
3. **固定显示图钉按钮与无障碍验证**：
   - 未固定时为灰白描边图钉，悬停 1 秒显示固定提示；点击开启后切换为亮白实心图钉 + 浅灰选中底，悬停 1 秒显示取消固定提示；退出播放页重进或重启应用后保持上次固定状态，且 `Settings -> Play` 中不新增该设置行。
   - 开启固定后，将鼠标静止 3 秒触发自动隐藏、将鼠标移出播放窗口或进入全屏：顶栏、进度条、底栏和红绿灯均隐藏，台词队列控制栏原地保持显示不跳动，点击控制栏内留白/数字/来源不触发视频播放/暂停，点击内部按钮正常生效；打开 `Playback Overlay` 或 `Command Panel` 时浮层正常覆盖控制栏；切到 Library / Recent 视频播放时控制栏隐藏。
   - 在播放页按 `Tab` 进入无障碍遍历：焦点按「图钉按钮 → `Auto Pause` → `Auto Switch` → `-` → `+`」顺序依次落位并跳过禁用项与只读文本。
