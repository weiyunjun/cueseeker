# 版本

`main`

# 关联设计

- `docs/human/design/playback/Command Panel.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/Icon Registry.md`

# 需求描述

调整 `Command Panel` 一级界面（`L-09.1 Command Panel Root Layout`）顶部搜索框的默认全选时机，将原 `Copy Current Cue` 替换为在输入框内直接粘贴的 `Paste Current Cue`，并在 `Recent Excerpt Lists` 下方新增 `Return to Workbench` 与 `Exit CueSeeker` 两个选项。本次变更不涉及数据库结构变更。

## 1. 一级界面搜索框的全选时机

在 `Command Panel` 一级界面顶部搜索框中，当框内已有文字时，以下 4 类聚焦或恢复焦点时机统一默认全选框内全部文字（空框正常显示起始光标；超长文本全选时滚动对齐文本起始处且不产生几何偏移），其余普通输入与导航场景维持现状：

| 场景 | 触发动作 | 搜索框焦点与选区表现 |
| --- | --- | --- |
| 打开一级界面 | 在播放页或 `Playback Overlay` 打开 `Command Panel`（含面板处于二级界面或一级非搜索框无障碍焦点时再次按打开面板快捷键回到一级界面） | 自动聚焦并**全选**已有文字 |
| 从二级界面返回一级界面 | 在 `Search Results`、`Recent Videos`、`Recent Excerpt Lists` 点击左上角返回按钮或按 `Esc` / 手柄 `◯` 返回一级界面 | 自动聚焦并**全选**已有文字 |
| 无障碍聚焦搜索框 | 按 `Tab` / `Shift + Tab` / 手柄 `L1` / `R1` 将无障碍光圈移至顶部搜索框整体 | 自动聚焦并**全选**已有文字（保持不变） |
| 退出无障碍回到搜索框 | 在一级界面任意无障碍组件上按 `Esc` / 手柄 `◯` 退出无障碍，或无障碍开启期间鼠标左键点击面板空白内边距 / 外侧半透明遮罩等留页非输入区退出无障碍 | 恢复搜索框普通输入聚焦并**全选**已有文字 |
| 普通输入与现有留页操作（维持现状） | 鼠标左键点进搜索框内部定位光标或拖拽划选、键入/删除字符（含手柄 `▢`）、左右方向键移光标、`Cmd + V` / 手柄 `△` 粘贴系统剪贴板、触发框内右侧 `✕` 清空，以及普通模式下点空白处或按上下方向键切选项 | 维持现有光标与选区规则不变 |

## 2. `Paste Current Cue` 替换 `Copy Current Cue`

1. **展示条件与位置**：原 `Copy Current Cue` 改为 `Paste Current Cue`，展示条件与排序位置不变（仅当前存在可用台词时显示；无搜索词时位于第 1 项，有搜索词时位于 `Search` 下方第 2 项），标题右侧继续单行展示清洗换行后的当前台词预览。
2. **粘贴与光标落点**：
   - 触发该选项（回车、手柄 `✕`、鼠标点击该行，或选中该项时点击右下角 `Paste` 按钮）后，按普通单行输入框粘贴规则将当前台词粘贴到顶部搜索框当前选区或光标位置（换行符转为空格、总长度超出 `512` 字符上限时按单行搜索框既有规则静默截断），**不修改系统剪贴板，也不弹出复制提示 Toast**；
   - 无论粘贴前搜索框是否处于全选状态（全选时替换全部原有文字，非全选时插入或替换当前光标/选区），粘贴完成后均**将光标停在刚粘贴的这段台词之后**（不全选），并在文本超宽时自动滚动使该光标可见；
   - 若在无障碍模式下触发 `Paste Current Cue`（光圈位于该选项或底部右侧 `Paste` 按钮），同步清除无障碍光圈并将普通输入焦点交还顶部搜索框（粘贴时替换全选内容，最终光标同样停在刚粘贴的台词之后、不全选）；
   - 粘贴完成后，一级界面选项列表首项显示或更新为 `Search <当前搜索词>`，且选项列表 `Select` 统一归位至第 1 项 `Search`。

## 3. 一级界面新增 `Return to Workbench` 与 `Exit CueSeeker` 及图标更新

1. **一级界面完整选项顺序、图标、多语言文案与底栏动作**：在 `Recent Excerpt Lists` 下方紧挨新增 `Return to Workbench` 与 `Exit CueSeeker` 两项，均采用与上方选项一致的常规 `C-04.3 Action Menu Item` 高度、间距与中性配色（不加分割线、不使用危险红色）。完整选项表如下：

