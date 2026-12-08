# 版本

`main`

# 关联设计

- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`

# 需求描述

统一全应用所有模态对话框（`C-10.1`）与 `Command Panel`（`L-09`）的窗口外边距、顶栏避让约束、最大高度上限与尺寸计算规则；并将独立 `Settings` 窗口（`L-02.1` / `L-02.2`）的顶栏与边栏布局调整至与 Workbench（`L-01.1` / `L-01.2`）一致。本次变更不涉及数据库结构变更。

## 1. Dialog 与 Command Panel 统一窗口外边距、居中定位与顶栏避让

1. **Token 统一调整**：
   - 新增通用最大高度上限：`--max-height-dialog`: `720px`（与 `--height-command-panel-max` 同为 `720px`）。
   - 统一水平窗口外边距：`--margin-dialog-window-x`: `24px`（同 `--spacing-6`），由全部 Dialog 与 `Command Panel` 共用；废止 `Command Panel` 独立的 `--inset-command-panel-viewport`（`40px`）。
   - 统一顶栏下沿安全间距：`--gap-dialog-window-topbar`: `24px`（同 `--spacing-6`）；对称纵向窗口外边距统一等于「顶栏高度（`45px`）+ `--gap-dialog-window-topbar`（`24px`）」= `69px`。
2. **定位与可用区公式（全部 Dialog 与 `Command Panel` 严格共用）**：
   - **定位**：严格在所属窗口内水平与垂直正中居中（不做偏置下移）。
   - **窗口可用上限**：`可用宽 = 窗口宽 - 48px`（主窗口最小宽 `600px` 时为 `552px`），`可用高 = 窗口高 - 138px`（主窗口最小高 `560px` 时为 `422px`，`Settings` 最小高 `420px` 时为 `282px`）。
   - **顶栏禁区范围**：主窗口（工作台、播放页、`Playback Overlay`）与独立 `Settings` 窗口、全屏与非全屏状态统一生效；所有弹窗与 `Command Panel` 静止态顶边均严格位于顶栏下沿至少 `24px` 之外，绝不与顶栏或红绿灯接触。
   - **动效保持**：Dialog 打开/关闭时的 `34px` 淡入滑入动效与减动效退化规则保持不变。

## 2. Dialog 与 Command Panel 宽高分级标准

1. **宽度规则**：Dialog 维持 `360px`（Small）/ `480px`（Medium）/ `600px`（Large）/ `720px`（X-Large）四档，`Command Panel` 设定宽为 `720px`；实际显示宽度统一取 `min(设定宽, 窗口宽 - 48px)`。由此在任意窗口宽度下，`Filter` 与 `Command Panel` 保持完全同宽。
2. **高度两类模式**：
   - **固定高度类**：高度不随内容变化，仅随窗口高度收缩，公式为 `min(设定高, 窗口高 - 138px)`；内容不足时下方留白或空状态居中，超出时头尾固定、中间垂直滚动（含 `Command Panel` 一级首页同时出现全部 6 个选项且窗口高度不足时，顶部搜索框与底栏固定、中间选项列表垂直滚动并跟随键盘上下切换及无障碍焦点自动滚入可视区）。
   - **随内容高度类**：高度随内容自然贴合，并统一受 `720px` 与窗口可用高度双重封顶，公式为 `min(内容自然高度, 720px, 窗口高 - 138px)`；内容超出上限时头尾固定、中间垂直滚动（含为此前无滚动的静态表单弹窗补齐超高滚动兜底）。
3. **全量 12 个界面尺寸对照表**：

| 界面 | 设定宽 | 高度模式 | 设定高 / 上限 |
| --- | --- | --- | --- |
| `Task`（`L-06.9`） | `720px` | 固定高度 | 设定高 `500px` |
| 远程文件夹 Step 2（`L-06.4`） | `720px` | 固定高度 | 设定高 `500px` |
| `Filter`（`L-06.6`） | `720px` | 固定高度 | 设定高 `600px` |
| `Command Panel`（`L-09`） | `720px` | 固定高度 | 设定高 `720px` |
| `Confirmation`（`L-06.7`） | `360px` | 随内容高度 | 上限 `720px` |
| `Edit Cover`（`L-06.1`） | `360px` | 随内容高度 | 上限 `720px` |
| `Rename`（`L-06.3`） | `600px` | 随内容高度 | 上限 `720px` |
| 远程文件夹 Step 1（`L-06.4`） | `480px` | 随内容高度 | 上限 `720px` |
| `Excerpt List Editor`（`L-06.2`） | 窗宽 `≥ 768px` 双列 `720px`，否则单列 `360px` | 随内容高度 | 上限 `720px` |
| `Export to Anki`（`L-06.5`） | `600px` | 随内容高度 | 上限 `720px` |
| `File Info` / `Folder Info`（`L-06.8`） | `720px` | 随内容高度 | 上限 `720px` |
| `Task Info`（`L-06.11`） | `720px` | 随内容高度 | 上限 `720px` |

## 3. Settings 窗口顶栏与边栏布局对齐 Workbench（`L-02.1` / `L-02.2`）

1. **顶栏高度统一**：废止独立的 `--height-settings-titlebar`（`48px`），`Settings` 窗口顶栏高度统一复用 `--height-app-topbar` / `--height-workbench-topbar`（`45px`），与主窗口全部顶栏一致。
2. **全宽顶栏与左下方边栏结构**：
   - 顶栏改为横跨整个 `Settings` 窗口顶部的完整宽度通栏（背景 `--color-bg-surface`，下沿绘制贯通整窗的 `1px` `--color-border-divider` 分隔线，空白区支持拖动窗口与双击缩放）。
   - 左侧边栏改为位于 `45px` 顶栏左下方（背景 `--color-app-sidebar-bg`，右侧 `1px` `--color-border-divider` 竖线从顶栏下沿线贯通至窗口底边）。
3. **红绿灯与边栏标签布局位置对齐**：
   - `Settings` 窗口红绿灯改为与 Workbench 完全一致的摆位：距窗口左缘 `24px`（`--spacing-6`），在 `45px` 顶栏高度内垂直居中；进入与退出系统全屏时的显隐与复原表现与主窗口一致，打开确认弹窗期间仅禁用 `Settings` 窗口红灯。
   - 左侧边栏分类列表位于 `45px` 顶栏正下方，四边内边距统一为 `12px`（`--padding-app-sidebar-x` / `--padding-app-sidebar-y`），使首项 `General` 的垂直与水平起始位置与 Workbench 边栏首项 `Search` 对齐。
4. **明确维持现状不变项**：
   - `Settings` 左侧边栏宽度维持 `184px`（`--width-settings-sidebar`），常驻展示，顶栏不增加边栏收起按钮。
   - 顶栏右侧 `<` / `>` 导航按钮尺寸（`24px` 容器、`16px` 图标）、按钮间距（`4px`）、按钮到分类标题间距（`8px`）、分类标题字号（`18px` Semibold）以及起点位置（边栏右缘向右 `24px`，在 `45px` 顶栏内垂直居中并与下方内容卡片左缘对齐）均保持现状不变。

## 4. 防退步边界

1. 任意窗口尺寸（含最小尺寸 `600 × 560`）下打开、关闭 `Command Panel` 或在一级首页与任意二级页（搜索结果、最近视频、最近摘录集）之间切换时，底层播放页视频画面与底部播控栏的几何尺寸和位置保持绝对静止，绝不随面板内容增减发生位移或缩放。
2. 除统一几何边距外，`Command Panel` 封面卡片网格自适应列数（`720px` 宽 3 列、最小窗 `552px` 宽 2 列）、只读文字划选区域判定、弹窗外部点击失焦区域与 `Excerpt List Editor` 双列/单列切换阈值（`768px`）均随新几何同步精确命中，不出现错位。
3. Dialog 四边 `24px` 视觉等距内边距（Cap 顶测量法则）、弹窗叠加遮罩、右侧通道滚动条贯通规则、以及 `Settings` 窗口内各分类内容页排版与无障碍遍历顺序均保持不变。

# 验收标准

1. **顶栏零接触与最大高度封顶**：
   - 将主窗口分别缩至最小尺寸（`600 × 560`）与拉大至高窗口/全屏，依次打开含多条音轨/元数据的 `File Info`、含多条目记录的 `Task Info`、`Export to Anki`、单列 `Excerpt List Editor`、`Filter`、`Task` 与远程文件夹浏览 Step 2；确认所有弹窗均严格整窗居中，顶边距 `45px` 顶栏下沿至少保留 `24px` 空隙，绝不接触顶栏或被红绿灯遮挡。
   - 在大窗口或全屏下观察 `File Info` 与 `Task Info`，确认随内容增长至 `720px` 即封顶并出现内部滚动条，不再无限拉高；在 `File Info` 中通过顶部配对文件下拉框切换视频与较短的配对字幕，确认弹窗按各自内容自然贴合高度且不超过 `720px`；在 `Rename` 中输入超长文件/文件夹名验证宽度维持 `600px` 且超高时头尾固定、中间可滚动。
2. **Command Panel 与 Filter 宽度一致、固定高度稳定及底层视频零位移**：
   - 在播放页将窗口缩至最小宽 `600px`，打开 `Command Panel` 进入搜索结果页并点击 `Filter`，确认 `Filter` 与底层 `Command Panel` 左右边缘严丝合缝完全等宽（均为 `552px`），且 `Command Panel` 顶边距顶栏下沿留有 `24px` 空隙；持续拉宽窗口至 `≥ 768px`，确认两者同步达到 `720px` 上限并始终等宽。
   - 在播放页将主窗口缩至最小宽高（`600 × 560`），在画面有当前台词且搜索框输入搜索词（一级首页同时出现全部 6 个选项）时开关 `Command Panel`，并在一级首页与搜索结果、最近视频、最近摘录集二级页之间来回切换：确认面板高度全程恒定为 `422px`（上下窗口外边距均保持 `69px`）、一级首页中间选项区可垂直滚动且上下方向键切换时自动滚入可视区，底层视频画面与底部播控栏位置全程纹丝不动；在 `Task`、远程文件夹 Step 2 与 `Filter` 内切换不同内容数量或加载态时，各自固定高度同样稳定不跳变。
3. **Settings 窗口顶栏、红绿灯与边栏对齐 Workbench**：
   - 并排对比主窗口 Workbench 与独立 `Settings` 窗口：确认 `Settings` 顶栏高度与主窗口完全一致（`45px`）、横跨整个窗口顶部且下沿有一条贯通整窗的分隔线；左侧 `184px` 边栏位于顶栏左下方，右侧竖线自顶栏下沿贯通至窗口底边。
   - 对比两窗口左上角红绿灯与边栏首项：确认 `Settings` 红绿灯距左与垂直居中位置和 Workbench 完全一致，边栏首项 `General` 顶部与左侧缩进和 Workbench 首项 `Search` 对齐；`<` / `>` 按钮、分类标题字号与间距保持原样且与下方设置卡片左缘齐平；`Settings` 窗口进出全屏、多次关闭重开及触发恢复默认确认弹窗后，红绿灯位置、禁用状态与确认弹窗居中避让均正常。
