# 版本

`main`

# 关联设计

- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/Toast Usage Registry.md`
- `docs/human/design/workbench/Search and Filter.md`
- `docs/human/design/playback/Playback Core.md`
- `docs/human/design/playback/Command Panel.md`

# 需求描述

统一全应用 `Toast` 在主窗口右下角的定位基准与播放页专属视觉极性（取消 `Command Panel` 面板内独立定位，并将播放器复制截图成功提示迁移为 `Toast`）；移除设置页 `Deep Link` 自动播放首条结果选项，补齐 `Deep Link` 在模态弹窗与命令面板下的拦截规则、非法链接与缺失台词警示提示、外部未编码搜索链接容错解码、不可见控制字符过滤及工作台搜索框光标置尾行为。本次变更不涉及数据库结构变更。

## 1. 全应用 Toast 主窗口右下角统一定位、播放页极性与截图提示迁移

1. **统一主窗口右下角队列（不区分触发来源）**：
   - 废除 `Command Panel` 面板容器内部的独立 `Toast` 定位。无论由面板或弹窗内部操作（如 `Command Panel` 内复制台词或保存摘录、`Task` 任务面板操作）、工作台操作、播放器复制截图，还是外部 `Deep Link` 拦截与报错触发，同一界面状态下所有 `Toast` 均共享主窗口右下角唯一堆叠队列（层级位于模态 `Dialog` 及其全屏遮罩之上，仅次于 `Tooltip`），保持既有定宽 `--width-toast`（`260px`）、圆角 `--radius-toast`（`10px`）、内边距、字号及最多 `3` 层折叠堆叠与滑入滑出动效不变。各界面状态下的位置与表面样式如下：

| 当前主窗口界面状态 | 右边距 | 底部距离 | 表面配色与边框阴影 | 切换收起与半透明叠层规则 |
| --- | --- | --- | --- | --- |
| `Workbench`（含其上打开任意模态 `Dialog`） | `--spacing-6`（`24px`） | `--spacing-6`（`24px`） | 常规极性（跟随系统 Light / Dark Mode：`--color-bg-popover` 底色、`--color-border-control` 边框、`--shadow-popover` 阴影、`--color-text-secondary` 图文） | 在工作台上开关模态 `Dialog` 时保持已有 `Toast` 连续展示不收起 |
| 纯视频播放画面 `Player`（未打开 `Playback Overlay`、`Command Panel` 或模态 `Dialog`） | `--spacing-6`（`24px`） | 底部进度条热区上沿上方 `--spacing-3`（合计 `86px`，不随播放页顶底栏自动隐藏而跳动） | **播放页固定极性**（不随系统 Light / Dark Mode 变化：`--color-player-menu-bg` 半透明底色、无边框、`--shadow-player-overlay` 阴影、`--color-player-text-primary` 图文） | 多层折叠堆叠时，后层卡片被前层卡片遮挡的重叠区域做裁切镂空（仅绘制顶部露出的 `--offset-toast-stack` 折叠边缘），避免多层半透明底色叠加变深 |
| 纯视频播放画面 `Player` + 打开了 `Command Panel` 或模态 `Dialog`（未打开 `Playback Overlay`） | `--spacing-6`（`24px`） | 底部进度条热区上沿上方 `--spacing-3`（合计 `86px`） | 常规极性（跟随系统 Light / Dark Mode 实色带边框样式，避免跨在弹窗边缘时透出深浅两截底色） | 与无弹窗纯视频画面之间切换（极性变化）或跨基底界面切换时，立即收起未到期的旧 `Toast`；在 `Command Panel` 上叠开/关闭 `Dialog` 时保持不收起 |
| `Playback Overlay`（`Current` / `Playlist` / `Collage`，含其上打开 `Command Panel` 或模态 `Dialog`） | `--spacing-8`（`32px`） | `Playback Overlay` 内 `Playback Footer` 上沿上方 `--spacing-3` | 常规极性（跟随系统 Light / Dark Mode 实色带边框样式） | 在 `Playback Overlay` 上开关 `Command Panel` 或 `Dialog` 时保持已有 `Toast` 不收起；进出 `Playback Overlay` 时收起旧 `Toast` |

2. **复制视频截图成功提示迁移为 `Toast`**：
   - 在播放页通过底栏截图按钮或截图快捷键成功复制当前视频画面时，不再在画面左上角展示 `Playback Feedback`，改为在主窗口右下角弹出 `1.5秒` 轻提示 `Toast`（保留既有三语文案 `Screenshot Copied` / `已复制截图` / `已拷貝截圖` 与 `camera` 图标）。

## 2. 移除设置项及 Deep Link 路由、模态拦截与报错规则

1. **移除自动播放首条搜索结果设置**：
   - 移除 `Settings -> General` 下的 `Deep Link` 分组及 `Play First Search Result` 开关，清理对应的持久化配置读取与废弃多语言词条。合法搜索 `Deep Link` 在非拦截状态下统一进入搜索界面并立即执行正式搜索（保留当前筛选条件与排序方式）。
2. **各状态下的唤醒、校验、拦截与跳转表现**：
   - 收到外部 `cueseeker://` 链接时（应用未启动时先创建并激活主窗口，后台或最小化时前置并激活主窗口；独立 `Settings` 窗口是否打开互不影响），先校验链接合法性，再按主窗口当前层级状态处理：

