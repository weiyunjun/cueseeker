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

统一全应用 `Toast` 在主窗口右下角的定位基准与标准明暗双模式样式（取消 `Command Panel` 面板内独立定位，不在视频播放界面额外适配半透明样式，并将播放器复制截图成功提示迁移为 `Toast`）；统一主窗口打开更高层界面及 `Deep Link` 实际执行跳转时的菜单自动收起规则；移除设置页 `Deep Link` 自动播放首条结果选项并保持 `Language` 下拉选择可用，补齐 `Deep Link` 在模态弹窗与命令面板下的拦截规则、非法链接与缺失台词警示提示、外部未编码搜索链接容错解码、不可见控制字符过滤及工作台搜索框光标置尾行为。本次变更不涉及数据库结构变更。

## 1. 全应用 Toast 主窗口右下角统一定位、统一明暗样式与截图提示迁移

1. **统一主窗口右下角队列与标准明暗样式（不区分触发来源、不在播放页单独设色）**：
   - 废除 `Command Panel` 面板容器内部的独立 `Toast` 定位。无论由面板或弹窗内部操作（如 `Command Panel` 内复制台词或保存摘录、`Task` 任务面板操作）、工作台操作、播放器复制截图，还是外部 `Deep Link` 拦截与报错触发，全应用所有界面下的 `Toast` 均共享主窗口右下角唯一堆叠队列（层级位于模态 `Dialog` 及其全屏遮罩之上，仅次于 `Tooltip`），**统一沿用标准 `C-09.1 Toast` 实色带边框样式**（仅随系统 Light / Dark Mode 切换 `--color-bg-popover` 底色、`--color-border-control` 边框、`--shadow-popover` 阴影与 `--color-text-secondary` 图文，不在视频播放页使用半透明无边框配色），保持定宽 `--width-toast`（`260px`）、圆角 `--radius-toast`（`10px`）、内边距、字号及最多 `3` 层折叠堆叠与滑入滑出动效不变。各基底界面下的定位与切换收起规则如下：

| 当前主窗口基底界面 | 右边距 | 底部距离 | 弹层开关与跨基底切换规则 |
| --- | --- | --- | --- |
| `Workbench`（含其上打开任意模态 `Dialog`） | `--spacing-6`（`24px`） | `--spacing-6`（`24px`） | 在工作台上开关模态 `Dialog` 时保持已有 `Toast` 连续展示不收起 |
| `Player`（未打开 `Playback Overlay`，含纯视频画面及其上打开 `Command Panel` 或模态 `Dialog`） | `--spacing-6`（`24px`） | 底部进度条热区上沿上方 `--spacing-3`（合计 `86px`，不随播放页顶底栏自动隐藏而跳动） | 在播放页上开关 `Command Panel` 或模态 `Dialog` 时位置与样式均不变，保持已有 `Toast` 连续展示不收起 |
| `Playback Overlay`（`Current` / `Playlist` / `Collage`，含其上打开 `Command Panel` 或模态 `Dialog`） | `--spacing-8`（`32px`） | `Playback Overlay` 内 `Playback Footer` 上沿上方 `--spacing-3` | 在 `Playback Overlay` 上开关 `Command Panel` 或模态 `Dialog` 时保持已有 `Toast` 连续展示不收起 |

   - 仅当主窗口在上述 `Workbench`、`Player`、`Playback Overlay` 三种基底位置锚点之间相互切换时，立即收起旧位置尚未到期的 `Toast`。
2. **复制视频截图成功提示迁移为 `Toast`**：
   - 在播放页通过底栏截图按钮或截图快捷键成功复制当前视频画面时，不再在画面左上角展示 `Playback Feedback`，改为在主窗口右下角弹出 `1.5秒` 轻提示 `Toast`（保留既有三语文案 `Screenshot Copied` / `已复制截图` / `已拷貝截圖` 与 `camera` 图标）。

## 2. 菜单统一收起、移除设置项及 Deep Link 路由拦截与报错规则

1. **打开更高层界面时统一收起下层菜单**：
   - 主窗口每当打开更高层界面（进入 `Playback`、打开 `Playback Overlay`、打开 `Command Panel` 或打开任意模态 `Dialog`）时，自动关闭下层界面已展开的所有右键菜单、下拉菜单与封面简介浮层。
