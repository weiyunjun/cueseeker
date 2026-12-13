# 版本

`main`

# 关联设计

- `docs/human/design/workbench/Search and Filter.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Text Selection Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`

# 需求描述

修正全应用 `Copy Cue Group Text` 的显隐条件与剪贴板写入内容（无 `Cue Group Text` 时隐藏且不响应快捷键，存在时仅复制 `Cue Group Text` 本身而不混入主字幕）；将工作台批量选择 `Copy Table` 改为按当前表格实际展示内容输出，在开启 `Show Cue Group` 时将每条 `Cue Group Text` 各自另起一行且右侧其余单元格留空；同时将工作台表格行菜单中的 `Copy Cue Group Text` 与 `Copy Deep Link` 互换位置，与播放相关界面的菜单顺序保持一致。

## 1. `Copy Cue Group Text` 显隐、快捷键响应与复制内容

1. **全入口状态与剪贴板行为表**：

| 所在界面与触发入口 | `Show Cue Group` 设置 | 当前条目是否存在 `Cue Group Text` | 菜单显隐与快捷键表现 | 剪贴板写入内容与反馈 |
| --- | --- | --- | --- | --- |
| **工作台 `Search` 与 `Excerpt` 二级详情页表格行菜单**（右键点击行或点击行尾 `...` 按钮，`C-04.1`） | 关闭 | 存在或不存在 | **不显示** `Copy Cue Group Text` | — |
| **工作台 `Search` 与 `Excerpt` 二级详情页表格行菜单**（含 `Excerpt` 已失效行） | 开启 | **不存在**（仅含主字幕） | **不显示** `Copy Cue Group Text` | — |
| **工作台 `Search` 与 `Excerpt` 二级详情页表格行菜单**（含 `Excerpt` 已失效行） | 开启 | **存在**（含至少 `1` 条附加台词组文本） | **显示** `Copy Cue Group Text` | **仅写入 `Cue Group Text`**（不含主字幕文本；存在多条 `Cue Group Text` 时按界面从上到下的显示顺序以单个换行符连接），弹出复制台词组成功轻提示 |
| **`Playback Overlay -> Playlist`（字幕播放列表）与 `Command Panel -> Search Results` 底栏 `More` 菜单及对应快捷键**（默认 `G`，`L-08.3`） | 关闭，或当前条目**不存在** `Cue Group Text` | 任意 / 不存在 | `More` 菜单**不显示** `Copy Cue Group Text`；未开菜单时按该快捷键按未绑定按键处理（交还系统默认无效按键提示音），底栏菜单已打开期间按该快捷键不响应且保持当前菜单打开；在独立 `Settings` 窗口切换 `Show Cue Group` 时，若当前选中条目不存在 `Cue Group Text`，已打开的 `More` 菜单保持不含该项 | — |
| **`Playback Overlay -> Playlist`（字幕播放列表）与 `Command Panel -> Search Results` 底栏 `More` 菜单及对应快捷键**（默认 `G`，`L-08.3`） | 开启 | **存在** | `More` 菜单**显示** `Copy Cue Group Text`（右侧带当前生效快捷键键帽），点击或按快捷键直接触发；`More` 菜单打开期间切换 `Show Cue Group` 保持既有原地插入/移除表现 | **仅写入 `Cue Group Text`**（不含主字幕文本；多条按显示顺序以单个换行符连接），弹出复制台词组成功轻提示 |
| **`Playback Overlay -> Current`**（`L-08.4`） | 任意 | 任意 | 维持既有规则：**固定不显示** `Copy Cue Group Text` 且不响应其快捷键 | — |

## 2. `Copy Table` 按表格实际展示内容逐行输出

1. 工作台 `Search`（表头 `3` 列：`Cues`、`Display Title`、`Time Range`）与 `Excerpt` 二级详情页（表头 `4` 列：`Cues`、`Display Title`、`Time Range`、`Date Added`）在批量选择模式（`Select Mode`）下点击工具栏 `Copy Table` 时，表头行保持不变，表体按当前表格是否展示 `Cue Group Text` 输出对应的行结构（纯文本制表符分隔格式与富文本 HTML 表格结构保持完全一致的行列布局）：

| 当前 `Show Cue Group` 状态与勾选行数据 | `Search` 表体输出行（`3` 列） | `Excerpt` 二级表体输出行（`4` 列） |
| --- | --- | --- |
| **未开启 `Show Cue Group`**，或虽已开启但该勾选行**不存在 `Cue Group Text`** | 输出 `1` 行：`主字幕` \| `Display Title` \| `Time Range` | 输出 `1` 行：`主字幕` \| `Display Title` \| `Time Range` \| `Date Added` |
| **已开启 `Show Cue Group`** 且该勾选行**存在 `N` 条 `Cue Group Text`**（`N >= 1`） | 共输出 `1 + N` 行：<br>1. 第 `1` 行：`主字幕` \| `Display Title` \| `Time Range`<br>2. 第 `2`～`1 + N` 行（按界面从上到下的显示顺序，每条 `Cue Group Text` 各自另起一行）：`该条 Cue Group Text` \| 空单元格 \| 空单元格 | 共输出 `1 + N` 行：<br>1. 第 `1` 行：`主字幕` \| `Display Title` \| `Time Range` \| `Date Added`<br>2. 第 `2`～`1 + N` 行（按界面从上到下的显示顺序，每条 `Cue Group Text` 各自另起一行）：`该条 Cue Group Text` \| 空单元格 \| 空单元格 \| 空单元格 |