| 链接合法性及主窗口当前状态 | `cueseeker://search?q=...` 表现 | `cueseeker://cue?id=...` 表现 |
| --- | --- | --- |
| **非法链接或空搜索词**（未知动作、路径非法、缺失参数、`cue` 参数非正整数或含多余参数，以及 `search?q=` 解码并剔除不可见控制字符与首尾空白后为空） | 不改变当前页面、浮层与播放状态，前置主窗口并在右下角弹出警示 `Toast`：**`无效的 Deep Link`** | 同左，前置主窗口并在右下角弹出警示 `Toast`：**`无效的 Deep Link`** |
| **合法链接 + 主窗口任意模态 `Dialog` 打开**（无论底层为 `Workbench`、`Player`、`Playback Overlay` 或 `Command Panel`） | 全部拦截，不关闭弹窗、不切页、不修改底层搜索词或播放状态，弹出警示 `Toast`：**`请先关闭当前弹窗`** | 全部拦截，不关闭弹窗、不修改播放状态，弹出警示 `Toast`：**`请先关闭当前弹窗`** |
| **合法链接 + `Command Panel` 打开**（上方无模态 `Dialog`） | 直接跳转或原位更新至 `Command Panel -> Search Results` 二级界面并执行搜索 | 拦截，保持 `Command Panel` 与当前播放状态不变，弹出警示 `Toast`：**`请先关闭命令面板`** |
| **合法链接 + 纯视频播放画面或 `Playback Overlay` 打开**（上方无 `Command Panel` 与 `Dialog`） | 按浮层进入规则暂停视频并打开 `Command Panel -> Search Results` 二级界面执行搜索 | 查询目标 `CueID`：有效则按单条台词队列直接播放（已打开的 `Playback Overlay` 随切换播放源收起）；不存在或所属媒体已不在库中则保持原状，弹出警示 `Toast`：**`台词不在媒体库中`** |
| **合法链接 + `Workbench` 各页面或冷启动**（上方无模态 `Dialog`） | 切换至 `Workbench -> Search` 一级页面执行搜索，自动聚焦顶部搜索框并将输入光标置于**搜索词末尾**（不全选） | 查询目标 `CueID`：有效则进入播放页按单条台词队列播放（返回上下文为 `Workbench -> Search`）；不存在或不在库中则保持在当前工作台页面（冷启动停留在默认 `Search` 页），弹出警示 `Toast`：**`台词不在媒体库中`** |

3. **涉及的 `Toast` 场景三语文案与规格**（末尾一律不加句号）：

