# 版本

`main`

# 关联设计

- `docs/human/design/workbench/Search and Filter.md`
- `docs/human/design/workbench/Settings and Localization.md`
- `docs/human/design/playback/Playback Core.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/Icon Registry.md`
- `docs/human/design/ui/Toast Usage Registry.md`
- `docs/human/design/ui/Tooltip Usage Registry.md`

# 需求描述

将全应用深度链接相关的简/繁中文文案统一译为「深度链接 / 深度連結」；将单条深度链接菜单与快捷键项改名为 `Copy Cue Deep Link`，在其正下方新增按 `Show Cue Group` 与台词组存在性动态显隐的 `Copy Cue Group Deep Link`（默认快捷键 `D`），并使工作台表格批量选择 `Copy Deep Links` 在开启 `Show Cue Group` 时连同各勾选有效行的台词组深度链接按顺序一行一个输出。

## 1. 全应用深度链接与复制提示三语文案统一

1. 全应用涉及深度链接的菜单、按钮、快捷键设置、轻提示与报错提示、导出徽章、播放页台词队列控制栏来源展示及关于页简介统一为以下三语文案（切换应用语言时包含已打开界面、菜单与播放页控制栏在内实时刷新；批量选择点击 `Copy Deep Links` 的成功轻提示与按钮名称概念保持一致，固定为 `Deep Links Copied`，移除原按 `1` 条切换单数 `Deep Link Copied` 的分支）：

| 界面位置 | English | 简体中文 | 繁體中文 |
| --- | --- | --- | --- |
| 工作台 `Search` / `Excerpt` 表格行菜单、播放浮层与命令面板底栏 `More` 菜单（含 `Playback Current`）、`Settings -> Shortcuts`（原 `Copy Deep Link`） | `Copy Cue Deep Link` | `复制台词深度链接` | `拷貝台詞深度連結` |
| 工作台 `Search` / `Excerpt` 表格行菜单、播放浮层台词 `Playlist` 与 `Command Panel -> Search Results` 底栏 `More` 菜单、`Settings -> Shortcuts`（新增项） | `Copy Cue Group Deep Link` | `复制台词组深度链接` | `拷貝台詞組深度連結` |
| 工作台 `Search` / `Excerpt` 表格批量选择模式工具栏按钮 | `Copy Deep Links` | `复制深度链接` | `拷貝深度連結` |
| 点击 `Copy Cue Deep Link`（或按对应快捷键）复制成功轻提示 | `Cue Deep Link Copied` | `已复制台词深度链接` | `已拷貝台詞深度連結` |
| 点击 `Copy Cue Group Deep Link`（或按对应快捷键）复制成功轻提示 | `Cue Group Deep Link Copied` | `已复制台词组深度链接` | `已拷貝台詞組深度連結` |
| 点击工作台表格批量工具栏 `Copy Deep Links` 复制成功轻提示 | `Deep Links Copied` | `已复制深度链接` | `已拷貝深度連結` |
| 外部唤起无效 `cueseeker://` 链接时的警告提示 | `Invalid Deep Link` | `无效的深度链接` | `無效的深度連結` |
| `Export to Anki` 弹窗中的字段徽章 | `Deep Link` | `深度链接` | `深度連結` |
| 播放页底栏上方台词队列控制栏来源展示（单条台词链接唤起播放时，含截断悬停提示） | `Deep Link` | `深度链接` | `深度連結` |
| `Settings -> About` 应用简介 | `CueSeeker is a language learning tool centered around subtitle search, excerpt, and queue playback, complemented by practical features such as Anki card export, deep links, and collage.` | `字幕求索是一个以搜索字幕、摘录字幕和队列播放字幕为核心的语言学习工具，兼具导出 Anki 卡片、深度链接、长截图等诸多实用功能。` | `字幕求索是一個以搜尋字幕、摘錄字幕和佇列播放字幕為核心的語言學習工具，兼具匯出 Anki 卡片、深度連結、長截圖等諸多實用功能。` |

## 2. `Copy Cue Deep Link` 改名与新增 `Copy Cue Group Deep Link` 菜单及快捷键

1. **菜单排序与图标**：
   - 工作台 `Search` 与 `Excerpt` 二级详情页表格行菜单（`C-04.1`）、播放浮层 `Playback Overlay -> Playlist`（字幕播放列表）与 `Command Panel -> Search Results` 底栏 `More` 菜单（`L-08.3`）中，复制分组顺序统一为：`Copy Cue Text`（图标 `copy`） → `Copy Cue Group Text`（图标 `copy`，按条件显隐） → `Copy Cue Deep Link`（图标 `link-simple`） → **`Copy Cue Group Deep Link`**（图标 `link-simple`，按条件显隐）。
