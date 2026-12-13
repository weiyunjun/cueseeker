# 说明

1. 本文档由人类维护，规定 CueSeeker 全局通用的视觉约束、状态视觉公理、光学对齐与度量基准、明暗模式配色法则以及布局边距体系。
2. 本文档优先级高于具体组件与布局的局部推演；除非具体组件文档显式声明例外，**所有 UI 组件与布局均必须无条件遵守本文档规定的全局约束**。

---

# 1. 交互状态视觉约束（State Visual Invariants）

## 1.1 按下态（Pressed）组件白名单与视觉约束
- **白名单原则**：仅针对按钮类触发器、筛选筹码、媒体封面卡片与远程目录多选卡片引入 `Pressed` 视觉反馈；同时兼具文字拖选与点击职责的横向列表卡片、表格行及导航组件保持按住不改变整卡/整行外观。
- **允许拥有按下态的组件白名单**：
  1. **按钮与快捷动作**：`C-03.1 Button`（`Neutral`、`Cover Summary`、`Primary`、`Destructive` 及设置页字体下拉触发器）、`C-02.3 Color Well` 色块触发按钮、`C-03.2 Icon Button`（含 `C-05.2 Sidebar Toggle`、卡片与表格行 `dots-three` 按钮、设置页恢复默认按钮、导出 Anki 的 `+` 与条目 `✕` 按钮）、`C-01.4 Number Field` 两侧 `−` / `+` 步进按钮、`C-03.3 Shortcut Action Button` 与未处于 `Recording` 态的 `C-01.5 Shortcut Field`（内部 `C-08.9 Keycap` 同步进入 `Pressed`）、`C-11.1 Cover` 未选图预览态选图触发区（`Editor Action`）、`L-06.8 File Detail Dialog Layout` 中 `File Info` 顶部文件切换触发器。
  2. **筛选筹码、媒体封面卡片与远程目录多选卡片**：`C-02.5 Filter Chip`（未选中与已选中）、`C-11.5 Media Card`（未处于 `Selected` 时无动画立即呈现 `--color-library-media-card-selected-bg`，已处于 `Selected` 时保持不变；按住右下角 `dots-three` 按钮或右键点击不触发整卡 `Pressed`）、`L-06.4` 远程目录浏览中的未添加文件夹主卡片与右侧独立 `>` 按钮。
  3. **播放控制按钮**：`C-12.1 Player Speed Button`、`C-12.2 Player Time Display` 右侧时间切换按钮、播放页顶底栏 `Icon Button`、`C-12.5 Player Volume Control` 左侧静音喇叭按钮（拖拽音量滑块不触发按钮 `Pressed`）、`C-12.7 Player Cue Queue Control Bar` 内部按钮。
- **几何零缩放与 `Open` / 抑制态衔接**：`Pressed` 态严禁缩放几何尺寸或偏移内容，仅将背景色在 `Hover` 态基础上推进一档（带边框控件保持 `Hover` 边框色）；处于 `Open` 态（外观同 `Hover`）的按钮再次被按住时，同样切换为 `Pressed` 外观；在 Hover 抑制态或指针隐藏期间原地按下并松开后，直接退回未悬停外观，不残留 `Hover` 底色。
- **非白名单维持原貌**：`File` 全部卡片 `L-04.6`（一/二级文件夹卡片及单集分组内视频/字幕卡片，右侧 `dots-three` 按钮除外）、远程目录浏览中已添加文件夹主卡片与文件卡片、任务卡片 `L-06.10`（右侧 `dots-three` 按钮除外）、表头与表格行 `C-06.2`/`C-06.3`（行尾 `dots-three` 按钮除外）、Sidebar 项 `C-05.3`、标签页 `C-05.5`、面包屑 `C-05.6`、菜单项 `C-04.3`、分段控制器 `C-02.4`、复选框 `C-02.1`、开关 `C-02.2`、输入框 `C-01`（未录制态的 `C-01.5` 及 `C-01.4` 两侧 `−` / `+` 步进按钮除外）等按住期间保持既有外观不变。

