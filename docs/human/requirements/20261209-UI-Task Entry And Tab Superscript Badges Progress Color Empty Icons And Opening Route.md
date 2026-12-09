# 版本

`main`

# 关联设计

- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/Empty State Icon Registry.md`
- `docs/human/design/workbench/Library and File.md`

# 需求描述

将顶栏任务入口（`C-03.2 Task Entry`）与任务面板（`L-06.9 Task Panel Layout`）顶部标签的未查看数字胶囊统一改为紧凑的右上角上标形态，统一顶栏任务运行进度条与任务图标的颜色，将任务面板三个标签的空状态图标统一为无边框双色调实心底画风，并简化打开任务面板时的默认标签落位规则以保留 `Incomplete` 未查看数字胶囊提示。本次变更不涉及数据库结构变更。

## 1. 新增设计变量（Core Tokens）

在 `UI Tokens.md` 中新增以下 7 项右上角上标数字胶囊变量；既有 `--font-size-task-count-badge`（`13px`）、`--size-task-count-badge-compact`（`18px`）、`--padding-task-count-badge-compact-x`（`6px`）及 `--color-spinner-indicator` 数值保持不变（继续供 `Filter` 按钮、`Filter` 弹窗分组标题与 `Spinner` 使用）：

| 变量名 | 数值 | 用途 |
| --- | --- | --- |
| `--font-size-task-count-badge-superscript` | `10px` | 顶栏任务入口与任务面板标签右上角数字胶囊字号 |
| `--size-task-count-badge-superscript` | `14px` | 右上角数字胶囊高度（1 位数为 `14 × 14px` 正圆，2 位数及以上为高 `14px` 两端正半圆胶囊） |
| `--padding-task-count-badge-superscript-x` | `4px` | 右上角数字胶囊在 2 位数及以上时的左右内边距（1 位数为 `0px`） |
| `--gap-task-entry-badge-x` | `1px` | 顶栏任务图标方框可见墨迹右外沿至右上角数字胶囊左沿的水平净距 |
| `--inset-task-entry-badge-top` | `2px` | 顶栏任务按钮顶边至右上角数字胶囊顶边的垂直内边距 |
| `--gap-tab-badge-superscript-x` | `2px` | 任务面板标签文字右缘至右上角数字胶囊左沿的水平间距 |
| `--offset-tab-badge-superscript-y` | `-5px` | 任务面板标签右上角数字胶囊顶边相对标签文字行框顶边向上抬升的偏移量 |

## 2. 顶栏任务入口：同色运行进度条与右上角外侧数字胶囊（`C-03.2` / `C-08.3`）

适用于工作台顶栏（`L-01.2`）、播放页顶栏（`L-07.1`）与 `Playback Overlay` 顶栏（`L-08.2`）：

1. **静态图标与运行进度条颜色统一**：
   - 任务图标保持原 `task-list`（`--size-control-icon`: `21px`，圆角正方形外框与 3 条横线）不变。
   - 存在正在运行的任务时，图标正下方运行进度条（`19 × 4.5px`）的外框与填充颜色统一改为跟随所属任务按钮当前态的图标颜色：在工作台顶栏与 `Playback Overlay` 顶栏上使用 `--color-text-secondary`（禁用态为 `--color-text-disabled`），在播放页顶栏上使用 `--color-player-text-primary`（禁用态为 `--color-player-text-tertiary`），不再使用 `--color-spinner-indicator`。
2. **右上角上标数字胶囊定位与顶栏边界约束**：
   - 未查看的 `Completed` 与 `Incomplete` 任务总数大于 `0` 时，数字胶囊采用上标规格（高 `--size-task-count-badge-superscript` `14px`，字号 `--font-size-task-count-badge-superscript` `10px`，字重 `--font-weight-task-count-badge` `600`，1 位数内边距 `0`、2 位数及以上左右内边距 `--padding-task-count-badge-superscript-x` `4px`；三处顶栏的底色、字色及三态联动规则保持现状，总数为 `0` 时隐藏）。
   - 胶囊左沿位于 `task-list` 方框**可见墨迹右外沿**右侧 `--gap-task-entry-badge-x`（`1px`）处，紧贴方框右上外侧且不压、不裁切任务方框线条；胶囊顶边位于按钮顶边下方 `--inset-task-entry-badge-top`（`2px`）处；显示胶囊时按钮悬停框右侧内边距为 `--spacing-1`（`4px`）。
   - 运行中进度条始终严格水平居中于左侧 `21px` 任务图标正下方，不随右侧胶囊撑宽而右移；在同时存在运行中任务（按钮底边向下延展至 `--height-task-entry-button-running` `35px`）、右上角数字胶囊与键盘/手柄无障碍外圈光圈时，任务图标、胶囊与进度条均零垂直跳动，且全部视觉元素与光圈完整落在 `45px` 顶栏高度内部，绝不超出顶栏上下边界。

## 3. 任务面板：标签右上角数字胶囊、双色调空状态图标与打开落位规则（`L-06.9` / `C-05.5` / `C-09.2`）

1. **标签名称右上角数字胶囊**：
   - 任务面板顶部 `Completed` 与 `Incomplete` 标签存在未查看任务且未处于选中态时，在标签文字右上角展示同款 `14px` 高上标数字胶囊（左沿距标签文字右缘 `--gap-tab-badge-superscript-x` `2px`，顶边相对标签文字行框顶边偏移 `--offset-tab-badge-superscript-y` `-5px`；底色 `--color-badge-neutral-bg`，字色 `--color-text-secondary`）。
   - 上标胶囊仅向右侧扩展水平占位，不撑高标签行垂直布局：胶囊出现或清零消失时，三个标签文字、底部 `24 × 2px` 滑动选中横线（始终严格水平居中于标签单词正下方）、左侧 `Task` 标题与右上角关闭按钮的垂直对齐位置保持绝对静止；窄宽空间不足时仍优先保持右上角数字胶囊完整，仅直接右缘裁切标签文字且不显示省略号或截断提示。
2. **三个标签页空状态图标统一为双色调实心底画风**（`--size-empty-state-icon`: `68px`）：
   - `Current` 空状态图标（`task-check`）：去掉原空心描边方框，改为无外边框实心圆角正方形底板（`--color-card-icon-accent-base`，系统强调色 Alpha `0.32`）+ 居中圆头圆拐角 `✓`（`--color-card-icon-accent-foreground`，`100%` 系统强调色），与「添加文件夹」双色调图标画风对齐。
   - `Completed` 与 `Incomplete` 空状态图标（`task-cross`）：同步去掉原空心描边方框，改为同尺寸比例的无外边框实心圆角正方形底板（`--color-empty-icon-base`，`--color-text-muted` Alpha `0.32`）+ 居中圆头 `✕`（`--color-empty-icon-foreground`，`100%` `--color-text-muted`）。
3. **打开任务面板默认落位规则简化**：
   - 打开任务面板（点击顶栏 `Task Entry` 或按快捷键）时的自动落位规则简化为二分支，各场景表现如下：

| 打开面板时的任务队列状态 | 默认落位标签 | 打开后各标签右上角未查看数字胶囊表现 |
| --- | --- | --- |
| `Current` 存在进行中或排队中任务 | `Current` | `Completed` 与 `Incomplete` 若有未查看任务，各自右上角数字胶囊均保留显示 |
| `Current` 为空，且存在未查看的 `Completed` 与 `Incomplete` 任务 | `Completed` | `Completed` 未查看数当场清零并隐藏胶囊；**`Incomplete` 右上角数字胶囊保留显示**，直至用户主动切入 `Incomplete` 才清零消失 |
| `Current` 为空，仅存在未查看的 `Incomplete` 任务 | `Completed` | 面板停在 `Completed`，右侧 **`Incomplete` 右上角数字胶囊保留显示**，避免一打开即被自动清零忽略 |
| `Current` 为空，且无任何未查看任务（含历史列表全空） | `Completed` | 各标签均无数字胶囊，直接展示 `Completed` 列表或对应双色调空状态 |

## 4. 防退步边界

1. 搜索页与摘录页工具栏 `Filter` 按钮右侧的 `21px` 同行数字胶囊、以及 `Filter` 弹窗内各分组标题右侧的 `18px` 紧凑同行数字胶囊保持既有尺寸、字号与同行垂直居中布局不变。
2. 工作台 `Recent` 顶栏与播放页 `Playback Overlay` 顶栏的居中标签页（无角标）保持既有高度、字重、滑动指示线与垂直居中位置不变。
3. 未查看计数的累加时机、跨重启持久化、面板已打开且正停留在目标标签页时不累加、以及通过点击 / `Q` / `E` / 无障碍操作切换标签页的交互均保持不变。

# 验收标准

1. **顶栏任务入口右上角数字胶囊、同色进度条与 45px 顶栏边界**：
   - 在浅色与深色模式下分别进入工作台、播放页与 `Playback Overlay`，触发 1 条任务结束产生 1 位数未查看计数，以及累计 10 条以上未查看计数，再同时发起一条耗时的文件夹索引或导出任务：确认顶栏任务图标仍为原版圆角方框三条横线，下方实时进度条颜色与任务图标完全同色（不再偏浅）且严格水平居中于任务方框正下方；右上角数字胶囊紧贴任务方框右上外侧而不压断方框边线（1 位数为 `14px` 正圆，2 位数为高 `14px` 胶囊）。
   - 在上述「运行中进度条 + 右上角数字胶囊」同时显示的状态下，依次测试鼠标悬停、按住、点开面板后的 `Open` 态及 `Tab` 无障碍聚焦光圈：确认圆角悬停背景完整包裹图标、右上角胶囊与下方进度条，无任何垂直跳动，且胶囊顶边、按钮底边与外圈焦点光圈均完整留在 `45px` 顶栏分隔线以内。
2. **任务面板标签右上角数字胶囊与双色调空状态图标**：
   - 在任务列表全空（或清空历史记录）状态下打开任务面板，依次查看 `Current`、`Completed` 与 `Incomplete` 三个标签页，并切换不同系统强调色与浅色/深色模式：确认 `Current` 空状态为浅强调色实心圆角方底配深强调色 `✓`（与 `File` 页添加文件夹图标画风一致），`Completed` 与 `Incomplete` 空状态为浅灰实心圆角方底配深灰 `✕`。
   - 观察任务面板顶部存在未查看计数的标签：确认数字胶囊位于标签名称右上角，底部选中短横线严格居中于标签单词正下方；点击切入带胶囊的标签使胶囊清零消失时，三个标签文字与底部横线无任何上下抖动。
   - 打开搜索页或摘录页选择若干筛选条件，确认工具栏 `Filter` 按钮与 `Filter` 弹窗分组标题右侧的数字胶囊仍维持原有同行居中尺寸与外观不变。
3. **简化后的打开面板落位与保留 `Incomplete` 胶囊提醒**：
   - 在无运行中任务时，制造 1 条已完成未查看任务与 1 条未完成（如中途取消或连接失败）未查看任务，确认顶栏任务图标右上角显示 `2`；点击顶栏任务按钮打开面板，确认默认落在 `Completed` 标签页（`Completed` 右上角胶囊已消失，顶栏数字同步变为 `1`），且右侧 `Incomplete` 标签右上角依然醒目保留数字胶囊 `1`；关闭面板再重新打开，确认依然落在 `Completed` 且 `Incomplete` 右上角胶囊 `1` 持续保留，直至主动点击或按 `E` 切入 `Incomplete` 后，该胶囊与顶栏数字才清零消失。
   - 在有任务正在运行时（无论是否同时存在未查看历史任务）打开任务面板，确认默认落在 `Current` 标签页；待所有任务结束且无未查看记录时再次打开面板，确认默认落在 `Completed` 标签页。