2. **`Settings -> Shortcuts` 配置与历史键位兼容**：
   - 在 `Playback Overlay & Command Panel` 分组中，原 `Copy Deep Link` 改名为 `Copy Cue Deep Link`（默认键位保持 `X`，升级后保留用户此前已自定义的键位配置，不重置回 `X`）。
   - 在 `Copy Cue Deep Link` 正下方常驻新增 `Copy Cue Group Deep Link`（不随 `Show Cue Group` 开关隐藏），默认键位为 **`D`**，生效界面与 `Copy Cue Group Text` 一致（仅播放浮层字幕 `Playlist` 与 `Command Panel -> Search Results` 参与同界面冲突判定，与仅在纯视频播放页生效的下一条快捷键 `D` 互不冲突）。
3. **全入口显隐、快捷键响应与剪贴板行为表**：

| 所在界面与触发入口 | `Show Cue Group` 设置 | 当前条目是否存在附加台词组 | 条目是否仍在媒体库中 | 菜单显隐与快捷键表现 | 剪贴板写入内容与反馈 |
| --- | --- | --- | --- | --- | --- |
| **工作台 `Search` / `Excerpt` 表格行菜单** | 关闭，或开启但**不存在**附加台词组 | 任意 / 不存在 | 任意 | **不显示** `Copy Cue Group Deep Link` | — |
| **工作台 `Search` / `Excerpt` 表格行菜单** | 开启 | **存在** | **在库中** | 在 `Copy Cue Deep Link` 正下方**显示** `Copy Cue Group Deep Link` | **仅写入附加台词组的深度链接**（不含主台词；每句附加台词使用该句自身文本与独立标识生成 `[台词文本](cueseeker://cue?id=<正整数>)`，多条按界面从上到下显示顺序一行一个以单个换行符连接，仅写入纯文本），弹出 `Cue Group Deep Link Copied` 轻提示 |
| **工作台 `Search` / `Excerpt` 表格行菜单**（含 `Excerpt` 已失效行） | 开启 | **存在** | **已不在库中** | 在 `Copy Cue Deep Link` 正下方**显示** `Copy Cue Group Deep Link`（不置灰） | 不改写剪贴板，拦截并弹出 `Cue Not in Library` 警告提示 |
| **播放浮层字幕 `Playlist` 与 `Command Panel -> Search Results` 底栏 `More` 菜单及快捷键**（默认 `D`） | 关闭，或开启但**不存在**附加台词组 | 任意 / 不存在 | 任意 | `More` 菜单**不显示**该项；未开菜单按快捷键交还系统发出默认无效按键提示音；底栏菜单已打开期间按快捷键不响应且菜单保持打开 | — |
| **播放浮层字幕 `Playlist` 与 `Command Panel -> Search Results` 底栏 `More` 菜单及快捷键**（默认 `D`） | 开启 | **存在** | **在库中** / **已不在库中** | `More` 菜单在 `Copy Cue Deep Link` 正下方**显示**该项（右侧带生效快捷键键帽）；`More` 菜单打开期间切换 `Show Cue Group` 时与 `Copy Cue Group Text` 同步原地插入或移除（高亮停在被移除项时清空，停在保留项时跟随新位置）；字幕流滚动动画进行中按快捷键待停稳后单次判定执行 | 在库中时**仅写入附加台词组的深度链接**（规则同上）并弹出 `Cue Group Deep Link Copied` 轻提示；已不在库中时拦截并弹出 `Cue Not in Library` 警告提示，面板与已展开菜单保持打开 |
| **`Playback Overlay -> Current`**（`L-08.4`） | 任意 | 任意 | 任意 | `More` 菜单显示改名后的 `Copy Cue Deep Link`，**固定不显示** `Copy Cue Group Deep Link` 且不响应其快捷键 | — |

## 3. 工作台表格批量 `Copy Deep Links` 跟随 `Show Cue Group` 开关

1. 在工作台 `Search` 与 `Excerpt` 二级详情页批量选择模式（`Select Mode`）下点击工具栏 `Copy Deep Links` 时：
   - **未勾选任何行（`0` 行）**：保持既有表现，无响应且不弹提示。
   - **勾选行全部已不在媒体库中**：保持既有拦截表现，不改写剪贴板，按勾选行数弹出 `Cue Not in Library` 或 `Cues Not in Library` 警告提示。
   - **存在至少 `1` 条仍在媒体库中的勾选有效行**：跳过已离库行，按表格从上到下展示顺序输出有效行的 Markdown 深度链接（全部链接一行一个，统一以单个换行符连接，不插空行，仅写入纯文本），并固定弹出 `Deep Links Copied` 轻提示：
     - **关闭 `Show Cue Group` 时**：每条有效行仅输出 `1` 行主台词深度链接。
     - **开启 `Show Cue Group` 时**：每条有效行先输出 `1` 行主台词深度链接；若该行存在附加台词组，紧随其后按界面从上到下显示顺序逐行输出该行各句附加台词各自的深度链接。

