# 版本

`main`

# 关联设计

- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/Empty State Icon Registry.md`
- `docs/human/design/workbench/Library and File.md`

# 需求描述

将顶栏任务入口（`C-03.2 Task Entry`）与任务面板（`L-06.9 Task Panel Layout`）顶部标签的未查看数字胶囊统一改为紧凑的右上角上标形态，将全应用三处标签页（`C-05.5 Tab`）的点击热区与无障碍光圈顶边统一向上延伸至与同排 `32px` 图标按钮顶边齐平，统一顶栏任务运行进度条与任务图标的颜色，将任务面板三个标签的空状态图标统一为无边框双色调实心底画风，并简化打开任务面板时的默认标签落位规则以保留 `Incomplete` 未查看数字胶囊提示。本次变更不涉及数据库结构变更。

## 1. 新增设计变量（Core Tokens）

在 `UI Tokens.md` 中新增以下 6 项右上角上标数字胶囊变量；既有 `--font-size-task-count-badge`（`13px`）、`--size-task-count-badge-compact`（`18px`）、`--padding-task-count-badge-compact-x`（`6px`）及 `--color-spinner-indicator` 数值保持不变（继续供 `Filter` 按钮、`Filter` 弹窗分组标题与 `Spinner` 使用）：

| 变量名 | 数值 | 用途 |
| --- | --- | --- |
| `--font-size-task-count-badge-superscript` | `10px` | 顶栏任务入口与任务面板标签右上角数字胶囊字号 |
| `--size-task-count-badge-superscript` | `14px` | 右上角数字胶囊高度（1 位数为 `14 × 14px` 正圆，2 位数及以上为高 `14px` 两端正半圆胶囊） |
| `--padding-task-count-badge-superscript-x` | `4px` | 右上角数字胶囊在 2 位数及以上时的左右内边距（1 位数为 `0px`） |
| `--inset-task-count-badge-superscript-top` | `2px` | 顶栏任务按钮或任务面板标签点击框顶边至右上角数字胶囊顶边的垂直内边距 |
| `--gap-task-entry-badge-x` | `1px` | 顶栏任务图标方框可见墨迹右外沿至右上角数字胶囊左沿的水平净距 |
| `--gap-tab-badge-superscript-x` | `2px` | 任务面板标签文字右缘至右上角数字胶囊左沿的水平间距 |

## 2. 顶栏任务入口：同色运行进度条与右上角外侧数字胶囊（`C-03.2` / `C-08.3`）

适用于工作台顶栏（`L-01.2`）、播放页顶栏（`L-07.1`）与 `Playback Overlay` 顶栏（`L-08.2`）：

1. **静态图标与运行进度条颜色统一**：
   - 任务图标保持原 `task-list`（`--size-control-icon`: `21px`，圆角正方形外框与 3 条横线）不变。
   - 存在正在运行的任务时，图标正下方运行进度条（`19 × 4.5px`）的外框与填充颜色统一改为跟随所属任务按钮当前态的图标颜色：在工作台顶栏与 `Playback Overlay` 顶栏上使用 `--color-text-secondary`（禁用态为 `--color-text-disabled`），在播放页顶栏上使用 `--color-player-text-primary`（禁用态为 `--color-player-text-tertiary`），不再使用 `--color-spinner-indicator`。
2. **右上角上标数字胶囊定位与顶栏边界约束**：
   - 未查看的 `Completed` 与 `Incomplete` 任务总数大于 `0` 时，数字胶囊采用上标规格（高 `--size-task-count-badge-superscript` `14px`，字号 `--font-size-task-count-badge-superscript` `10px`，字重 `--font-weight-task-count-badge` `600`，1 位数内边距 `0`、2 位数及以上左右内边距 `--padding-task-count-badge-superscript-x` `4px`；三处顶栏的底色、字色及三态联动规则保持现状，总数为 `0` 时隐藏）。
   - 胶囊左沿位于 `task-list` 方框**可见墨迹右外沿**右侧 `--gap-task-entry-badge-x`（`1px`）处，紧贴方框右上外侧且不压、不裁切任务方框线条；胶囊顶边位于按钮顶边下方 `--inset-task-count-badge-superscript-top`（`2px`）处；显示胶囊时按钮悬停框右侧内边距为 `--spacing-1`（`4px`）。
   - 运行中进度条始终严格水平居中于左侧 `21px` 任务图标正下方，不随右侧胶囊撑宽而右移；在同时存在运行中任务（按钮底边向下延展至 `--height-task-entry-button-running` `35px`）、右上角数字胶囊与键盘/手柄无障碍外圈光圈时，任务图标、胶囊与进度条均零垂直跳动，且全部视觉元素与光圈完整落在 `45px` 顶栏高度内部，绝不超出顶栏上下边界。

## 3. 全界面标签点击热区上延与任务面板交互调整（`C-05.5` / `L-06.9` / `C-09.2`）

1. **三处界面标签（`C-05.5 Tab`）点击热区与无障碍光圈统一向上延伸**：
   - 统一适用于工作台 `Recent` 顶栏（`L-01.2`）、`Playback Overlay` 顶栏（`L-08.2`）与 `Task` 任务面板顶栏（`L-06.9`）。
   - **文字与选中横线原位不动**：三处界面的标签文字、底部 `24 × 2px` 滑动选中横线、以及 `Task` 面板左侧标题、右上角关闭按钮和下方列表的现有屏幕垂直位置均保持零偏移。
   - **底边不向下延伸、顶边对齐同排图标按钮**：标签的点击热区与无障碍外圈光圈目标框**底边维持贴齐底部 `2px` 选中横线下沿**（不向下延伸），**顶边统一向上延伸至与同排 `32px`（`--size-icon-button`）图标按钮顶边齐平**（在 `45px` 顶栏中点击框顶边距顶栏上沿均为 `6.5px`，无障碍光圈上沿与同排图标按钮光圈上沿严格共线）。
2. **任务面板标签名称右上角数字胶囊**：
   - 任务面板顶部 `Completed` 与 `Incomplete` 标签存在未查看任务且未处于选中态时，在标签文字右上角展示同款 `14px` 高上标数字胶囊（左沿距标签文字右缘 `--gap-tab-badge-superscript-x` `2px`，顶边距上延后的标签点击框顶边 `--inset-task-count-badge-superscript-top` `2px`；底色 `--color-badge-neutral-bg`，字色 `--color-text-secondary`）。
   - 右上角数字胶囊完整包裹在标签点击热区与无障碍外圈光圈内部（无压线切割，点击胶囊任意可见像素均可切换标签）；胶囊出现或清零消失时，各标签文字、底部滑动选中横线（始终严格水平居中于标签单词正下方）及点击框高度保持绝对静止；窄宽空间不足时仍优先保持右上角数字胶囊完整，仅直接右缘裁切标签文字且不显示省略号或截断提示。
3. **三个标签页空状态图标统一为双色调实心底画风**（`--size-empty-state-icon`: `68px`）：
   - `Current` 空状态图标（`task-check`）：去掉原空心描边方框，改为无外边框实心圆角正方形底板（`--color-card-icon-accent-base`，系统强调色 Alpha `0.32`）+ 居中圆头圆拐角 `✓`（`--color-card-icon-accent-foreground`，`100%` 系统强调色），与「添加文件夹」双色调图标画风对齐。
   - `Completed` 与 `Incomplete` 空状态图标（`task-cross`）：同步去掉原空心描边方框，改为同尺寸比例的无外边框实心圆角正方形底板（`--color-empty-icon-base`，`--color-text-muted` Alpha `0.32`）+ 居中圆头 `✕`（`--color-empty-icon-foreground`，`100%` `--color-text-muted`）。
4. **打开任务面板默认落位规则简化**：
   - 打开任务面板（点击顶栏 `Task Entry` 或按快捷键）时的自动落位规则简化为二分支，各场景表现如下：

| 打开面板时的任务队列状态 | 默认落位标签 | 打开后各标签右上角未查看数字胶囊表现 |
| --- | --- | --- |
| `Current` 存在进行中或排队中任务 | `Current` | `Completed` 与 `Incomplete` 若有未查看任务，各自右上角数字胶囊均保留显示 |
| `Current` 为空，且存在未查看的 `Completed` 与 `Incomplete` 任务 | `Completed` | `Completed` 未查看数当场清零并隐藏胶囊；**`Incomplete` 右上角数字胶囊保留显示**，直至用户主动切入 `Incomplete` 才清零消失 |
| `Current` 为空，仅存在未查看的 `Incomplete` 任务 | `Completed` | 面板停在 `Completed`，右侧 **`Incomplete` 右上角数字胶囊保留显示**，避免一打开即被自动清零忽略 |
| `Current` 为空，且无任何未查看任务（含历史列表全空） | `Completed` | 各标签均无数字胶囊，直接展示 `Completed` 列表或对应双色调空状态 |

## 4. 防退步边界

1. 搜索页与摘录页工具栏 `Filter` 按钮右侧的 `21px` 同行数字胶囊、以及 `Filter` 弹窗内各分组标题右侧的 `18px` 紧凑同行数字胶囊保持既有尺寸、字号与同行垂直居中布局不变。
2. 工作台 `Recent` 顶栏、`Playback Overlay` 顶栏与 `Task` 面板顶栏标签文字的字号、字重、水平居中与避让规则、滑动指示线动效，以及 `Task` 面板左上角标题与右上角关闭按钮的 `24px` 视觉顶距和下方任务列表起始位置均保持不变。
3. 未查看计数的累加时机、跨重启持久化、面板已打开且正停留在目标标签页时不累加、以及通过点击 / `Q` / `E` / 无障碍操作切换标签页的交互均保持不变。

# 验收标准

1. **顶栏任务入口右上角数字胶囊、同色进度条与 45px 顶栏边界**：
   - 在浅色与深色模式下分别进入工作台、播放页与 `Playback Overlay`，触发 1 条任务结束产生 1 位数未查看计数，以及累计 10 条以上未查看计数，再同时发起一条耗时的文件夹索引或导出任务：确认顶栏任务图标仍为原版圆角方框三条横线，下方实时进度条颜色与任务图标完全同色（不再偏浅）且严格水平居中于任务方框正下方；右上角数字胶囊紧贴任务方框右上外侧而不压断方框边线（1 位数为 `14px` 正圆，2 位数为高 `14px` 胶囊）。
   - 在上述「运行中进度条 + 右上角数字胶囊」同时显示的状态下，依次测试鼠标悬停、按住、点开面板后的 `Open` 态及 `Tab` 无障碍聚焦光圈：确认圆角悬停背景完整包裹图标、右上角胶囊与下方进度条，无任何垂直跳动，且胶囊顶边、按钮底边与外圈焦点光圈均完整留在 `45px` 顶栏分隔线以内。
2. **三处界面标签点击热区上延、光圈对齐与任务面板右上角胶囊**：
   - 分别进入工作台 `Recent` 页、播放页 `Playback Overlay` 与 `Task` 任务面板：确认三处标签文字、底部 `2px` 选中短横线、以及 `Task` 面板左侧标题与右上角关闭按钮的屏幕位置均无下移或偏移。
   - 在 `Recent` 页与 `Playback Overlay` 按 `Tab` 遍历顶栏按钮与标签，并用鼠标左键点击标签文字上方的扩展空白区域（距顶栏上沿 `6.5px` 至文字顶边之间）：确认点击可正常切换标签，且标签的无障碍外圈光圈顶边与同排 `Tasks`、`Settings`、前进/后退及返回按钮的光圈顶边严格齐平，光圈底边仍贴齐底部 `2px` 选中短横线下沿（不向下延伸）。
   - 在 `Task` 面板存在未查看计数的 `Completed` 或 `Incomplete` 标签上，按 `Tab` 移入无障碍光圈并用鼠标点击右上角数字胶囊顶部边缘：确认无障碍外圈光圈完整包住标签与右上角数字胶囊且顶部留有与顶栏任务按钮一致的内边距（绝不横切胶囊），点击胶囊任意可见位置均可切换标签并清零胶囊，清零前后标签文字、选中短横线与光圈高度无任何跳动。
3. **双色调空状态图标、筛选胶囊防退步与简化后的打开落位**：
   - 在任务列表为空时依次查看 `Current`、`Completed` 与 `Incomplete` 标签页并切换系统强调色与明暗模式：确认 `Current` 空状态为浅强调色实心圆角方底配深强调色 `✓`，`Completed` 与 `Incomplete` 空状态为浅灰实心圆角方底配深灰 `✕`；打开搜索页或摘录页确认 `Filter` 按钮与 `Filter` 弹窗分组标题右侧的数字胶囊仍维持原有同行尺寸不变。
   - 在无运行中任务且同时有未查看 `Completed` 与 `Incomplete` 任务时打开面板，确认默认落 `Completed` 且右侧 `Incomplete` 右上角胶囊保留显示，关闭重开仍落 `Completed` 并继续保留 `Incomplete` 胶囊，直至主动切入 `Incomplete` 才清零；有运行中任务时打开落 `Current`；全空闲且无未查看记录时打开落 `Completed`。