## 1.2 选中态（Selected）组件白名单
- **白名单原则**：只有具备「持久状态、当前位置指示或键盘导航焦点」语义的组件才拥有 `Selected`（或 `Checked`）视觉状态。
- **允许拥有选中态的组件白名单**：
  1. **选择控件**：`C-02.1 Checkbox`（`Checked` / `Indeterminate`）、`C-02.2 Switch`、`C-02.3 Color Well`（预设色块）、`C-02.4 Segmented Control`、`C-02.5 Filter Chip`、`C-12.7 Player Cue Queue Control Bar`（`Toggle Button`）。
  2. **导航与菜单项**：`C-04.3 Menu Item`（仅 Command Panel 首页选项的键盘/默认选中态，以及 `Radio Menu Item` 的勾选项；所有弹出菜单与二级菜单项将 Hover 与 Select 合并为统一的 Hover 样式）、`C-05.3 Sidebar Item`、`C-05.5 Tab`、`C-05.6 Breadcrumb`（仅当前所在层级末节点为激活样式，前置祖先节点无选中态）。
  3. **列表、卡片与台词流**：`C-06.3 Table Row`（批量选择勾选行）、`C-11.5 Media Card`（Playback 界面卡片网格中的常驻选中项，以及 Workbench 界面卡片网格在无障碍光圈位于网格内时的联动选中项）、`L-06.4` 远程目录浏览中的未添加文件夹主卡片（多选选中项）、`C-13.1 Playback Cue Metadata`、`C-13.2 Subtitle Focus Cue`、`C-13.3 Playback Cue Result`。
- **非白名单组件禁令**：除上述白名单外，其余动作触发型组件（如 `C-03.1 Button`、`C-03.2 Icon Button`、`C-03.3 Shortcut Action Button` 等）**严禁定义或渲染 `Selected` 态**；当按钮所挂靠的菜单、弹窗或所控模式处于打开状态时，统一使用 `Open` 状态（外观等同于对应表面的 `Hover` 态）；当所挂靠的菜单、弹窗关闭或所控模式退出时，按钮立即退出 `Open` 状态，其高亮底色同步消失并退回 `Default`（仅在当前层未被冻结、未处于 Hover 抑制态且指针仍停留在该按钮上时进入 `Hover`）。

## 1.3 输入框聚焦与报错预留约束
- **仅内描边变化，无外发光环**：所有输入框（`C-01.1` ~ `C-01.5`，含 `C-01.5` 录制态）聚焦时仅将容器边框切换为柔和中性 `--color-border-focus` 与 `--border-width-focus`（`1.5px` 向内描边），**不显示外发光焦点环（Focus Ring）**；普通可编辑输入框（含多行文本输入框、数字框与十六进制颜色框）闪烁光标统一为 `1pt` 直角细竖线，颜色复用 `--color-text-primary`（禁用态维持 `--color-text-disabled`；远程目录密码框由系统安全编辑器绘制，维持系统默认光标）。
- **几何零偏移**：聚焦前后输入框的宽高、圆角、内边距以及文本/占位符的绘制起点必须完全一致（含内容溢出及无障碍聚焦全选时，涵盖单行横向与多行纵向），严禁因聚焦导致文字抖动或偏移。
- **报错优先级**：报错状态边框（`--color-danger-text`，维持 `--border-width-control: 1px`）优先级高于聚焦边框（`Focused Error` 仍显示 `1px` `--color-danger-text`）。
- **红字报错（`Validation Message`）预留与折行规则**：
  - **多行完整显示**：全应用所有输入框下方的 `Validation Message`（含 `Rename` 弹窗输入框下方复用同一槽位的默认提示文案）均支持多行自然折行完整显示，不做单行尾部截断。
  - **Dialog 对话框内**：需要校验的输入框下方（间距 `--spacing-1: 4px`）恒定预留 `1` 行基础高度（左内边距 `--padding-field-x`，与所属输入框内文本左边缘对齐），确保常见单行报错出现或消失时对话框高度不发生跳动，超出单行时自然向下折行撑开（`WebDAV Folder`、`SMB Folder` 与 `FTP Folder` 对话框仅在最下方 `Password` 输入框下预留 1 行，`NFS Folder` 对话框在 `Address` 输入框下预留 1 行）。
  - **Settings 设置页内**：输入框平时不预留红字高度（`Reserved Lines: 0`），仅在存在报错提示时动态展开行高并自然折行。