| 场景说明 | 英文 | 简体中文 | 繁体中文 | 图标 | 持续时间 |
| --- | --- | --- | --- | --- | --- |
| 复制视频截图（由左上角反馈迁入） | `Screenshot Copied` | `已复制截图` | `已拷貝截圖` | `camera` | `1.5秒` |
| 非法 `Deep Link` 或空搜索词链接 | `Invalid Deep Link` | `无效的 Deep Link` | `無效的 Deep Link` | `warning` | `3秒` |
| 模态 `Dialog` 打开期间拦截 `Deep Link` | `Close Current Dialog First` | `请先关闭当前弹窗` | `請先關閉目前對話框` | `warning` | `3秒` |
| `Command Panel` 打开期间拦截 `CueID` 链接 | `Close Command Panel First` | `请先关闭命令面板` | `請先關閉命令面板` | `warning` | `3秒` |
| 目标 `CueID` 不存在或不在媒体库中（复用既有词条） | `Cue Not in Library` | `台词不在媒体库中` | `台詞不在媒體庫中` | `warning` | `3秒` |

## 3. 搜索 Deep Link 宽松解码、不可见控制字符过滤与光标置尾

1. **搜索链接原始尾部截取与 UTF-8 安全宽松百分号解码**：
   - 对协议头 `cueseeker://search?q=`（兼容 `cueseeker://search/?q=`，协议名与 `search` 忽略大小写，且不含用户名、密码或端口），直接将 `?q=` 之后的全部剩余字符作为原始搜索词（不再因未编码的 `&` 拆分为多余参数拒收，也不因未编码的 `#` 截断或当成网页锚点拒收）；若 `cueseeker://search` 后并非以 `?q=`（或 `/?q=`）开头，则判定为无效的 `Deep Link`。
   - 对原始搜索词执行 **UTF-8 安全宽松百分号解码**：仅将连续的 `%XX` 十六进制字节序列中能够完整组成合法 UTF-8 字符的部分解码为对应字符（如 `%E5%A4%A7%E4%B8%88%E5%A4%AB` 解码为 `大丈夫`）；对于外部笔记工具未编码的裸 `%`（如 `100%`、`50% off`）、虽为两位十六进制但无法组成合法 UTF-8 的序列（如 `100%be`）、`+`（如 `C++`）、`&`（如 `A&B`、`R&B`）、`#`（如 `C#`、`#1`）及空格、引号、方括号、竖线等字符，全部原样保留字面文本。
2. **不可见控制字符过滤与检索安全**：
   - 在搜索输入清洗与检索归一化入口统一剔除空字符（`\0`）及其他非空白不可见控制字符（`U+0000`～`U+001F` 与 `U+007F`～`U+009F` 中除换行、回车、制表符外的控制字符，以及 `U+FEFF`），保留常规换行/制表折叠为单个普通空格与最大长度截断规则；数据库文本参数按实际字节长度完整传入，杜绝混入 `%00` 引发的查询截断、红字数据库语法报错与空白搜索框残留清空按钮。
3. **工作台搜索框聚焦与光标置尾**：
   - 无论应用从未启动状态冷启动、从后台唤醒、从工作台其他页面切至 `Search` 页，还是已位于 `Search` 页（无论搜索框此前失焦、光标停在词首/词中，或新点击链接与框内已有搜索词相同），通过有效搜索 `Deep Link` 落位 `Workbench -> Search` 后，顶部搜索框均自动获得输入焦点并将光标移至搜索词末尾（不全选，超宽文本自动滚至光标可见）。

## 4. 防退步边界

1. 播放器画面左上角 `Playback Feedback` 的其余常规播控与边界提示（加载中、播放/暂停、自动暂停、快进快退、音量、倍速、字幕开关与切换、全屏切换、列表上下切换及列表无可用项提示）以及左上角红色 `Player Error Banner` 保持不变。
2. 表格与播放浮层中单条/多条复制生成的 Markdown 格式 `Deep Link`（`[台词文本](cueseeker://cue?id=...)`）转义规则，以及有效 `CueID` 链接唤起播放后的单条台词队列行为与关闭返回 `Workbench -> Search` 规则保持不变。
3. 工作台各搜索框与单行输入框在日常鼠标点击、键入粘贴、失焦保焦规则（`F-01`～`F-28`）以及 `Command Panel` 从二级页面返回一级首页时的焦点与光标表现保持不变。