2. **移除自动播放首条搜索结果设置**：
   - 移除 `Settings -> General` 下的 `Deep Link` 分组及 `Play First Search Result` 开关，清理对应的持久化配置读取与废弃多语言词条（移除底部该分组后，`Settings -> General` 中的 `Language` 下拉菜单须保持正常悬停高亮与鼠标点击切换语言）。合法搜索 `Deep Link` 在非拦截状态下统一进入搜索界面并立即执行正式搜索（保留当前筛选条件与排序方式）。
3. **Deep Link 唤醒、四步校验保护与菜单收起时机**：
   - 收到外部 `cueseeker://` 链接时（应用未启动时先创建并激活主窗口，后台或最小化时前置并激活主窗口；独立 `Settings` 窗口是否打开互不影响），严格按「合法性校验 → 模态拦截判定 → 目标台词在库查询 → 关闭菜单并执行跳转」顺序处理：**凡因链接非法、模态拦截或目标 `CueID` 不在库而未发生跳转或刷新的分支，一律保持当前页面、浮层、播放状态与已展开菜单不变；仅在即将实际执行切页、原地刷新搜索或起播前，先同步关闭主窗口所有已展开的右键菜单、下拉菜单与封面简介浮层**。各状态表现如下：

| 链接合法性及主窗口当前状态 | `cueseeker://search?q=...` 表现 | `cueseeker://cue?id=...` 表现 |
| --- | --- | --- |
| **非法链接或空搜索词**（未知动作、路径非法、缺失参数、`cue` 参数非正整数或含多余参数，以及 `search?q=` 解码并剔除不可见控制字符与首尾空白后为空） | 不改变当前页面、浮层、已展开菜单与播放状态，前置主窗口并在右下角弹出警示 `Toast`：**`无效的 Deep Link`** | 同左，前置主窗口并在右下角弹出警示 `Toast`：**`无效的 Deep Link`** |
| **合法链接 + 主窗口任意模态 `Dialog` 打开**（无论底层为 `Workbench`、`Player`、`Playback Overlay` 或 `Command Panel`） | 全部拦截，不关闭弹窗与已展开菜单、不切页、不修改底层搜索词或播放状态，弹出警示 `Toast`：**`请先关闭当前弹窗`** | 全部拦截，不关闭弹窗与已展开菜单、不修改播放状态，弹出警示 `Toast`：**`请先关闭当前弹窗`** |
| **合法链接 + `Command Panel` 打开**（上方无模态 `Dialog`） | 先收起已展开菜单，直接跳转或原位更新至 `Command Panel -> Search Results` 二级界面并执行搜索 | 拦截，保持 `Command Panel`、已展开菜单与当前播放状态不变，弹出警示 `Toast`：**`请先关闭命令面板`** |
| **合法链接 + 纯视频播放画面或 `Playback Overlay` 打开**（上方无 `Command Panel` 与 `Dialog`） | 先收起已展开菜单，按浮层进入规则暂停视频并打开 `Command Panel -> Search Results` 二级界面执行搜索 | 查询目标 `CueID`：有效则先收起已展开菜单并按单条台词队列直接播放（已打开的 `Playback Overlay` 随切换播放源收起）；不存在或所属媒体已不在库中则保持原状（含已展开菜单），弹出警示 `Toast`：**`台词不在媒体库中`** |
| **合法链接 + `Workbench` 各页面或冷启动**（上方无模态 `Dialog`） | 先收起已展开菜单，切换或刷新 `Workbench -> Search` 一级页面执行搜索，自动聚焦顶部搜索框并将输入光标置于**搜索词末尾**（不全选） | 查询目标 `CueID`：有效则先收起已展开菜单并进入播放页按单条台词队列播放；不存在或不在库中则保持在当前工作台页面及已展开菜单不变（冷启动停留在默认页），弹出警示 `Toast`：**`台词不在媒体库中`** |

4. **涉及的 `Toast` 场景三语文案与规格**（末尾一律不加句号）：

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
   - 无论应用从未启动状态冷启动、从后台唤醒、从工作台其他页面切至 `Search` 页，还是已位于 `Search` 页（无论搜索框此前失焦、正展开菜单、光标停在词首/词中，或新点击链接与框内已有搜索词相同），通过有效搜索 `Deep Link` 落位 `Workbench -> Search` 后，顶部搜索框均自动获得输入焦点并将光标移至搜索词末尾（不全选，超宽文本自动滚至光标可见）。

## 4. 防退步边界