---

# 2. 光学度量与视觉边界基准（Optical Alignment & Visual Inset）

## 2.1 Dialog 四边等距与 Cap 顶测量法则
- **四边视觉等距**：所有 Dialog（`C-10.1`）容器的四边视觉内边距均为 `--inset-dialog`（`24px`），且四边相等。
- **量到看得见的边（Visual Bounds Rule）**：`--inset-dialog` 的测量基准不是排版行框（Line Box）或透明热区（Hit Area），而是**元素的可见墨迹/像素边缘**：
  1. **文字**：水平方向取文本框左/右边缘；顶部方向取首行文字的 **Cap 顶（Cap Height Top）**。
  2. **带边框或背景的控件**（如输入框、普通按钮、分组卡片）：取容器的可见边框或背景外沿。
  3. **无背景纯图标按钮**（如右上角 `Dialog Close` 关闭按钮）：取**图标字形的实际墨迹边缘（Glyph Ink Bounds）**，而非按钮透明热区边框。
- **对齐覆盖范围**：标题与正文的左缘、正文的折行右边界、Footer 最右侧按钮的右缘、Footer 最下方按钮的下缘、右上角关闭按钮字形的右缘与顶缘，均严格贴齐 `--inset-dialog` 视觉边界框。

## 2.2 双行卡片基准锁定与多行向下延展法则
- 适用于 `L-04.6 File Card Layout` 与 `L-06.10 Task Card Layout`：
  - **基准态（标准双行文本）**：卡片基准高度为 `68px`，内边距 `--spacing-4`（`16px`）。左侧图标底容器（`36×36px`）与文本列顶部对齐（距卡片顶边 `16px`）；右侧操作按钮区（高 `32px`）垂直居中（距顶、距底各 `18px`，距右 `16px`）。
  - **展开态（文本折行或出现第 3 行进度条/报错）**：当中间列高度增加撑开卡片时，**左侧图标底容器（距顶 `16px`）与右侧操作按钮（距顶 `18px`）保持基准位置绝对锁定**，不随卡片变高而重新居中；卡片仅向下延伸并维持底部 `16px` 边距。

---

# 3. 颜色与明暗模式法则（Light & Dark Mode Polarity）

## 3.1 Dark Mode 表面海拔亮度阶梯
- **越上层越亮原则**：在 Dark Mode 下，界面层级的纵深关系通过表面背景亮度递增表达，而非加重阴影：
  - **工作台层级**：`Sidebar`（`#111113`） < `顶栏 / 页面 Surface / Dialog`（`#1C1C1F`） < `列表卡片与设置分组卡片`（`#2E2E34`） < `菜单 Popover`（`#36363B`）。
  - **播放页层级**：`视频舞台`（`#000000`） < `Playback Overlay（含顶栏与底栏）`（`#161616`） < `Command Panel`（`#1C1C1F`） < `菜单 Popover`（`#36363B`）。
  - **菜单最亮铁律**：菜单（`--color-bg-popover`）在任何层级下始终最亮，包括在对话框与 Command Panel 内部打开的菜单。
