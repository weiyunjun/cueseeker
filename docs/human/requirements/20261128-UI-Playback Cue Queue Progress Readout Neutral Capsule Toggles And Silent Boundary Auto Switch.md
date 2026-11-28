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
- `docs/human/design/ui/Toast Usage Registry.md`

# 需求描述

优化播放页台词队列播放（Search 与 Excerpt 来源）的自动切换末尾/失效边界行为，并在左下角台词队列控制栏（`C-12.7 Player Cue Queue Control Bar`）新增队列进度只读展示、调整水平对齐与间距、将「自动暂停」与「自动切换」升级为固定深色中性框线胶囊样式，消除未开启悬停态与已开启态的视觉混淆。

## 1. 自动切换（Auto Switch）末尾与无可用项静默规则

1. **触发前置条件统一**：当单条台词播放到达句尾触发自动暂停（左上角照常展示 `Auto Pause` 播放反馈）且「自动切换」处于开启状态时，仅在**当前存在可切换的下一条有效台词**时才启动自动切换间隔倒计时并执行切换：
   - **队列末尾静默停住**：若当前台词已是队列最后一条（含单条台词外部链接唤起播放的 `1/1` 场景，或后台索引/移除文件夹任务完成后后续失效项被剔除使当前台词成为最后一条），自动暂停后直接静默保持暂停，**不再启动间隔倒计时尝试切换下一条，也不再弹出 `Already at Last Result` / `Already at Last Excerpt` 播放反馈**。
   - **全队列无可用项静默停住**：若后台索引/移除文件夹任务在播放期间完成，导致当前台词及队列内剩余条目全部离开媒体库（有效项数量为 `0`），当前台词到达句尾自动暂停后同样直接静默保持暂停，**不再弹出 `No Available Results` / `No Available Excerpts` 播放反馈**。
   - **仍有有效项时保持既有跳转**：若当前台词因后台任务离开媒体库，但队列中仍存在至少 `1` 条有效台词，自动切换仍按既有规则在间隔结束后跳转至队列第 `1` 条有效台词起播。
2. **磁盘文件不预检**：维持切集前不预先扫描本地或远程磁盘文件的既有原则；若下一条有效台词在媒体库中但对应视频文件无法读取，切入该条后按既有文件缺失规则黑屏停止并展示红色报错横幅，因未产生句尾自动暂停而自然终止后续自动切换。

## 2. 设计变量（Tokens）变更

播放器播控表面在系统 Light Mode 与 Dark Mode 下固定使用同一套深色中性值，不跟随系统强调色变化：

1. **修改既有变量**：
   - `--height-player-cue-control-bar`：由 `--height-player-cue-control` 与两倍 `--spacing-1` 之和（`36px`）改为 `--height-player-cue-control` 与两倍 `--padding-player-cue-control-bar` 之和（**`40px`**）。
   - `--radius-player-cue-control`：数值保持 **`6px`** 不变，解除对 `--radius-player-cue-control-bar` 减去 `--spacing-1` 的公式绑定（外圆角 `--radius-player-cue-control-bar` 维持 **`10px`** 不变）。
2. **新增变量**：
   - `--padding-player-cue-control-bar`：`6px`
   - `--padding-player-cue-progress-leading`：`6px`
   - `--color-player-cue-toggle-border`：Light `rgba(255,255,255,0.16)`；Dark `rgba(255,255,255,0.16)`
   - `--color-player-cue-toggle-border-hover`：Light `rgba(255,255,255,0.26)`；Dark `rgba(255,255,255,0.26)`
   - `--color-player-cue-toggle-border-disabled`：Light `rgba(255,255,255,0.08)`；Dark `rgba(255,255,255,0.08)`
   - `--color-player-cue-toggle-bg-hover`：Light `rgba(255,255,255,0.10)`；Dark `rgba(255,255,255,0.10)`
   - `--color-player-cue-toggle-bg-pressed`：Light `rgba(255,255,255,0.16)`；Dark `rgba(255,255,255,0.16)`
   - `--color-player-cue-toggle-selected-bg`：Light `rgba(255,255,255,0.18)`；Dark `rgba(255,255,255,0.18)`
   - `--color-player-cue-toggle-selected-bg-hover`：Light `rgba(255,255,255,0.25)`；Dark `rgba(255,255,255,0.25)`
   - `--color-player-cue-toggle-selected-bg-pressed`：Light `rgba(255,255,255,0.32)`；Dark `rgba(255,255,255,0.32)`
   - `--color-player-cue-toggle-selected-border`：Light `rgba(255,255,255,0.74)`；Dark `rgba(255,255,255,0.74)`
   - `--color-player-cue-toggle-selected-border-hover`：Light `rgba(255,255,255,0.88)`；Dark `rgba(255,255,255,0.88)`