| 顺序 | 英文文案 | 简体中文 | 繁体中文 | 显示条件 | 左侧图标（`18px` Regular） | 选中时底栏右侧动作 | 触发行为 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | `Search` + 搜索词 | `搜索` + 搜索词 | `搜尋` + 搜索词 | 搜索框非空白时显示（右侧显示精确结果数） | `magnifying-glass` | `Close` (`Esc`)、`Open` (`Return`) | 进入 `Search Results` 二级界面并执行搜索 |
| 2 | `Paste Current Cue` | `粘贴当前台词` | `貼上目前台詞` | 存在可用当前台词时显示（右侧预览当前台词） | `clipboard` | `Close` (`Esc`)、`Paste` (`Return`)（简 `粘贴` / 繁 `貼上`） | 将当前台词粘贴进顶部搜索框，面板保持打开 |
| 3 | `Recent Videos` | `最近视频` | `最近影片` | 常驻显示 | `video` | `Close` (`Esc`)、`Open` (`Return`) | 进入 `Recent Videos` 二级界面 |
| 4 | `Recent Excerpt Lists` | `最近摘录` | `最近摘錄` | 常驻显示 | `bookmark-simple` | `Close` (`Esc`)、`Open` (`Return`) | 进入 `Recent Excerpt Lists` 二级界面 |
| 5 | `Return to Workbench` | `返回工作台` | `返回工作台` | 常驻显示 | `arrow-u-up-left` | `Close` (`Esc`)、`Open` (`Return`) | 关闭 `Command Panel` 与播放页（含下层已打开的 `Playback Overlay`），保存播放记录并回到工作台原停留页面（保持窗口当前全屏/非全屏状态） |
| 6 | `Exit CueSeeker` | `退出字幕求索` | `結束字幕求索` | 常驻显示 | `power` | `Close` (`Esc`)、`Open` (`Return`) | 执行与系统菜单退出应用一致的退出流程（保存播放记录并退出整个应用） |

2. **图标与废弃词条清理**：按图标名录制作规格（`256×256` 画布、中心线圆头圆角描边、母版线宽 `16` 并随显示尺寸映射线宽）新增 `clipboard`、`arrow-u-up-left`、`power` 三个 `Regular` 图标；移除三语资源中不再使用的 `Copy Current Cue` 及专用底部 `Copy` 词条。

## 4. 防退步边界

1. 工作台搜索框（`Search`、`Library`、`Excerpt`）自动聚焦、点击 `✕` 清空或从 `✕` 退出无障碍时的末尾光标（不全选）规则保持不变。
2. `Command Panel` 一级界面下 `Cmd + V` 与手柄 `△` 从系统剪贴板粘贴、手柄 `▢` 退格删除、二级界面所有交互与快捷键、以及表格/播放浮层中其余复制台词功能与对应图标保持不变。

# 验收标准

1. **一级界面搜索框 4 类全选时机与输入态验证**：
   - 先在工作台 `Search` 输入任意搜索词后打开视频播放：
     1. 按 `K` 打开 `Command Panel`，确认顶部搜索框自动聚焦且原有搜索词处于**全选**状态，直接打字即整词替换；
     2. 回车进入 `Search Results`（或进入 `Recent Videos` / `Recent Excerpt Lists`），再点击左上角返回按钮或按 `Esc` / 手柄 `◯` 回到一级界面，确认搜索框再次**全选**；
     3. 用鼠标点击搜索框文字中间使光标落在词中（取消全选），按 `Tab` 进入无障碍聚焦搜索框确认变为**全选**；再按 `Tab` 移到下方任意选项或按钮后按 `Esc`（或手柄 `◯`，或鼠标左键点击面板空白内边距/外侧遮罩）退出无障碍，确认无障碍光圈消失且搜索框恢复聚焦并**全选**；
     4. 普通模式下用鼠标左键点进搜索框中间移动光标，再按上下方向键切换下方选项或点击面板空白处，确认光标保持在原位不被重置为全选。
2. **`Paste Current Cue` 粘贴与无障碍交还焦点验证**：
   - 播放有台词的视频并打开 `Command Panel`：
     1. 确认存在当前台词时显示 `Paste Current Cue`（简 `粘贴当前台词` / 繁 `貼上目前台詞`），左侧为剪贴板图标 `clipboard`，选中该项时右下角按钮显示 `Paste`（简 `粘贴` / 繁 `貼上`）+ `Return`；系统剪贴板预先复制一段其他文本；
     2. 在搜索框全选状态下触发 `Paste Current Cue`，确认框内文字被替换为单行当前台词、光标停在刚粘贴台词末尾（未全选）、首项变为选中态 `Search <当前台词>`，且不弹 Toast、系统剪贴板原有文本未被覆盖；
     3. 在搜索框内手动输入 `A B` 并将光标置于 `A ` 与 `B` 之间，再点击 `Paste Current Cue`，确认当前台词插入在 `A ` 之后、`B` 之前，且光标紧贴在刚粘贴台词之后（`B` 之前）；
     4. 按 `Tab` 将无障碍光圈移至 `Paste Current Cue`（或右下角 `Paste` 按钮）后按回车 / 空格 / 手柄 `✕`，确认无障碍光圈清除、输入焦点回到搜索框且光标停在刚粘贴台词末尾（不全选）。
3. **`Return to Workbench` 与 `Exit CueSeeker` 验证**：
   - 打开 `Command Panel` 一级界面（分别测试直接从播放页打开，以及先打开 `Playback Overlay` 再打开 `Command Panel`）：
     1. 确认 `Recent Excerpt Lists` 下方依次为 `Return to Workbench`（图标 `arrow-u-up-left`）与 `Exit CueSeeker`（图标 `power`），选中任一项时右下角按钮均为 `Close` (`Esc`) 与 `Open` (`Return`)，切换英 / 简 / 繁三语时文案实时匹配；
     2. 触发 `Return to Workbench`，确认面板与播放页（含 `Playback Overlay`）一并关闭并回到工作台来源页面（全屏下保持窗口全屏）；
     3. 播放视频推进一段进度后打开 `Command Panel` 触发 `Exit CueSeeker`，确认应用正常退出，重新启动后刚才的播放进度已保存。