- **半透明白色叠加法则**：控件底色（`--color-bg-control`）、Hover（`--color-bg-hover`）、Pressed（`--color-bg-pressed`）、Disabled 底色（`--color-bg-disabled`）、分隔线（`--color-border-divider`）、Disabled 边框（`--color-border-disabled`）与 Keycap 在 Dark Mode 下均为不同透明度的半透明白色（`rgba(255,255,255, α)`），确保落在任何表面上都比该表面自身更亮。

## 3.2 阴影与边框分工
- **容器级单次投射**：阴影仅由最外层浮层/弹窗容器形状投射，容器内部子元素不各自投射阴影。
- **明暗分层差异**：Light Mode 下依靠容器阴影与浅色边框共同区分层级；Dark Mode 下阴影几乎不可见，浮层与下层页面的分离主要由容器边框（如 `--color-border-muted`、Dialog 的外侧 1 物理像素 `--color-dialog-outline` 与内侧 `1px` `--color-dialog-edge-highlight`）及表面提亮承担。

## 3.3 固定深色表面（Mode-Invariant Dark Surfaces）
- 以下表面在 Light Mode 与 Dark Mode 下使用同一套深色视觉规则，不随系统明暗模式反色：
  1. **播放页舞台与播控组件（Player Chrome）**：视频背景、顶底栏渐变、底栏播控控件、进度条、台词队列控制栏、播放菜单、Playback Feedback、Player Error Banner 及其触发的 Tooltip。（注：`Playback Overlay` 与 `Command Panel` 及其内部触发的组件与 Tooltip 则分别适配 Light Mode 与 Dark Mode。）
  2. **Cover Summary 的 Backdrop Form**：背景大图铺满叠加从左向右衰减的黑色 Scrim（`--color-cover-summary-scrim`）与白色文字（`--color-cover-summary-text`）。（注：`Cover Summary` 的 `Split Form` 则分别适配 Light Mode 与 Dark Mode。）

---

# 4. 页面布局边距与滚动条预留法则（Layout Margins & Scrollbar Channel）

## 4.1 页面滚动条恒定预留通道
- 自定义滚动条（`C-07.1 Scrollbar`）本身为 Overlay 渲染（不占布局流），但为防止页面级垂直滚动条遮挡右侧内容，Workbench 页面在右侧 Trailing Padding 之外**恒定预留 `--width-page-scrollbar-channel`（`16px`）的专属通道**：
  - **Workbench 标准页面（`L-01.3`、`L-04.3`、`L-05.3`）**：内容区 Leading 边距为 `--spacing-8`（`32px`），Trailing 边距为 `--spacing-8`（`32px`）+ `--width-page-scrollbar-channel`（`16px`）= `48px`；顶部与底部内边距均为 `--spacing-5`（`20px`，全部整页空状态统一扣除顶部 `20px` 与底部 `20px` 对称计算居中区域）。
  - **Settings 分类内容页（`L-02.3`）**：滚动视口直通顶栏下沿至窗口底边，滚动内容内部 Top 与 Bottom 内边距均为 `--spacing-5`（`20px`），Leading `--spacing-6`（`24px`），Trailing `--spacing-6` + `--width-page-scrollbar-channel` = `40px`。
  - **顶栏右侧边距（`L-01.2`、`L-02.1`、`L-07.1`、`L-08.2`）**：统一使用 `--padding-app-topbar-trailing`（`--spacing-6` + `--width-page-scrollbar-channel` = `40px`）。