# 验收标准

1. **播放页专属 Toast、复制截图迁移与主窗口右下角统一定位**：
   - 进入视频播放页（未打开任何浮层与弹窗），在系统 Light Mode 与 Dark Mode 下分别按截图快捷键或点击底栏截图按钮，确认左上角不再出现截图反馈，主窗口右下角（距右 `24px`、距底 `86px`，无论控制栏显示或隐藏位置均固定）弹出 `rgba(0,0,0,0.55)` 半透明无边框的 `已复制截图`（`Screenshot Copied` / `已拷貝截圖`）`Toast`；连续按 `3` 次截图快捷键，确认呈现标准 `3` 层折叠堆叠且后层被前层遮挡处无黑带叠加加深。
   - 在纯视频播放画面打开 `Command Panel` 点击复制台词（或在默认/`600px` 窄窗口下触发），确认 `Toast` 不再出现在 `Command Panel` 卡片内部，而是以跟随系统 Light / Dark Mode 的实色带边框样式出现在主窗口右下角（右 `24px`、底 `86px`），跨过弹窗右边缘时无半透明阴阳底色；在 `Playback Overlay` 下打开 `Command Panel` 复制台词时，`Toast` 出现在主窗口右下角（右 `32px`、`Playback Footer` 上方 `12px`）。
2. **设置项移除及 Deep Link 模态拦截与异常提示**：
   - 打开 `Settings -> General`，确认不再显示 `Deep Link` 分组与 `Play First Search Result` 开关。
   - 在工作台、纯视频播放页、`Playback Overlay`、`Command Panel` 分别打开任意模态 `Dialog`（如按 `T` 打开任务面板或打开重命名/筛选弹窗），从外部点击合法搜索链接或 `CueID` 链接，确认弹窗与底层状态均不改变，且在模态遮罩上方的主窗口右下角弹出 `3秒` 警示 `Toast` `请先关闭当前弹窗`（切换英/简/繁核对三语文案）。
   - 关闭 `Dialog` 仅保留 `Command Panel` 打开：点击合法搜索链接，确认直接进入或刷新 `Command Panel -> Search Results` 二级结果页；点击合法 `CueID` 链接，确认不关闭面板且在主窗口右下角弹出 `请先关闭命令面板`。
   - 在无弹窗拦截状态下，分别点击不存在的 `CueID`（如 `cueseeker://cue?id=999999999`）与非法链接（如 `cueseeker://iwsjfisajfisdaj`、`cueseeker://search?q=`、`cueseeker://search?q=%00`），确认应用前置激活但页面与播放状态不变，并在右下角分别弹出 `台词不在媒体库中` 与 `无效的 Deep Link`。
3. **搜索 Deep Link 特殊字符、控制字符过滤与光标置尾**：
   - 在外部笔记工具中依次点击 `cueseeker://search?q=%E5%A4%A7%E4%B8%88%E5%A4%AB%00`、`cueseeker://search?q=A&B`、`cueseeker://search?q=C#`、`cueseeker://search?q=100%be`、`cueseeker://search?q=100%`、`cueseeker://search?q=C++`，确认均正常唤起并分别精确搜索 `大丈夫`、`A&B`、`C#`、`100%be`、`100%`、`C++`，无拒收、截断或红色语法报错。
   - 分别在「完全退出应用（冷启动）」、「停留在 `Library` 页面」、「已停留在 `Search` 页面且手动将光标点到旧搜索词最开头」三种状态下点击 `cueseeker://search?q=%E5%A4%A7%E4%B8%88%E5%A4%AB`，确认每次切入或刷新 `Search` 页后搜索框均处于聚焦态，且闪烁光标准确停在搜索词 `大丈夫` 末尾。