## 3. 台词队列控制栏布局、队列进度与胶囊开关规格（`L-07.2` / `C-12.7`）

1. **整体定位、内边距与水平间距**：
   - 控制栏保持水平单行圆角矩形容器（背景 `--color-player-menu-bg`、外圆角 `--radius-player-cue-control-bar: 10px`、高 `--height-player-cue-control-bar: 40px`、四周内边距 `--padding-player-cue-control-bar: 6px`、底边位于进度条热区上方 `--spacing-1: 4px` 处）。
   - 控制栏距窗口左边缘（`Cue Queue Control Bar Leading`）由 `--padding-player-chrome-x`（`24px`）调整为 **`--spacing-5`（`20px`）**。
   - 容器内部从左到右依次排列 **队列进度 → `Auto Pause` 胶囊 → `Auto Switch` 胶囊 → 间隔时间步进器（`Gap Stepper`）**，四项之间统一采用 **`--spacing-3`（`12px`）** 纯间距排布，不设分隔竖线。
2. **首项队列进度（Queue Progress）展示与状态规则**：
   - **视觉与光学对齐**：只读等宽数字排版（字号 `--font-size-player-time: 12px`，字重 `600`，高度 `--height-player-cue-control: 28px`，连续阿拉伯数字无千分位逗号、斜杠两侧无空格）；左侧内边距为 `--padding-player-cue-progress-leading`（`6px`），使首个字符左缘精准落在 `20px + 6px + 6px = 32px`，与下方进度条左侧当前时间数字（`L-07.3` 左边距 `32px`）严格左对齐；右侧无额外内边距。分子颜色为 `--color-player-text-primary`，斜杠 `/` 与分母颜色为 `--color-player-text-secondary`。
   - **交互与无障碍边界**：纯只读展示，不响应点击、无悬停或按下态、不可选中复制、不参与 `Tab` 无障碍焦点遍历；但其所在区域仍属于台词队列控制栏圆角矩形范围，指针停留其上时保持 `Player UI` 不自动隐藏且不穿透触发视频单击播放/暂停。
   - **队列进度取值矩阵**（数据源与 `Playback Overlay -> Playlist` 队列一致）：

| 队列状态场景 | 显示格式 | 示例 |
| --- | --- | --- |
| 当前台词位于有效队列中（Search / Excerpt 常规队列） | `<1-based 当前序号>/<有效队列总条数>` | `15/100` |
| 单条台词外部链接（Deep Link）唤起且该条有效 | `1/1` | `1/1` |
| 当前台词已不在媒体库中（后台任务完成移出库继续播放，或从冻结界面点入失效项），但队列仍有有效项 | `-/有效队列剩余条数` | `-/80` |
| 当前台词已不在媒体库中，且队列有效条数为 `0` | `-/-` | `-/-` |

3. **`Auto Pause` 与 `Auto Switch` 中性框线胶囊状态矩阵**：
   - 胶囊高度 `--height-player-cue-control`（`28px`），水平内边距 `--padding-player-cue-toggle-x`（`10px`），圆角 `--radius-player-cue-control`（`6px`），内描边宽度 `--border-width-control`（`1px`），字号 `--font-size-caption`（`12px`），字重 `600`。同时归属按下态白名单与选中态白名单：

| 胶囊状态 | 背景填充 | `1px` 内边框颜色 | 文字颜色 |
| --- | --- | --- | --- |
| **未开启 · Default** | `Transparent` | `--color-player-cue-toggle-border` | `--color-player-text-secondary` |
| **未开启 · Hover** | `--color-player-cue-toggle-bg-hover` | `--color-player-cue-toggle-border-hover` | `--color-player-text-primary` |
| **未开启 · Pressed** | `--color-player-cue-toggle-bg-pressed` | `--color-player-cue-toggle-border-hover` | `--color-player-text-primary` |
| **已开启 · Selected** | `--color-player-cue-toggle-selected-bg` | `--color-player-cue-toggle-selected-border` | `--color-player-text-primary` |
| **已开启 · Selected + Hover** | `--color-player-cue-toggle-selected-bg-hover` | `--color-player-cue-toggle-selected-border-hover` | `--color-player-text-primary` |
| **已开启 · Selected + Pressed** | `--color-player-cue-toggle-selected-bg-pressed` | `--color-player-cue-toggle-selected-border-hover` | `--color-player-text-primary` |
| **禁用 · Disabled** | `Transparent` | `--color-player-cue-toggle-border-disabled` | `--color-player-text-tertiary` |