## 4.2 媒体卡片网格（Media Card Grid）水平对齐补偿法则
- `C-11.5 Media Card` 包含 `--padding-library-media-card-hover`（`12px`）的四周交互外扩内边距。
- 为使**未 Hover 时卡片内封面图（`C-11.1 Cover`）的可见左右边缘**与页面上方采用 `--spacing-8`（`32px`）边距的标题行、操作栏或 `Cover Summary` 严格左、右齐平：
  - 所有媒体卡片网格（`Recent`、`Library Overview`、`Library Episode Grid`、`Excerpt Overview`）统一使用 `--padding-workbench-media-card-grid-inline`：
    - **Leading**：`--spacing-5`（`20px`），加上卡片自身左侧 `12px` 交互内边距，封面左缘恰好落在 `32px`（`--spacing-8`）。
    - **Trailing**：`--spacing-5` + `--width-page-scrollbar-channel`（`36px`），加上卡片自身右侧 `12px` 交互内边距，封面右缘恰好与右侧留出滚动条通道后的 `48px` 边界齐平。

## 4.3 水平双列表单对齐法则
- 对话框内的水平双列表单（`WebDAV Folder`、`SMB Folder`、`FTP Folder`、`NFS Folder`、`Export to Anki` 底部的 `File Name` 与 `Location`）：
  - 左侧 Label 列宽由当前弹窗表单在当前应用语言下最长单行标签的自然文字宽度自适应决定（切换语言时实时更新），左对齐；
  - Label 列右缘与右侧输入框/内容列左缘的水平间距为 `--spacing-4`（`16px`）；相邻表单行之间的垂直行间距在 `WebDAV Folder`、`SMB Folder`、`FTP Folder`、`NFS Folder` 一级连接表单中为 `--spacing-5`（`20px`，仅作用于相邻输入行之间，不增加末行到底部按钮区的距离），在 `Export to Anki` 底部 `File Name` 与 `Location` 中为 `--spacing-3`（`12px`）；
  - 右侧输入框的可见右缘与 Footer 最右侧按钮的右缘严格对齐（例外：`Export to Anki` 底部 `Location` 行右侧 `32×32px` 文件夹选择按钮容器左边缘距左侧输入框右边框 `--spacing-1`［`4px`］，且容器右边缘向右超出上方 `File Name` 输入框右边框 `--spacing-1`［`4px`］）。

---

# 5. 封面加载与防闪烁规则（Cover Loading & Anti-Flicker）

1. **封面页面就绪与短预算防闪烁上屏**：打开或切换到含封面的界面（Workbench 的 `Recent`、`Library`、`Excerpt`，Playback Overlay 的 `Video Playlist`，以及 Command Panel 的 `Recent Videos`、`Recent Excerpt Lists`）时，在轻量列表或详情文本数据就绪前保持上一界面（冷启动在主窗口构建阶段即按目标窗口尺寸提前读取首屏数据，未就绪前保持纯净页面底色），不展示瞬时 `Spinner`、未就绪空状态、`0` 计数或未决按钮态；文本数据就绪后，按当前窗口可视范围对首屏可见封面执行 `40 ms` 上限的预加载——预算内全部就绪则首帧完整同步上屏，超时仍未全部就绪则立即上屏页面结构与文本元数据，剩余封面按第 2 条单卡同步显现规则补齐（冷启动非首屏数据读取与后台环境预热统一延后至首屏及可见封面落屏完成后执行）。
2. **单卡封面图层同步显现**：封面加载期间区域保持透明空白（不展示深灰色占位块或骨架屏），左下角角标与底部进度条暂不显示；待封面就绪后，底图、角标与进度条同步直出显现。
3. **默认封面兜底**：无自定义封面或封面加载失败的项，直接呈现静态默认封面（占位底色 `--color-library-cover-placeholder-bg` 与对应中性双色调图标；`Cover Summary` 的 `Backdrop Form` 下仅展示占位底色与 Scrim，不显示占位图标），并与角标、进度条同步显示。
4. **严禁破坏原图比例**：封面统一采用原比例 `Aspect Fill` 与 `Center Crop`，严禁拉伸、补边、扩图、镜像、重绘或修改封面源文件。

---

# 6. 数字展示格式（Number Formatting）

1. **连续阿拉伯数字**：全界面所有计数、序号与带单位数值均直接展示为连续阿拉伯数字，不添加千分位逗号。