1. 播放器画面左上角 `Playback Feedback` 的其余常规播控与边界提示（加载中、播放/暂停、自动暂停、快进快退、音量、倍速、字幕开关与切换、全屏切换、列表上下切换及列表无可用项提示）以及左上角红色 `Player Error Banner` 保持不变。
2. 表格与播放浮层中单条/多条复制生成的 Markdown 格式 `Deep Link`（`[台词文本](cueseeker://cue?id=...)`）转义规则，以及有效 `CueID` 链接唤起播放后的单条台词队列行为与关闭返回上下文规则保持不变。
3. 工作台各搜索框与单行输入框在日常鼠标点击、键入粘贴、失焦保焦规则（`F-01`～`F-28`）以及 `Command Panel` 从二级页面返回一级首页时的焦点与光标表现保持不变。

# 验收标准

1. **统一明暗样式 Toast、复制截图迁移与右下角统一定位**：
   - 进入视频播放页（未打开任何浮层与弹窗），在系统 Light Mode 与 Dark Mode 下分别按截图快捷键 `P` 或点击底栏截图按钮，确认左上角不再出现截图反馈，主窗口右下角（距右 `24px`、距底 `86px`，无论控制栏显示或隐藏位置均固定）弹出跟随系统 Light / Dark Mode 实色带边框样式的 `已复制截图`（`Screenshot Copied` / `已拷貝截圖`）`Toast`；在 `Toast` 未消失前按 `K` 打开再按 `Esc` 关闭 `Command Panel`，确认已有 `Toast` 样式与位置保持一致且不中途中断消失。
   - 在纯视频播放画面打开 `Command Panel` 点击复制台词，确认 `Toast` 出现在主窗口右下角（右 `24px`、底 `86px`）而非面板内部；在 `Playback Overlay` 下（含其上打开 `Command Panel`）复制台词时，`Toast` 出现在主窗口右下角（右 `32px`、`Playback Footer` 上方 `12px`）。
2. **设置页移除 Deep Link 分组及语言切换验证**：
   - 打开 `Settings -> General`，确认不再显示 `Deep Link` 分组与 `Play First Search Result` 开关；鼠标左键点击 `Language` 下拉框并依次点击切换 `English`、`简体中文`、`繁體中文`，确认每一项悬停高亮与点击切换均立即生效。
3. **菜单收起保护及 Deep Link 模态拦截与异常提示**：
   - 在工作台（如 `Search` 页展开排序下拉菜单或表格行右键菜单、`Library` / `File` 展开卡片或文件右键菜单）或播放页 `Command Panel -> Search Results`（展开排序菜单或 `保存到摘录集` 菜单）状态下，从外部点击合法搜索链接，确认原菜单立即收起，工作台 `Search` 顶部搜索框成功聚焦且光标停在搜索词末尾，`Command Panel -> Search Results` 原地刷新且上方无残留旧菜单。
   - 在工作台或 `Task` 任务面板内展开右键菜单期间，分别从外部点击非法链接（如 `cueseeker://iwsjfisajfisdaj`、`cueseeker://search?q=%00`）、不存在的 `CueID`（如 `cueseeker://cue?id=999999999`）或被模态拦截的链接，确认右下角弹出对应 `3秒` 警示 `Toast`（`无效的 Deep Link` / `台词不在媒体库中` / `请先关闭当前弹窗` / `请先关闭命令面板`），且原已展开的菜单与底层状态保持不变。
4. **搜索 Deep Link 特殊字符、控制字符过滤与光标置尾**：
   - 在外部笔记工具中依次点击 `cueseeker://search?q=%E5%A4%A7%E4%B8%88%E5%A4%AB%00`、`cueseeker://search?q=A&B`、`cueseeker://search?q=C#`、`cueseeker://search?q=100%be`、`cueseeker://search?q=100%`、`cueseeker://search?q=C++`，确认均正常唤起并分别精确搜索 `大丈夫`、`A&B`、`C#`、`100%be`、`100%`、`C++`。
   - 分别在「完全退出应用（冷启动）」、「停留在 `Library` 页面」、「已停留在 `Search` 页面且手动将光标点到旧搜索词最开头」三种状态下点击 `cueseeker://search?q=%E5%A4%A7%E4%B8%88%E5%A4%AB`，确认每次切入或刷新 `Search` 页后搜索框均处于聚焦态，且闪烁光标准确停在搜索词 `大丈夫` 末尾。