## 4. 防退步边界

- **手动导航反馈不变**：用户主动点击底栏「上一条 / 下一条」按钮或按对应快捷键/手柄按键时，在队列首尾边界及无可用项边界仍照常弹出 `Already at First/Last Result`、`Already at First/Last Excerpt`、`No Available Results`、`No Available Excerpts` 播放反馈。
- **既有联动、Tooltip 与无障碍顺序不变**：控制栏仅在台词队列播放显示、视频列表播放（Library / Recent）隐藏的规则不变；与 `Settings -> Play` 实时双向同步及禁用联动规则、各控件悬停 Tooltip 文案、间隔时间步进器（`100ms` 步长、`0 ~ 10000 ms` 范围与自身样式）、以及控制栏内无障碍 `Tab` 遍历顺序（`Auto Pause` → `Auto Switch` → `-` → `+`）保持不变。

# 验收标准

1. **左下角对齐、间距与队列进度显示**：
   - 从 Search 搜索结果或 Excerpt 摘录列表点击第 `15` 条（共 `100` 条）进入播放页：左下角圆角黑底控制栏首项显示 `15/100`，首字符 `1` 与下方进度条左侧当前时间首字符严格垂直左对齐；`15/100`、`自动暂停`、`自动切换`、步进器四项之间呈均匀的 `12px` 间距且无竖线，外框保持 `10px` 圆角与舒适上下留白。
   - 点击底栏上/下一条切集或在 `Playback Overlay -> Playlist` 选句播放时，`xx/yy` 实时同步更新；通过单条台词 Deep Link 打开有效台词时显示 `1/1`；在后台任务延迟条件下使当前播放台词移出媒体库（队列仍有 `80` 条有效项或 `0` 条有效项）时，分别更新为 `-/80` 与 `-/-`。
   - 点击 `15/100` 区域不触发视频播放/暂停切换，按 `Tab` 遍历控制栏时直接从顶栏进入 `自动暂停` 胶囊（跳过 `15/100` 与 `500 ms` 文本），指针停留在 `15/100` 上超过 `3` 秒播控栏保持常驻不隐藏。
2. **中性框线胶囊各状态辨识度与固定深色一致性**：
   - 在系统 Light Mode 与 Dark Mode、以及不同系统强调色下分别进入台词队列播放页：控制栏始终保持统一的中性黑灰白配色，不出现系统强调色。
   - 当 `自动暂停` 开启、`自动切换` 未开启时，将鼠标悬停在未开启的 `自动切换` 胶囊上：胶囊仅浮现浅灰底与微亮暗灰框，与左侧常驻亮白框线 + 中灰底的已开启 `自动暂停` 胶囊一眼区分；按住、松开切换开启/关闭，以及关闭 `自动暂停` 使 `自动切换` 进入暗框暗字禁用态并悬停查看禁用提示，视觉与联动均正常。
3. **自动切换末尾与全失效静默停住**：
   - 开启 `自动暂停` 与 `自动切换`，播放队列最后一条台词（如 `100/100` 或 `1/1`）：台词播完到达句尾时弹出 `自动暂停` 反馈并暂停，等待超过设定的自动切换间隔后画面静默保持暂停，**不再弹出** `已经是最后一条结果 / 摘录` 提示；此时手动点击底栏「下一条」按钮，照常弹出 `已经是最后一条结果 / 摘录` 提示。
   - 在开启 `自动暂停` 与 `自动切换` 播放期间，使队列全部条目离开媒体库（显示 `-/-`）：当前台词播到句尾自动暂停后静默停住，**不再弹出** `没有可用的结果 / 摘录` 提示；若仅当前台词离开媒体库但队列仍有有效项（如 `-/80`），自动暂停并等待间隔后仍照常自动跳转至第 `1` 条有效台词（变为 `1/80`）继续播放。