2. 单条主字幕或单条 `Cue Group Text` 自身内部若包含多行文本，仍保留在其所属的那 `1` 个 `Cues` 单元格内（按既有单元格内换行规则转义），不拆分为多行表格行；不同 `Cue Group Text` 之间必须各自独立成行。

## 3. 工作台表格行菜单复制分组顺序

1. 工作台 `Search` 与 `Excerpt` 二级详情页的表格行菜单（右键点击行与点击行尾 `...` 按钮共用，`C-04.1`）中，将 `Copy Cue Group Text` 与 `Copy Deep Link` 的位置互换，使复制分组顺序与 `Playback Overlay -> Playlist` 及 `Command Panel -> Search Results` 底栏 `More` 菜单完全一致：
   - **`Search` 表格行菜单**：`Play`、`Reveal in Finder`（仅本地路径显示）、`Save to Excerpt List` → 菜单分割横线 → `Copy Cue Text`、**`Copy Cue Group Text`**（仅满足第 1 节条件时显示）、**`Copy Deep Link`**。
   - **`Excerpt` 二级详情页表格行菜单**：`Play`、`Reveal in Finder`（仅本地路径显示） → 菜单分割横线 → `Copy Cue Text`、**`Copy Cue Group Text`**（仅满足第 1 节条件时显示）、**`Copy Deep Link`** → 菜单分割横线 → `Move to`、`Duplicate to` → 菜单分割横线 → `Remove Cue`。

## 4. 防退步边界

1. `Copy Cue Text`、`Copy Deep Link` 及批量选择工具栏 `Copy Deep Links` 的显隐、禁用状态、不在媒体库拦截与复制格式保持不变；`Export to Anki` 中的 `Cue Group Text` 字段内容与空字段处理规则保持不变。
2. 普通模式下鼠标拖选表格文字按 `Cmd + C`（或系统菜单栏 `Edit -> Copy`）的单元格裁剪与复制格式，以及播放字幕流拖选松手弹出的 `Copy Selected Text` 保持不变。
3. `Playback Overlay -> Playlist` 与 `Command Panel -> Search Results` 底栏 `More` 菜单原有的选项顺序（`Copy Cue Text` → `Copy Cue Group Text` → `Copy Deep Link`）及右侧快捷键键帽展示保持不变。

# 验收标准

1. **工作台表格行菜单顺序、`Copy Cue Group Text` 显隐与复制内容验证**：
   - 在 `Search` 与 `Excerpt` 二级详情页准备同时包含「有 `Cue Group Text`」与「无 `Cue Group Text`」的台词结果（含 `Excerpt` 已失效行）：
     1. 关闭 `Show Cue Group` 时，右键点击或点开行尾 `...` 菜单，确认所有行均不出现 `Copy Cue Group Text`；
     2. 开启 `Show Cue Group` 时，对无 `Cue Group Text` 的行打开行菜单，确认**不出现** `Copy Cue Group Text`；对有 `Cue Group Text` 的行打开行菜单，确认出现 `Copy Cue Group Text` 且位于 `Copy Cue Text` 下方、`Copy Deep Link` 上方；
     3. 点击 `Copy Cue Group Text` 后粘贴到文本编辑器，确认粘贴内容**仅包含 `Cue Group Text`（多条按显示顺序换行排列）、不包含主字幕文本**，且右下角正常弹出复制台词组成功提示。
2. **播放浮层与命令面板 `Copy Cue Group Text` 显隐、动态开关与快捷键验证**：
   - 进入播放页，分别在 `Playback Overlay -> Playlist`（字幕播放列表）与 `Command Panel -> Search Results` 中：
     1. 选中一条无 `Cue Group Text` 的台词并开启 `Show Cue Group`：打开底栏 `More` 菜单确认不出现 `Copy Cue Group Text`；关闭菜单按 `Copy Cue Group Text` 快捷键（默认 `G`）确认不触发复制且发出系统无效按键提示音；保持 `More` 菜单打开并在独立 `Settings` 窗口切换 `Show Cue Group`，确认菜单不会插入该项；
     2. 选中一条含 `Cue Group Text` 的台词并开启 `Show Cue Group`：打开底栏 `More` 菜单确认 `Copy Cue Group Text` 位于 `Copy Cue Text` 与 `Copy Deep Link` 之间，点击该项或直接按快捷键后粘贴，确认仅写入 `Cue Group Text`（不含主字幕）；保持 `More` 菜单打开切换 `Show Cue Group` 时仍原地移除与插入该项。
3. **`Copy Table` 逐行展开与右侧空单元格验证**：
   - 在 `Search` 与 `Excerpt` 二级详情页分别进入批量选择模式，同时勾选「含多条 `Cue Group Text` 的行」与「无 `Cue Group Text` 的行」：
     1. 关闭 `Show Cue Group` 后点击 `Copy Table`，分别粘贴到纯文本编辑器与电子表格应用：确认每条勾选记录仅占 `1` 行，不含 `Cue Group Text`；
     2. 开启 `Show Cue Group` 后点击 `Copy Table`，分别粘贴到纯文本编辑器与电子表格应用：确认含 `Cue Group Text` 的记录第 `1` 行为「主字幕 + `Display Title` + `Time Range`（`Excerpt` 含 `Date Added`）」，紧随其后每条 `Cue Group Text` 按界面显示顺序各占独立 `1` 行且仅填第 `1` 列 `Cues`、右侧其余列均为空单元格；无 `Cue Group Text` 的记录仍仅占 `1` 行；
     3. 退出批量选择模式后，在普通模式下用鼠标跨单元格拖选并按 `Cmd + C`，确认既有划选复制表现无变化。