## 4. 防退步边界

1. 单条深度链接的 Markdown 文本规范化（内部换行折叠为单个空格、特殊字符反斜杠转义、空文本兜底）以及点击任意复制出的主台词或台词组深度链接唤起播放定位到对应单句台词的行为保持不变。
2. `Copy Cue Text`、`Copy Cue Group Text`、`Copy Table`、普通模式表格拖选复制以及播放字幕流划选复制的显隐、快捷键与剪贴板格式保持不变。
3. `Export to Anki` 仅更新弹窗内 `Deep Link` 字段徽章的多语言展示文案，导出的卡片模板字段标识符与单张卡片主台词跳转链接生成逻辑保持不变。

# 验收标准

1. **三语文案与实时语言切换验证**：
   - 在 `Settings -> General` 中依次切换 `English`、`简体中文`、`繁體中文`：检查工作台表格批量工具栏 `Copy Deep Links`、行菜单与播放浮层/命令面板底栏 `More` 菜单中的 `Copy Cue Deep Link` 与 `Copy Cue Group Deep Link`、`Settings -> Shortcuts` 对应动作名、`Export to Anki` 弹窗字段徽章、`Settings -> About` 简介、外部唤起无效链接提示（如打开 `cueseeker://invalid`）以及通过合法单条台词深度链接唤起播放后底栏上方台词队列控制栏的来源文字，确认三语文案与第 1 节表格逐字一致且切换语言实时刷新。
2. **工作台表格行菜单 `Copy Cue Deep Link` 与 `Copy Cue Group Deep Link` 验证**：
   - 在 `Search` 与 `Excerpt` 二级详情页准备同时包含「含多条附加台词组」与「无附加台词组」的条目（含 `Excerpt` 已失效行）：
     1. 关闭 `Show Cue Group` 时打开任意行菜单，确认仅显示 `Copy Cue Deep Link`、不显示 `Copy Cue Group Deep Link`；
     2. 开启 `Show Cue Group` 时，对无附加台词组的行确认不显示 `Copy Cue Group Deep Link`；对有附加台词组的有效行确认 `Copy Cue Group Deep Link` 位于 `Copy Cue Deep Link` 正下方，点击后粘贴确认仅含各句附加台词各自的深度链接（一行一个、不含主台词，点击每条链接均可唤起并精准播放该句附加台词），且右下角弹出对应轻提示；对含附加台词组的 `Excerpt` 已失效行点击 `Copy Cue Group Deep Link`，确认拦截并弹出 `Cue Not in Library` 警告提示。
3. **播放浮层与命令面板菜单动态联动及快捷键 `D` 验证**：
   - 在 `Playback Overlay -> Current` 打开底栏 `More` 菜单，确认显示 `Copy Cue Deep Link`、不显示 `Copy Cue Group Deep Link`，按 `D` 发出系统无效按键提示音；
   - 在播放浮层字幕 `Playlist` 与 `Command Panel -> Search Results` 中选中含附加台词组的条目并开启 `Show Cue Group`：打开底栏 `More` 菜单确认 `Copy Cue Group Deep Link` 位于 `Copy Cue Deep Link` 正下方且右侧带 `D` 键帽，点击菜单项或直接按 `D` 确认仅复制附加台词组深度链接并弹出对应轻提示；保持 `More` 菜单打开并在 `Settings` 窗口关闭再开启 `Show Cue Group`，确认 `Copy Cue Group Text` 与 `Copy Cue Group Deep Link` 同步原地移除与插入；关闭 `Show Cue Group` 或选中无附加台词组的条目时按 `D`，确认不复制并发出系统无效按键提示音；在 `Settings -> Shortcuts` 修改并恢复 `Copy Cue Deep Link` 与 `Copy Cue Group Deep Link` 键位均正常生效。
4. **表格批量 `Copy Deep Links` 开关 `Show Cue Group` 与提示一致性验证**：
   - 在 `Search` 与 `Excerpt` 二级详情页进入批量选择模式：
     1. 仅勾选 `1` 条无附加台词组的有效行，在英文界面下点击 `Copy Deep Links`，确认右下角轻提示固定为复数 `Deep Links Copied`；
     2. 同时勾选「含附加台词组的有效行」与「无附加台词组的有效行」：关闭 `Show Cue Group` 点击 `Copy Deep Links`，粘贴确认仅输出各勾选行的主台词深度链接（一行一个）；开启 `Show Cue Group` 再次点击 `Copy Deep Links`，粘贴确认每条勾选行先输出主台词深度链接、紧随其后按界面顺序一行一个输出该行全部附加台词组的深度链接。
