# 说明
1. 本文档由人类维护，定义基础交互组件（`C-01` ~ `C-07`）：Inputs、Selection Controls、Buttons、Menus、Navigation、Tables、Scrollbars。
2. 所有组件默认遵守 `/docs/human/design/ui/UI Design Rules.md`（如按下态与选中态组件白名单）、`/docs/human/design/ui/UI Interaction Rules.md` 与 `/docs/human/design/ui/UI Text Selection Rules.md`。

# 2. Components（Part 1：Controls `C-01` ~ `C-07`）

## 2.1 Inputs

### C-01.0 Inputs Shared

#### Focus Treatment

- Indicator：Border Color & Width Only（`--color-border-focus`、`--border-width-focus` 向内描边）
- Insertion Point：`1pt` square vertical bar，`--color-text-primary`（Disabled：`--color-text-disabled`；Remote folder password fields keep the native macOS secure text field caret）
- Focus Ring：None
- Focused Geometry：Same size, radius, padding, and layout as unfocused state
- Single-line Text & Placeholder Position：Same in unfocused and focused states, including when content overflows and during accessibility select-all
- Error Priority：Danger Border（`--color-danger-text`、`--border-width-control`）overrides Focus Border

#### Single-line Input Behavior

- Applies To：Text Field, Search Field, Number Field
- Line Breaks：Disallowed；pasted line breaks are replaced with spaces
- Return Key：Does not insert line breaks, select all text, re-run search, or trigger dialog confirmation（Command Panel Search Field keeps its action execution）
- Escape Key：存在输入法未上屏候选文本时优先关闭输入法候选区并保留输入框聚焦；无未上屏候选文本时再由所在界面响应关闭或返回，普通输入框自身不因按 `Esc` 取消焦点（亦不弹出系统自动补全词表）
- IME Composition（亦适用于 Text Area 与 Color Well Hex Input）：存在未上屏候选文本期间，暂不触发实时搜索、字符过滤截断或表单校验；`Esc`、`Return`、`Space`、`Tab`、方向键及手柄按键均优先由输入法处理

#### Character Limits

- 下表输入框超出上限时直接静默截断（不展示字数计数器、不弹出报错，输入法组字期间不中途截断，落字后再执行截断）：

| 输入框场景 | 字符上限 | 说明 |
| --- | --- | --- |
| 全部 5 处搜索框（工作台 `Search`、`Command Panel`、`Excerpt` 表内、`Library` 一级、`Excerpt` 一级） | `512` | 键入、粘贴、划词搜索及 Deep Link 统一静默截断 |
| 文件/文件夹重命名新名称、Anki 导出文件名 | `200` | 校验非空、不以 `.` 开头、不含 `/` 或 `:`（重命名另校验名称已改变） |
| Anki 导出路径、远程目录地址（WebDAV / SMB / FTP / NFS） | `1024` | 原有路径/地址合法性校验不变 |
| 远程目录用户名、远程目录密码 | `256` | — |
| 远程目录端口（SMB / FTP） | `5` | 原有 `1–65535` 数值校验不变 |

- 例外维持原有规则：摘录集编辑弹窗名称（`30` 字符）与描述（`100` 字符）允许超长输入并通过红框校验提示；`Number Field` 按各设置项数值范围钳制；`Color Well` 十六进制输入框固定 `6` 位。

#### Pointer

- I-beam across the entire input container（except the Search Field clear button and Number Field `−` / `+` step buttons），clicking anywhere inside focuses the input

### C-01.1 Text Field

#### Shared

##### Anatomy

- Label（纵向排布时常规左内边距 `--padding-field-x`，与框内文本左对齐；特定布局可按分组标题规范对齐）
- Validation Message（支持可选默认提示文案与报错红字共用同一槽位）
  - Placement：Below Container（左内边距 `--padding-field-x`，与框内文本左对齐）
  - Content：Optional（存在校验报错时以 `--color-danger-text` 覆盖默认 `--color-text-muted` 提示文案）
  - Reserved Lines：`1`
  - Wrapping：多行自然折行完整显示，不截断
- Container
  - Background：`--color-bg-control`
  - Border Color：`--color-border-control`
  - Radius：`--radius-field`
- Input
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-control`
  - Color：`--color-text-primary`
- Placeholder
  - Color：`--color-text-placeholder`

##### Sizes

- Height：`--height-field`
- Padding Inline：`--padding-field-x`
- Label to Container Gap：`--spacing-2`
- Container to Validation Message Gap：`--spacing-1`

##### States

- Empty
- Focused
  - Border Color：`--color-border-focus`
  - Border Width：`--border-width-focus`
- Filled
- Error
  - Border Color：`--color-danger-text`
- Focused Error
  - Border Color：`--color-danger-text`
- Disabled
  - Background：`--color-bg-disabled`
  - Border Color：`--color-border-disabled`
  - Text Color：`--color-text-disabled`

### C-01.2 Text Area

#### Shared

##### Anatomy

- Label（纵向排布时左内边距 `--padding-field-x`，与框内文本左对齐）
- Validation Message
  - Placement：Below Container（左内边距 `--padding-field-x`，与框内文本左对齐）
  - Content：Optional
  - Reserved Lines：`1`
  - Wrapping：多行自然折行完整显示，不截断
- Container
  - Background：`--color-bg-control`
  - Border Color：`--color-border-control`
  - Radius：`--radius-field`
- Multiline Input
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-control`
  - Color：`--color-text-primary`
- Insertion Point
  - Style：`1pt` square vertical bar
  - Color：`--color-text-primary`（Disabled：`--color-text-disabled`）
- Placeholder
  - Color：`--color-text-placeholder`
- Text Content Origin
  - Applies To：Placeholder, Insertion Point, First Text Line
  - Rule：Shared
- Vertical Scrollbar
  - Component：Scrollbar / Vertical
  - Visibility：Inherit Scrollbar Visibility

##### Sizes

- Height：由所在布局决定
- Padding Inline：`--padding-field-x`
- Padding Block：`10px`
- Label to Container Gap：`--spacing-2`
- Container to Validation Message Gap：`--spacing-1`

##### States

- Empty
- Focused
  - Border Color：`--color-border-focus`
  - Border Width：`--border-width-focus`
- Filled
- Error
  - Border Color：`--color-danger-text`
- Focused Error
  - Border Color：`--color-danger-text`
- Disabled
  - Background：`--color-bg-disabled`
  - Border Color：`--color-border-disabled`
  - Text Color：`--color-text-disabled`

### C-01.3 Search Field

#### Shared

##### Anatomy

- Container
  - Background：`--color-bg-control`
  - Border Color：`--color-border-control`
  - Border Width：`--border-width-control`
  - Radius：`--radius-search`
- Search Icon
  - Size：`--size-control-icon`
  - Color：`--color-text-secondary`
- Input
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-control`
  - Color：`--color-text-primary`
- Placeholder
  - Color：`--color-text-placeholder`
- Clear Action
  - Presence：Optional
  - Component：Icon Button
- Content Gap：`--spacing-2`

##### Sizes

- Height：`--height-control`
- Padding Inline：`--padding-control-x`

##### States

- Empty
- Focused Empty
  - Border Color：`--color-border-focus`
  - Border Width：`--border-width-focus`
- Filled
- Focused Filled
  - Border Color：`--color-border-focus`
  - Border Width：`--border-width-focus`
- Disabled
  - Background：`--color-bg-disabled`
  - Border Color：`--color-border-disabled`
  - Text Color：`--color-text-disabled`
  - Icon Color：`--color-text-disabled`

### C-01.4 Number Field

#### Shared

##### Anatomy

- Container
  - Background：`--color-bg-control`
  - Border Color：`--color-border-control`
  - Border Width：`--border-width-control`（Focused：`--border-width-focus`）
  - Radius：`--radius-field`
  - 内部无竖向分隔线
- Step Buttons（左侧 `minus`、右侧 `plus`）
  - Size：`--size-number-stepper-button`
  - Icon Size：`--size-number-stepper-icon`
  - Radius：`--radius-number-stepper-button`
  - Pointer：默认箭头；可用态不展示悬停 Tooltip
  - 步长：Playback `Auto Switch Gap` 为 `100`；Playback `Playback Speed Interval` 为 `0.05`；Playback `Seek Forward Interval` / `Seek Backward Interval` 与 Subtitle 全部 10 处数字设置项均为 `1`
  - 点击交互：鼠标左键点击 `−` / `+` 时先提交并规范化当前草稿后按步长增减数值，同时取消中间输入框聚焦（未聚焦时点击仅改值，不拉起聚焦）
- Numeric Input（固定宽度居中数字区）
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-control`
  - Color：`--color-text-primary`
  - Text Alignment：Center（始终在除右侧固定单位外的固定空间内水平居中；无单位的 `Blur` 在左右 `−` / `+` 按钮之间居中；聚焦、清空、连续键入多位数与步进均不改变宽度、不抖动）
  - Digit Style：Monospaced
  - Placeholder：None（删空后不显示灰色占位数字；首次安装默认初始值：`Auto Switch Gap` 为 `1000 ms`、`Seek Forward Interval` / `Seek Backward Interval` 为 `5 s`、`Playback Speed Interval` 为 `0.1 ×`、Subtitle `Size` 为 `70 px`）
  - Value Rule：整数项仅允许数字 `0-9`（输入或粘贴遇到换行符或 `.` 时在首个位置截断）；两位小数项 Playback `Playback Speed Interval`（`0.05 ~ 1`）允许数字 `0-9` 与最多 `1` 个 `.`（小数点后最多保留 `2` 位，按最短去尾零展示，遇到第 `2` 个 `.` 或换行符时在首个位置截断，仅按上下限钳制、不对手动输入值做 `0.05` 步长倍数对齐）；超出上限时立即钳制为上限值，为空（或仅剩 `.`）或低于下限时在失焦时分别恢复原值或钳制为下限值；不响应键盘 `↑` / `↓` 增减数值（Playback `Auto Switch Gap`：`0 ~ 10000`；Playback `Seek Forward Interval` / `Seek Backward Interval`：`1 ~ 60`；Playback `Playback Speed Interval`：`0.05 ~ 1`；Subtitle `Size`：`1 ~ 200`；`Letter Spacing` / `Line Spacing`：`0 ~ 100`；`Margin X` / `Margin Y`：`0 ~ 500`；`Outline Width` / `Blur` / `Shadow Offset`：`0 ~ 50`；`Background Opacity` / `Shadow Opacity`：`0 ~ 100`）
- Unit Label（固定右侧单位）
  - Presence：Optional
  - Placement：固定于中间区域右侧，距右侧 `+` 按钮留白 `--spacing-2`（不随输入位数增减移动）
  - Color：`--color-text-muted`
  - Current Value：`ms`、`s`、`×`、`px`、`%`（`Blur` 无单位）
- Middle Area Pointer：整个中间区域（含单位区，不含左右 `−` / `+` 按钮）显示 `I-beam` 指针，左键点击任意位置聚焦输入（点在数字区按点击位置落光标，点在单位区落至数字末尾）

##### Sizes

- Height：`--height-field`
- Outer Padding：`--padding-number-stepper`（含 `1px` 边框，框内四周留白 `2px`）
- Width：按 `2 × --padding-number-stepper` + `2 × --size-number-stepper-button` + `2 × --spacing-2` + 最大字符宽度（含小数点位）等宽数字实测宽 + 可选（`--spacing-1` + 单位实测宽）动态计算固定总宽

##### States

- Empty（无灰色占位数字）
- Focused
  - Border Color：`--color-border-focus`
  - Border Width：`--border-width-focus`
- Filled
- Step Buttons
  - Default：Background `Transparent`；Icon Color `--color-text-secondary`
  - Hover：Background `--color-bg-hover`
  - Pressed：Background `--color-bg-pressed`
  - Disabled（触及下限/上限或整个 Stepper 禁用）：Background `Transparent`；Icon Color `--color-text-disabled`（无 Hover / Pressed 底色）
- Error
  - Border Color：`--color-danger-text`
  - Border Width：`--border-width-control`
- Focused Error
  - Border Color：`--color-danger-text`
  - Border Width：`--border-width-control`
- Disabled（如 `Settings -> Playback` 中 `Auto Switch` 关闭时的 `Auto Switch Gap`，进入禁用态时自动提交草稿并失焦，整框悬停 1 秒展示禁用 Tooltip）
  - Background：`--color-bg-disabled`
  - Border Color：`--color-border-disabled`
  - Text / Unit / Icon Color：`--color-text-disabled`

### C-01.5 Shortcut Field

#### Shared

##### Anatomy

- Container
  - Background：Transparent
  - Border：None
  - Radius：`--radius-field`
- Keycap
  - Component：Keycap / Popover Surface
  - Placement：常态 Trailing；Recording 修饰键实时预览态 Leading
  - Gap：`--spacing-1`
  - 修饰键（按 `⌃ → ⌥ → ⇧ → ⌘` 顺序）与主键各占一个 Keycap
- Placeholder
  - Presence：仅 Recording 且当前未按住修饰键
  - Placement：Leading
  - Font Size：`--font-size-control`
  - Color：`--color-text-placeholder`
- Inline Clear
  - Component：Icon Button / Inline Clear
  - Presence：仅 Recording
  - Placement：Trailing
- Validation Message：同 Text Field；只在有提示时出现，不预留行

##### Sizes

- Width：`--width-shortcut-field`
- Height：`--height-field`
- Padding Inline：`--padding-field-x`

##### States

- Default
- Empty
  - 触发：快捷键默认无绑定或已清空
- Hover
  - Background：`--color-bg-hover`
  - 内部 Keycap 一并切换到 Hover
- Pressed
  - Background：`--color-bg-pressed`
  - 内部 Keycap 一并切换到 Pressed
- Recording
  - Background：`--color-bg-control`
  - Border Color：`--color-border-focus`
  - Border Width：`--border-width-focus`
  - 未按住 `⌃ / ⌥ / ⇧ / ⌘` 时左侧显示 Placeholder、右侧常显 Inline Clear；按住一个或多个修饰键尚未按下有效主键时（含进入录制前已按住修饰键，或中途按下被静默忽略的保留键后仍按住修饰键），左侧实时切换为按 `⌃ → ⌥ → ⇧ → ⌘` 顺序排列的当前修饰键 Keycap（右侧 Inline Clear 保持不变），随修饰键按住与松开实时增减，全部松开后立即退回 Placeholder，退出录制时清空预览态
- Error
  - 触发：快捷键冲突；Recording 时按下排除或保留键静默忽略，不触发 Error
  - Border Color：`--color-danger-text`
  - Border Width：`--border-width-control`

## 2.2 Selection Controls

### C-02.1 Checkbox

#### Shared

##### Anatomy

- Control
  - Shape：Circle
  - Rendering：Phosphor / Monochrome
  - Size：`--size-checkbox`
- Label
  - Presence：Optional

##### Sizes

- Control Size：`--size-checkbox`
- Symbol Size：Control Size

##### States

- Unchecked
  - Icon：`circle`
  - Control Color：`--color-border-checkbox`
  - 圆圈内部透明，透出所在表面
- Checked
  - Icon：`check-circle`（Fill）
  - Control Color：`--color-bg-checkbox-checked`
  - 勾为纯白色，外圈为 Control Color
- Indeterminate
  - Icon：`minus-circle`（Fill）
  - Control Color：`--color-bg-checkbox-checked`
  - 横线为纯白色，外圈为 Control Color
- Focused
  - Ring Color：`--color-focus-ring`
  - Ring Width：`--focus-ring-width`
  - Ring Offset：`--focus-ring-offset`
- Disabled
  - Control Color：`--color-text-disabled`
  - Label Color：`--color-text-disabled`

#### Variants

##### Table Selection Checkbox

- Hit Area：非 Select Mode 下为 Control 自身；Select Mode 下为 Containing Row（表头为整行 Table Header）
- Disabled：所在行为 Unavailable

##### Playback Selection Checkbox

- Hit Area：Entire Playback Cue Item
- Hover：None
- Focus Ring：None
- Control Size：`--size-playback-collage-checkbox`

##### Form Checkbox

- Hit Area：Control and Label
- Hover：None
- Focus Ring：None
- Label
  - Font Size：`--font-size-body`
  - Color：`--color-text-primary`
- Control to Label Gap：`--spacing-2`

### C-02.2 Switch

#### Shared

##### Anatomy

- Platform Native Switch
- Label
  - Presence：Optional

##### Sizes

- Platform Native

##### States

- Platform Native

### C-02.3 Color Well

#### Shared

##### Anatomy

- Trigger Button
  - 无外框圆角容器（Radius `--radius-control`），内嵌纯色块（Radius `--radius-settings-color-swatch`，内侧 `1px` 描边 `--color-settings-color-swatch-inner-stroke`）
- Preset Popover
  - 菜单式轻量浮层（Background `--color-bg-popover`，Border Color `--color-border-muted`，Radius `--radius-menu`，Shadow `--shadow-popover`），遵循菜单模态（与下拉菜单互斥、锁定窗口滚动、外部点击仅收起并收口色值且不穿透；打开时不自动聚焦输入框；点击面板内空白内边距取消输入框焦点并保持面板展开）
  - Preset Grid：`6×2` 无文字纯色块网格（无 Tooltip；单色块 Size `--size-settings-color-preset-swatch`，Radius `--radius-settings-color-swatch`，内侧 `1px` 描边 `--color-settings-color-swatch-inner-stroke`，外侧预留无障碍光圈槽位且整槽可点击；点击立即生效、取消输入框焦点并保持面板展开）
  - Hex Input（容器同 Text Field，位于网格下方）
    - Preview Swatch：Size `--size-settings-color-swatch`，Radius `--radius-settings-color-swatch`，内侧 `1px` 描边 `--color-settings-color-swatch-inner-stroke`
    - Prefix：固定显示 `#`，`--color-text-muted`，不可编辑，与输入文本间距 `--gap-settings-color-prefix`
    - Value：仅允许 `0-9`、`A-F`（自动转大写，最多 6 位；满 6 位且无选区时拦截继续输入与粘贴，有选区时仅按剩余可用位数替换）；粘贴自动剥离 `#` 并在首个换行符或 `.` 处截断；满 6 位即时生效，失焦或收起面板时 3 位保持原样生效、4~5 位取前 3 位生效、0~2 位恢复原值，回车无动作

##### Sizes

- Trigger Width：`--width-settings-color-trigger`
- Trigger Height：`--height-field`
- Trigger Padding：`--spacing-1`
- Popover Padding：Top / Inline `--spacing-3`，Bottom `--spacing-4`
- Preset Grid Gap：`--spacing-1`
- Preset Grid to Hex Input Gap：`--spacing-2`
- Hex Input Height：`--height-field`，左右各内缩 `--spacing-1`，Padding Inline `--padding-field-x`，Swatch 与 `#` 间距 `--spacing-2`

##### Placement

- 默认挂靠在 Trigger 正下方并右对齐（间距 `--spacing-1`）；可视区域下方空间不足时自动翻转至 Trigger 上方展开，距可视区边缘保留 `--spacing-2` 安全内距

##### States

- Trigger
  - Default：Background `transparent`，Border `None`
  - Hover / Open：Background `--color-bg-hover`，Border `None`
  - Pressed：Background `--color-bg-pressed`，Border `None`
  - Focused：标准外圈无障碍光圈
- Preset Swatch
  - Default（无 Hover 与 Pressed 外观变化）
  - Selected（匹配当前色值，含等价 3 位简写）：外围 `--width-settings-color-swatch-selected-ring` 中性灰光圈 `--color-settings-color-swatch-selected-ring`
  - Focused：标准外圈无障碍光圈（落在已选色块上时直接替换隐藏中性灰光圈）

### C-02.4 Segmented Control

#### Shared

##### Anatomy

- Container
  - Background：`--color-bg-control`
  - Border Color：`--color-border-control`
  - Border Width：`--border-width-control`
  - Radius：`--radius-control`
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-segmented-control`
  - Font Weight：`--font-weight-control`

##### Sizes

- Height：`--height-segmented-control`
- Padding：`--padding-segmented-control`
- Option Gap：`--gap-segmented-control`
- Option Width：各选项等宽，为最长选项文字的宽度加两侧各一个 `--padding-control-x`

##### States

- Unselected
  - Label Color：`--color-text-primary`
- Selected
  - Background：`--color-segmented-control-selected-bg`
  - Radius：`--radius-control` 减 `--padding-segmented-control`
  - Label Color：`--color-segmented-control-selected-content`
- Hover：None

### C-02.5 Filter Chip

#### Shared

##### Anatomy

- Container
  - Radius：`--radius-control`
  - Border Width：`--border-width-control`
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-body`
  - 单行，超出时尾部省略号
- Count
  - Font Size：`--font-size-caption`
  - Placeholder：计数未知时为静止的圆角块，Width `--width-filter-chip-count-placeholder`，Height `--height-filter-chip-count-placeholder`，Color `--color-border-control`
- Content Gap：`--spacing-2`

##### Sizes

- Height：`--height-filter-chip`
- Max Width：`--max-width-filter-chip`
- Padding Inline：`--padding-control-x`

##### Interaction

- 点击切换选中
- 不获得焦点

##### States

- Default
  - Background：`--color-bg-control`
  - Border Color：`--color-border-control`
  - Label Color：`--color-text-primary`
  - Count Color：`--color-text-secondary`
- Hover
  - 未选中时：Background `--color-bg-hover`，Border Color `--color-border-control-hover`
  - 已选中时：Background `--color-filter-chip-selected-bg-hover`，Border Color `--color-filter-chip-selected-content`
- Pressed
  - 未选中时：Background `--color-bg-pressed`，Border Color `--color-border-control-hover`
  - 已选中时：Background `--color-filter-chip-selected-bg-pressed`，Border Color `--color-filter-chip-selected-content`
- Selected
  - Background：`--color-filter-chip-selected-bg`
  - Border Color：`--color-filter-chip-selected-content`
  - Label Color：`--color-filter-chip-selected-content`
  - Count Color：`--color-filter-chip-selected-content`

## 2.3 Buttons

### C-03.1 Button

#### Shared

##### Anatomy

- Container
  - Radius：`--radius-control`
- Leading Icon
  - Presence：Optional
  - Size：`--size-button-icon`
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-control`
  - Font Weight：`--font-weight-control`
- Content Gap：`--spacing-2`

##### Sizes

- Height：`--height-control`
- Padding Inline：`--padding-control-x`

##### States

- Default
- Hover
- Pressed
- Focused
  - Ring Color：`--color-focus-ring`
  - Ring Width：`--focus-ring-width`
  - Ring Offset：`--focus-ring-offset`
- Disabled

#### Variants

##### Neutral

- Default
  - Background：`--color-bg-control`
  - Border Color：`--color-border-control`
  - Label Color：`--color-text-secondary`
  - Icon Color：`--color-text-secondary`
- Hover
  - Background：`--color-bg-hover`
  - Border Color：`--color-border-control-hover`
- Pressed
  - Background：`--color-bg-pressed`
  - Border Color：`--color-border-control-hover`
- Open
  - 触发：挂靠的菜单或面板打开，或按钮所控的模式开启
  - Background：`--color-bg-hover`
  - Border Color：`--color-border-control-hover`
  - Label Color：`--color-text-secondary`
  - Icon Color：`--color-text-secondary`
- Focused
  - Border Color：`--color-border-focus`
- Disabled
  - Background：`--color-bg-disabled`
  - Border Color：`--color-border-disabled`
  - Label Color：`--color-text-disabled`
  - Icon Color：`--color-text-disabled`

##### Cover Summary

- Usage：Cover Summary Resume or Play Action
- Default
  - Background：`--color-cover-summary-text` with `--opacity-cover-summary-button-bg`
  - Border Color：`--color-cover-summary-text` with `--opacity-cover-summary-button-border`
  - Label Color：`--color-cover-summary-text`
  - Icon Color：`--color-cover-summary-text`
- Hover / Open
  - Background：`--color-cover-summary-text` with `--opacity-cover-summary-button-bg-hover`
- Pressed
  - Background：`--color-cover-summary-text` with `--opacity-cover-summary-button-bg-pressed`
- Focused
  - Ring Color：`--color-player-focus-ring`
  - Ring Width：`--focus-ring-width`
  - Ring Offset：`--focus-ring-offset`
- Disabled
  - Opacity：`--opacity-cover-summary-button-disabled`

##### Primary

- Default
  - Background：`--color-primary-button-bg`
  - Border：None
  - Label Color：`--color-primary-button-text`
  - Icon Color：`--color-primary-button-text`
- Hover
  - Background：`--color-primary-button-bg-hover`
- Pressed
  - Background：`--color-primary-button-bg-pressed`
- Disabled
  - Background：`--color-bg-disabled`
  - Label Color：`--color-text-disabled`
  - Icon Color：`--color-text-disabled`

##### Destructive

- Default
  - Background：`--color-bg-control`
  - Border Color：`--color-danger-border`
  - Label Color：`--color-danger-text`
  - Icon Color：`--color-danger-text`
- Hover
  - Background：`--color-danger-bg-hover`
  - Border Color：`--color-danger-border-hover`
- Pressed
  - Background：`--color-danger-bg-pressed`
  - Border Color：`--color-danger-border-hover`
- Focused
  - Border Color：`--color-border-focus`
- Disabled
  - Background：`--color-bg-disabled`
  - Border Color：`--color-border-disabled`
  - Label Color：`--color-text-disabled`
  - Icon Color：`--color-text-disabled`

### C-03.2 Icon Button

#### Shared

##### Anatomy

- Container
  - Radius：Size Variant
  - Border：None
- Icon
  - Size：Size Variant

##### Sizes

- Default
  - Width：`--size-icon-button`
  - Height：`--size-icon-button`
  - Radius：`--radius-control`
  - Icon Size：`--size-control-icon`
- Inline Clear
  - Width：`--size-inline-clear-button`
  - Height：`--size-inline-clear-button`
  - Radius：`--radius-inline-clear-button`
  - Icon Size：`--size-inline-clear-icon`
- Dialog Close
  - Width：`--size-dialog-close-button`
  - Height：`--size-dialog-close-button`
  - Radius：`--radius-dialog-close-button`
  - Icon Size：`--size-dialog-close-icon`

##### Surface Hover & Pressed

| 所在表面 | Surface Hover | Surface Pressed |
| --- | --- | --- |
| `--color-bg-surface` | `--color-bg-hover` | `--color-bg-pressed` |
| `--color-table-bg`（普通与设置分组卡片） | `--color-bg-hover` | `--color-bg-pressed` |
| `--color-table-bg` / `--color-row-hover` / `--color-table-row-hover`（File、Task 卡片与表格行右侧 `dots-three`） | `--color-row-selected` | `--color-row-action-bg-pressed` |
| `Cover`（封面右下角 `dots-three`，基底色同 `--color-library-time-badge-bg`） | `--opacity-library-cover-action-bg-hover` | `--opacity-library-cover-action-bg-pressed` |
| `--color-bg-dialog` | `--color-bg-hover` | `--color-bg-pressed` |
| `--color-subtitle-focus-overlay-bg` | `--color-overlay-surface-shortcut-button-bg-hover` | `--color-overlay-surface-shortcut-button-bg-pressed` |
| `--color-bg-popover` | `--color-popover-surface-shortcut-button-bg-hover` | `--color-popover-surface-shortcut-button-bg-pressed` |
| `--color-player-topbar-gradient-start` | `--color-player-control-bg-hover` | `--color-player-control-bg-pressed` |

##### States

- Default
  - Background：Transparent；在 `Cover` 上为 `--color-library-time-badge-bg` 基底色配合 `--opacity-library-cover-action-bg`
  - Icon Color：`--color-text-secondary`；在 `--color-player-topbar-gradient-start` 上为 `--color-player-text-primary`；在 `Cover` 上为 `--color-library-time-badge-text`
- Hover
  - Background：Surface Hover
- Pressed
  - Background：Surface Pressed
- Open
  - 触发：挂靠的菜单、面板或窗口打开，或按钮所控的模式开启
  - Background：Surface Hover
  - Icon Color：与 Default 保持一致
- Focused
  - Ring Color：`--color-focus-ring`；在 Player Chrome 上为 `--color-player-focus-ring`；在 `Cover` 上为 `--color-library-cover-action-focus-ring`（外侧紧贴 `1px` `--color-library-cover-action-focus-ring-backing` 暗衬圈）
  - Ring Width：`--focus-ring-width`
  - Ring Offset：`--focus-ring-offset`；在 `Cover` 上为 `0px`
- Disabled
  - Background：Transparent
  - Icon Color：`--color-text-disabled`；在 `--color-player-topbar-gradient-start` 上为 `--color-player-text-tertiary`

#### Variants

##### Task Entry

- Usage：App Topbar（`L-01.2`）、Player Topbar（`L-07.1`）与 Playback Topbar（`L-08.2`）的任务面板入口按钮，将「任务进行中」与「未查看已结束任务数」解耦呈现
- Icon：`task-list`（`--size-control-icon`）
- Trailing Count Badge：`Information Badge / Task Count Badge` 上标规格（未读已结束任务总数为 0 时隐藏；有未读时左沿位于 `task-list` 方框可见墨迹右外沿右侧 `--gap-task-entry-badge-x` 处且不压断框线，顶边位于按钮顶边下方 `--inset-task-count-badge-superscript-top` 处，按钮右侧留白为 `--spacing-1`）
- Running Progress Bar（仅存在正在运行的任务时显示）：
  - Placement：图标方框可视底沿下方 `--gap-task-entry-icon-to-progress` 处始终严格相对 `21px` 任务图标水平居中（不随右侧胶囊偏心），图标大小、图标位置与右上角数字胶囊位置均不发生垂直跳动
  - Size：宽 `--width-task-entry-progress-bar`，高 `--height-task-entry-progress-bar`（含 `--border-width-control` 全圆角胶囊描边外框，框内背景透明）
  - Color：外框与填充统一跟随按钮当前态的 Icon Color（Workbench 顶栏与 Playback Overlay 顶栏为 `--color-text-secondary`、Disabled 为 `--color-text-disabled`；Player Topbar 顶栏为 `--color-player-text-primary`、Disabled 为 `--color-player-text-tertiary`）
  - Determinate / Indeterminate：确定进度任务进入运行即在 `0%` 呈现空心进度框并按运行中任务均值自左向右填充；仅不确定进度任务运行时，宽占槽内宽 `44%` 的实心胶囊滑块以 `--duration-task-entry-progress-indeterminate`（`ease-in-out`）循环往复移动（Player HUD 隐藏时暂停；业务聚合口径见 [`Library and File.md`](../workbench/Library%20and%20File.md) 第 5 节）
- Running Extension & Hit Area：进行中态下按钮顶边与 `32px` 同排按钮齐平，仅底边向下延展至 `--height-task-entry-button-running`（外布局高度与 Tooltip 定位锚点仍锁死为 `--size-icon-button`，与相邻顶栏按钮的 Tooltip 保持同一垂直基准线）；`Hover`、`Pressed`、`Open` 背景、点击热区与键盘/手柄无障碍外圈光圈均按延展后的圆角矩形绘制，且光圈完整留在 `45px` 顶栏高度内不被底边裁切

### C-03.3 Shortcut Action Button

#### Shared

##### Anatomy

- Container
  - Background：Transparent
  - Border：None
  - Radius：`--radius-chip`
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-body`
  - Font Weight：`--font-weight-control`
  - Color：`--color-text-muted`
- Keycap：Keycap
- Content Gap：`--spacing-2`（多个 Keycap 之间为 `--spacing-1`）

##### Sizes

- Padding Inline：`--spacing-3`
- Padding Block：`--spacing-1`

##### Interaction

- 点击执行的动作与 Keycap 所示按键相同

##### States

- Default
- Hover
  - 内部 Keycap 一并切换到 Hover
- Pressed
  - 内部 Keycap 一并切换到 Pressed
- Open
  - 触发：挂靠的菜单打开
  - 外观与 Hover 相同

#### Variants

##### Overlay Surface

- Surface：`--color-subtitle-focus-overlay-bg`
- Keycap：Keycap / Overlay Surface
- Hover
  - Background：`--color-overlay-surface-shortcut-button-bg-hover`
- Pressed
  - Background：`--color-overlay-surface-shortcut-button-bg-pressed`

##### Popover Surface

- Surface：`--color-bg-popover`；Command Panel 为 `--color-bg-dialog`
- Keycap：Keycap / Popover Surface
- Hover
  - Background：`--color-popover-surface-shortcut-button-bg-hover`
- Pressed
  - Background：`--color-popover-surface-shortcut-button-bg-pressed`

## 2.4 Menus

### C-04.1 Menu

#### Shared

##### Anatomy

- Container
  - Background：`--color-bg-popover`；在 Player Chrome 上为 `--color-player-menu-bg`
  - Border Color：`--color-border-muted`；在 Player Chrome 上无边框（`None`）
  - Radius：`--radius-menu`
  - Shadow：`--shadow-popover`；在 Player Chrome 上为 `--shadow-player-overlay`
- Item Stack
- Vertical Scrollbar
  - Presence：Content Overflow
  - Component：Scrollbar / Vertical
  - Placement：位于 Item Stack 之外，与 Item Stack 相距 `--padding-menu`，与菜单边缘相距 `--gap-menu-scrollbar-outer`；出现时菜单加宽，Item Stack 宽度不变

##### Sizes

- Padding：`--padding-menu`
- Max Height：自然高度、`--max-height-menu`、所属边界容器（Dropdown Menu 为展开一侧）的可用高度，三者取小
- Menu Item 的 Radius 等于 `--radius-menu` 减 `--padding-menu`

##### Placement

- Anchor：由按钮弹出时挂靠该按钮，由右键弹出时挂靠右键点中的内容
- Direction：垂直方向默认朝下（距锚点 `--spacing-1`），下方空间不足且上方空间充足时朝上，上下单侧均不足但边界容器总高度足够时保持完整高度沿容器边界贴边平移；水平方向默认左对齐锚点向右展开，右侧空间不足且左侧空间充足时水平镜像翻转并右对齐锚点向左展开，两侧均不足时贴边平移（垂直贴边平移导致按钮菜单与触发按钮纵向重叠时，菜单水平避让至按钮侧边）
- 方向与高度在弹出瞬间确定一次，之后随挂靠对象平移，不再重新计算
- 封面卡片、File 卡片及 Workbench 表格行菜单（含二级菜单）以所在页面/浮层可视区域为边界（表格行菜单可跨越表格外框、页边距、表头与页面头部区域），Task 卡片菜单以任务面板列表可视区域为边界；四处菜单及表格二级菜单距边界容器四周均保留 `--spacing-2` 安全内距
- Player Subtitle Menu、Player Speed Menu、Player More Menu 及其二级菜单以播放页顶栏与底栏按钮之间的区域为边界

##### States

- Closed
- Open
  - Hover（合并键盘/手柄选中）：鼠标打开时无默认高亮项，键盘快捷键、无障碍触发或手柄打开时自动高亮第 1 个可用项并抑制静止指针 Hover 直至鼠标实际移动（详见 [`UI Interaction Rules.md` §4.1](UI%20Interaction%20Rules.md)）；指针悬停与键盘/手柄方向移动共用同一高亮状态并统一呈现 Hover 样式（滚动期间按 `300ms` 防抖，键盘/手柄移动高亮后抑制指针 Hover 直至鼠标实际移动）；无高亮项时按上高亮末项、按下高亮首项、按回车不响应；包含 Radio Menu Item 的菜单内容超出可用高度出现滚动条时，鼠标打开且存在 Checked 项则在打开瞬间无动画将该 Checked 项尽量置于菜单可视区垂直居中位置（靠近首尾时贴顶或贴底钳制，不带动外部页面滚动），键盘/无障碍/手柄打开则停在顶部以完整露出第 1 个高亮项；仅当菜单内容超出可用高度出现滚动条且初始高亮项或键盘/手柄导航后的高亮项未完整位于上下 `--padding-menu` 安全内边距以内时，菜单最小滚动使其完整可见并距菜单上下边缘保留 `--padding-menu` 间距（行高接近或超出视口高度时按剩余空间对称夹紧，不带动画；未出现滚动条或高亮项已满足该安全间距时菜单保持静止）；指针悬停不触发自动滚动；菜单项按住左键滑动时高亮实时跟随落点切换、移出清空，仅拖回起手项松手执行并关闭，在非起手项或菜单外松手不执行且保持打开（拖菜单滚动条滑块或 `Open` 态挂靠触发按钮均不联动菜单高亮，详见 [`UI Interaction Rules.md` §3](UI%20Interaction%20Rules.md)）
  - Modality：同一层级同一时刻最多只能有一个打开的菜单；打开期间挂靠对象处于 `Open` 态（菜单与挂靠对象高亮底色共同构成 `Open` 态表现），下层不出现任何 Hover 或选中的视觉变化；下层原有的焦点在菜单打开时取消（普通下拉菜单与右键菜单保留已有只读文字选区；按键与快捷键模态拦截及 `Playback Footer` 双菜单互切规则详见 [`UI Interaction Rules.md` §3](UI%20Interaction%20Rules.md)）；菜单关闭后挂靠对象立即退出 `Open` 态（收起菜单并清除高亮底色），同时按 [`UI Interaction Rules.md` §2.4](UI%20Interaction%20Rules.md) 解除冻结并立即按当前指针位置重算露出层 Hover 与指针样式；右键点中同一层另一个带右键菜单的对象时，先关闭旧菜单（原挂靠对象同步退出 `Open` 态并清除高亮）、解除冻结并重算 Hover，再弹出新菜单

#### Variants

##### Dropdown Menu

- Direction：严格在触发按钮正下方或正上方展开（距按钮 `--spacing-1`，距所属可视边界四周保留 `--spacing-2` 安全内距；特殊固定朝下布局按所属页面规则）；默认朝下，下方可用高度不足以容纳完整高度（自然高度与 `--max-height-menu` 取小）且上方空间充足时朝上，上下单侧均不足时取可用空间较大的一侧展开（相等时朝下）并将 Max Height 收缩为该侧可用高度，不纵向覆盖触发按钮，也不水平避让至按钮左右侧

##### Context Menu & Action More Menus

- Item：Menu Item / Action Menu Item、Destructive Menu Item、Submenu Trigger
- 分组排布通则：被动查看/播放与定位操作在上、主动修改操作在下、破坏性移除操作（`Destructive Menu Item`）单独置底，分组间以 `Menu Divider` 分隔；后台索引或移除任务运行期间，被动操作（`Play` / `Resume`、`Reveal in Finder`、`Get Info`、`View in Files`、`View in Library`、`Go to Excerpt List`）均保持可用
- Workbench `Recent -> Videos` 与 `Library` 二级视频卡片菜单：Play / Resume、Reveal in Finder、View in Files、Get Info；Menu Divider；Edit Cover、Mark as Finished、Mark as Unwatched、Mark as Watching
- Workbench `Library` 一级文件夹卡片菜单：Play / Resume、Reveal in Finder、View in Files、Get Info；Menu Divider；Edit Cover、Mark All as Finished、Mark All as Unwatched、Mark All as Watching
- Workbench `Library` 二级 `Cover Summary` `More` 菜单：Get Info；Menu Divider；Edit Cover、Mark All as Finished、Mark All as Unwatched、Mark All as Watching
- Workbench `Recent -> Excerpt Lists` 卡片菜单：Play / Resume（无有效台词时为 Disabled `Play`）、Go to Excerpt List；Menu Divider；Edit Excerpt List；Menu Divider；Delete Excerpt List（Destructive）
- Workbench `Excerpt` 一级卡片菜单：Play / Resume（无有效台词时为 Disabled `Play`）；Menu Divider；Edit Excerpt List；Menu Divider；Delete Excerpt List（Destructive）
- Workbench `Excerpt` 二级 `Cover Summary` `More` 菜单：Edit Excerpt List；Menu Divider；Delete Excerpt List（Destructive）
- Workbench `File` 一级根目录卡片菜单：Reveal in Finder、View in Library（仅根目录自身直属含已配对入库视频时显示）、Get Info；Menu Divider；Index Folder、Rename Folder；Menu Divider；Remove Folder（Destructive）
- Workbench `File` 二级子文件夹卡片菜单：Reveal in Finder、View in Library、Get Info；Menu Divider；Rename Folder
- Workbench `File` 二级直属与三级单集视频/字幕行菜单：Play / Resume、Reveal in Finder、View in Library、Get Info；Menu Divider；Rename Files
- Workbench Search 表格行菜单：Play、Reveal in Finder、Save to Excerpt List；Menu Divider；Copy Cue Text、Copy Cue Group Text、Copy Cue Deep Link、Copy Cue Group Deep Link
- Workbench Excerpt 表格行菜单：Play、Reveal in Finder；Menu Divider；Copy Cue Text、Copy Cue Group Text、Copy Cue Deep Link、Copy Cue Group Deep Link；Menu Divider；Move to、Duplicate to；Menu Divider；Remove Cue
- `Playback Footer` 台词界面（`Playback Current`、`Playback Subtitle Playlist`、`Command Panel -> Search Results`）`More` 菜单（右侧均带快捷键键帽）：Reveal in Finder；Menu Divider（随 Reveal in Finder 一并显隐）；Copy Cue Text、Copy Cue Group Text（`Playback Current` 固定不显示）、Copy Cue Deep Link、Copy Cue Group Deep Link（`Playback Current` 固定不显示）
- `Playback Footer` 视频界面（`Playback Video Playlist`、`Command Panel -> Recent Videos`）`More` 菜单（卡片自身无 `...` 按钮与右键菜单，菜单项右侧均带快捷键键帽）：Reveal in Finder、Get Info；Menu Divider；Edit Cover、Mark as Finished、Mark as Unwatched、Mark as Watching
- `Playback Footer` `Command Panel -> Recent Excerpt Lists` `More` 菜单（卡片自身无 `...` 按钮与右键菜单）：Edit Excerpt List（带快捷键键帽）；Menu Divider；Delete Excerpt List（Destructive，不设快捷键）
- Reveal in Finder 只在本地项目的菜单中出现（远程项目隐藏该项；Excerpt 表格本地失效行同样保持可用）；Copy Cue Group Text 与 Copy Cue Group Deep Link 均只在开启 `Show Cue Group` 且当前条目实际存在 `Cue Group Text` 时出现（`Playback Current` 固定不显示；Excerpt 表格已失效行满足该条件时同样出现且不置灰，其中 Copy Cue Group Text 触发时仅复制 `Cue Group Text` 本身，Copy Cue Group Deep Link 在条目位于媒体库中时仅复制附加台词组各自的深度链接［均不含主字幕］、已不在媒体库中时拦截并提示 `Cue Not in Library`）

##### Player Subtitle Menu

- Surface：Player Chrome
- Width：自然宽度、`--max-width-player-audio-track-menu`、可用空间，三者取小；出现 Vertical Scrollbar 时总宽仍不超出可用空间，空间不足时 Item Stack 变窄
- Structure：视频匹配的字幕按 Data 中的字幕顺序排列，末尾是 Menu Divider 与 `Off` 项
- Item：Menu Item / Radio Menu Item；名称完整显示，超出宽度时换行，Selection Indicator 对齐名称首行
- 名称：按单集公共名称规则提取当前视频与全部匹配字幕的无歧义公共名称后，每条字幕剩余的带前导 `.` 后缀（`1`～`3` 级，例如 `.srt`、`.sc.ass`、`.scjp copy 2.srt`、`.1080p.zh.srt`）
- Checked：字幕开启时勾选当前字幕，字幕关闭时勾选 `Off`

##### Player Speed Menu

- Surface：Player Chrome
- Item：Menu Item / Radio Menu Item
- Options：`0.25×`、`0.5×`、`0.75×`、`1×`、`1.25×`、`1.5×`、`1.75×`、`2×`、`3×`
- Checked：当前生效倍速匹配预设项时勾选该项；处于非预设倍速（如 `1.1×`）时无勾选项

##### Player More Menu

- Surface：Player Chrome
- Item：Menu Item / Submenu Trigger：Audio Track

### C-04.2 Submenu

#### Shared

##### Anatomy

- Trigger：Menu Item / Submenu Trigger
- Menu Surface：Menu

##### Placement

- 默认顶边相对于父菜单 Trigger 顶边向上偏移 `--padding-menu`，使二级菜单第 1 项与父菜单 Trigger 水平齐平；超出所属边界容器（含安全内距）顶底时沿边界贴边夹紧，总高不足时收缩高度并纵向滚动

##### States

- Closed
- Open
  - 当前无已展开二级菜单时，指针进入可用 Trigger（含菜单项按住左键拖动途经）立即点亮该 Trigger 的 Hover，并在该 Trigger 内持续停留满 `100ms` 未移出时展开二级菜单（未满 `100ms` 移出，或计时期间发生键盘/手柄移动高亮及关闭菜单时立即取消待展开计时）；已有二级菜单处于展开态且指针不在直通走廊与斜穿梯形保护内时，指针移入同一父菜单的另一个可用 Trigger 则 `0ms` 立即收起前一个并展开后一个
  - 点击 Trigger、键盘右方向键与回车/空格（及手柄对应按键）立即取消待展开计时并 `0ms` 展开；展开时父菜单 Trigger 保持高亮，二级菜单内部在鼠标悬停或点击展开时初始无默认高亮项、在键盘或手柄展开时自动高亮第 1 个可用项；展开后指针移动之前，二级菜单不因指针关闭或切换；按左方向键收起二级菜单后高亮保持在父菜单 Trigger 上
  - 直通走廊与 Safe Area（仅在二级菜单展开期间生效）：① 水平直通走廊——水平从父 Trigger 高亮框近侧边缘（向内重叠 `1px`）连续延伸至二级菜单近侧边缘（向内重叠 `1px`），垂直严格限制在父 Trigger 自身顶底高度范围内（仅覆盖该 Trigger 正近侧的 `--padding-menu` 桥接内边距与两菜单水平间隙，不含上方或下方其它行侧边的内边距），指针位于其中时无条件保持二级菜单展开与父 Trigger 高亮（不受减速、停顿或该格内微幅移动影响）；② 斜穿梯形 Safe Area——指针离开 Trigger 与直通走廊时，以 Trigger 近侧离开点微退并上下张开缓冲宽度作为近端边，与二级菜单近侧边缘上下两端围成的四点梯形区域；指针在梯形内朝二级菜单一侧移动（从直通走廊纵向滑出时须具备朝向二级菜单的实际水平位移分量，其余情况纯纵向移动沿用上一次水平朝向）、速度 `≥ 0.1 px/ms`（`100 px/s`）且连续静止未满 `50ms` 时保持二级菜单展开与父 Trigger 高亮，途经的父菜单 Menu Item 不取得高亮，也不展开各自的二级菜单
  - 当指针不位于父 Trigger、直通走廊及二级菜单内，且不满足上述斜穿梯形保持条件（含移出梯形、水平反向折返、从直通走廊纯纵向滑入上下空白内边距、在梯形内减速至 `< 0.1 px/ms` 或停止移动满 `50ms`）时，立即按实时落点结算：落在父菜单其它可用普通项上时立即收起二级菜单、清除原父 Trigger 高亮并点亮该项 Hover；落在另一可用 Trigger 上时立即切换展开其二级菜单；落在父菜单禁用项、Menu Divider、父菜单非桥接边缘空白内边距（含父 Trigger 上下方侧边及顶/底/远侧空白内边距），或位于主菜单与二级菜单外框之外时，立即收起二级菜单并清除原父 Trigger 高亮（父菜单无任何高亮项）
- Hover
- Disabled

#### Variants

##### Excerpt Destination Submenu

- Structure：Excerpt List 项依次排列，末尾是 Menu Divider 与 New Excerpt List 项；没有列表项时不显示 Divider
- 列表项实时按当前 Excerpt 一级界面选中的排序方式排列（不受 Excerpt 一级界面搜索框临时过滤词的影响，详见 [`Excerpt and Export.md` §1](../workbench/Excerpt%20and%20Export.md)）
- 由 Move to 与 Duplicate to 展开时不含当前所在的列表；由 Save to Excerpt List 展开时含全部列表
- 也由 Playback Footer 的 Save to Excerpt List 按钮，以及 Search / Excerpt Toolbar（Select Mode）的 Save to Excerpt List、Move to、Duplicate to 按钮直接弹出，挂靠对应按钮，内容与表格行菜单的同名项相同
- Item：Menu Item / Action Menu Item，均不带 Leading Icon

##### Audio Track Submenu

- Surface：Player Chrome
- Width：自然宽度、`--max-width-player-audio-track-menu`、展开一侧的可用空间，三者取小；出现 Vertical Scrollbar 时总宽仍不超出展开一侧的可用空间，空间不足时 Item Stack 变窄
- Direction：默认朝右；右侧空间不足时朝左；两侧都不足时取空间较大的一侧
- 由 Player More Menu 的 Audio Track 展开
- Structure：视频的音轨按文件中的顺序排列；视频没有音轨时显示单个 Disabled 项 `No Audio Tracks`（不预留左侧勾选槽位）
- Item：Menu Item / Radio Menu Item；名称完整显示，超出宽度时换行，Selection Indicator 对齐名称首行
- 名称：`#序号 语言, 标题, 编码, 声道`，缺少的部分省略
- Checked：当前音频源

### C-04.3 Menu Item

#### Shared

##### Anatomy

- Container
- Leading Slot
  - Presence：Optional
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-control`
- Trailing Slot
  - Presence：Optional
- Content Gap：`--spacing-2`

##### Sizes

- Padding Inline：`--padding-menu-item`；Trailing Slot 为图标时该侧减 `2px`

##### States

- Default
  - Label Color：`--color-text-primary`；在 Player Chrome 上为 `--color-player-text-primary`
  - Icon Color：`--color-text-primary`；在 Player Chrome 上为 `--color-player-text-primary`
- Hover
  - Background：`--color-bg-hover`（Player Chrome 表面为 `--color-player-menu-item-hover-bg`；弹出菜单与二级菜单中鼠标悬停与键盘/手柄高亮统一使用此状态，右侧 Shortcut Keycap 同步切换为 Hover 背景）
- Selected（仅 Command Panel Root 选项使用）
  - Background：`--color-menu-item-selected-bg`
  - 与 Hover 同时落在该项时只显示 Selected 背景，不叠加
- Focused（弹出菜单、二级菜单项与 Command Panel Root 选项）
  - Inset Ring Color：`--color-focus-ring`；在 Player Chrome 上为 `--color-player-focus-ring`
  - Inset Ring Width：`--focus-ring-width`（紧贴圆角内沿向内绘制，向外零扩张）
- Disabled
  - Label Color：`--color-text-disabled`；在 Player Chrome 上为 `--color-player-text-tertiary`
  - Icon Color：`--color-text-disabled`；在 Player Chrome 上为 `--color-player-text-tertiary`

#### Variants

##### Action Menu Item

- Leading Slot：Icon / Empty
- Trailing Slot：Shortcut（`Keycap / Popover Surface`，修饰键按 `⌃ → ⌥ → ⇧ → ⌘` 顺序与主键各占一个独立 Keycap，间距 `--spacing-1`；快捷键已清空、同界面冲突失效或不设快捷键时不显示） / Empty
- Height：`--height-action-menu-item`
- Radius：`--radius-action-menu-item`

##### Radio Menu Item

- Leading Slot：Selection Indicator
- Indicator Slot：Always Reserved
- Checked：Indicator Visible，不带常驻底色
- Unchecked：Indicator Hidden
- Hover：背景按 Menu Item 的 Hover，可与 Checked 落在不同项
- Height：`--height-select-menu-item`
- Radius：`--radius-select-menu-item`

##### Destructive Menu Item

- Leading Slot：Icon / Empty
- Trailing Slot：Shortcut（同 `Action Menu Item`） / Empty
- Default
  - Label Color：`--color-danger-text`
  - Icon Color：`--color-danger-text`
- Hover
  - Background：`--color-danger-bg-hover`（右侧 Shortcut Keycap 同步切换为 Hover 背景）
- Disabled
  - Label Color：`--color-text-disabled`
  - Icon Color：`--color-text-disabled`

##### Submenu Trigger

- Leading Slot：Icon，各 Submenu Trigger 共用同一个右箭头图标
- Trailing Slot：Submenu Indicator，宽度按图形本身，不留左右空白

### C-04.4 Menu Divider

#### Shared

##### Anatomy

- Divider
  - Color：`--color-border-divider`；在 Player Chrome 上为 `--color-player-menu-divider`

##### Sizes

- Inset Inline：`--inset-menu-divider`，两端与 Menu Item 的内容对齐
- Margin Block：`--gap-menu-divider`

##### States

## 2.5 Navigation

### C-05.1 Sidebar

#### Shared

##### Anatomy

- Surface
  - Background：`--color-app-sidebar-bg`
- Scroll Region
  - Scrollbar：Scrollbar / Vertical

##### Sizes

##### States

- Default
- Scrolling

### C-05.2 Sidebar Toggle

#### Shared

##### Anatomy

- Container：Icon Button
- Icon：`sidebar-simple`

##### Sizes

- Width：`--size-icon-button`
- Height：`--size-icon-button`
- Icon Size：`--size-control-icon`

##### States

- Default
- Hover
- Pressed
- Focused

### C-05.3 Sidebar Item

#### Shared

##### Anatomy

- Container
  - Radius：`--radius-app-sidebar-item`
- Leading Icon Slot
  - Presence：Optional
  - Size：`--size-app-sidebar-item-icon`
  - Glyph Alignment：Center
- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-app-sidebar-item`
- Content Gap：`--spacing-3`

##### Sizes

- Height：`--height-app-sidebar-item`
- Padding Inline：`--padding-app-sidebar-item-x`

##### States

- Default
- Hover
- Selected
  - Background：`--color-app-sidebar-item-selected-bg`
  - Label Color：`--color-app-sidebar-item-selected-content`
  - Icon Color：`--color-app-sidebar-item-selected-content`
  - Selection Scope：Current Item Only

#### Variants

##### Primary

- Leading Icon：Required

### C-05.4 Tabs

#### Shared

##### Anatomy

- Tab List
- Selection Indicator：位于当前选中 Tab 文字正下方的单个胶囊圆角横线

##### Sizes

- Tab Gap：`--spacing-4`
- Indicator Width：`--width-tab-indicator`
- Indicator Height：`--height-tab-indicator`

##### States

- Default：切换选项时，Selection Indicator 以 `--duration-sidebar-motion` 与 `--easing-tab-motion` 水平滑动至目标选项正下方，Label Color 同步过渡；首次进入或窗口缩放不触发滑动动画
- Disabled

### C-05.5 Tab

#### Shared

##### Anatomy

- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-body`
  - Font Weight：`--font-weight-tab`（Selected 与 Unselected 保持一致，切换不改变字重）
- Leading Icon
  - Presence：Optional
- Trailing Count Badge
  - Presence：Optional（用于 Task Panel 中 `Completed` / `Incomplete` 的未查看数量提示，采用 `Task Count Badge` 上标规格；数量为 0 或当前处于 `Selected` 态时隐藏）
  - Label to Badge Gap：`--gap-tab-badge-superscript-x`
  - Top Inset：距点击热区框顶边 `--inset-task-count-badge-superscript-top`（完整包裹于点击热区与无障碍光圈内部，胶囊出现或消失不改变标签行高与垂直对齐）
- Selection Indicator（始终水平居中于 Label 正下方，不因右上角 Count Badge 偏移）

##### Sizes

- Padding Inline：`--spacing-2`
- Label to Indicator Gap：`--spacing-1`
- Hit Area & Focus Ring Bounds：外布局占位维持内容高度（Label 行高 + `--spacing-1` + `--height-tab-indicator`）以确保文字与底部指示线屏幕垂直位置不变；单个 Tab 的点击热区与无障碍光圈框底边贴齐 Selection Indicator 下沿（不向下延伸），顶边统一向上延伸至与同排 `--size-icon-button`（`32px`）按钮顶边齐平（热区高度 `max(内容高度, (内容高度 + --size-icon-button) / 2)`）
- Narrow Width Clipping：窄宽空间不足时优先保持右上角 Count Badge 完整不被挤压，Label 直接右缘裁切缩短，不显示 `...` 省略号，也不触发截断悬停提示

##### States

- Unselected
  - Label Color：`--color-text-muted`
- Hover：None
- Selected
  - Label Color：`--color-text-primary`
  - Indicator Color：`--color-text-primary`
- Focused
- Disabled
  - Label Color：`--color-text-disabled`

### C-05.6 Breadcrumb

#### Shared

##### Anatomy

- Node List
  - Link Item（未激活上级节点）
  - Current Item（当前所在末级节点）
- Separator
  - Icon：`caret-right`
  - Size：`--size-breadcrumb-separator`
  - Color：`--color-text-muted`

##### Sizes

- Item to Separator Gap：`--spacing-2`
- Font Family：`--font-family-base`
- Font Size：`--font-size-body`
- Wrapping：所有节点单行展示，超出时尾部省略号

##### States

- Link Item
  - Font Weight：`--font-weight-control`
  - Label Color：`--color-text-secondary`
  - Hover：None
- Current Item
  - Font Weight：`--font-weight-control`
  - Label Color：`--color-text-primary`
  - Interaction：不可点击，无 Hover 变化

## 2.6 Tables

### C-06.1 Table

#### Shared

##### Anatomy

- Surface
  - Background：`--color-bg-surface`，铺满 Header 与 Body Viewport
  - Border Color：`--color-border-control`
  - Border Width：`--border-width-control`
  - Radius：`--radius-control`（包裹 Header 与实际数据行区域，最后一行不绘制底部分割线）
- Header
- Body Viewport
- Rows
- Horizontal Scrollbar：Scrollbar / Horizontal

##### Sizes

- Header Height：`--height-table-header`

##### States

- Empty
- Loading
- Normal Mode
- Select Mode
- Disabled

#### Scrollbar Mapping

##### Horizontal

- Position Domain：Content Offset
- Extent Domain：Content Width

### C-06.2 Table Header Cell

#### Shared

##### Anatomy

- Label
  - Font Family：`--font-family-base`
  - Font Size：`--font-size-table-header`
  - Line Height：`--line-height-table-cell`
  - Font Weight：Medium
  - Color：`--color-text-secondary`
  - Alignment：Vertical Center
- Leading Slot
  - Presence：Optional
- Trailing Slot
  - Presence：Optional

##### Sizes

- Height：`--height-table-header`
- Padding Inline
  - Leading：`--padding-table-cell-leading`
  - Trailing：`--padding-table-cell-trailing`

##### States

- Default
- Hover
  - Background：`--color-table-row-hover`（表头整行任意位置 Hover 触发，且存在可选中行时首列切换显示 Checkbox；普通模式下无打开菜单与拖拽选词时，悬停 `Display Title` 表头实际渲染文字满 `--delay-tooltip-hover` 锚定该段文字当前可见未遮挡矩形展示格式说明 Tooltip，文字右侧空白处不触发）
- Disabled

#### Variants

##### Selection

- Label：`#`，与 Checkbox 共享水平居中对齐
- Checkbox：Checkbox / Table Selection Checkbox（非 Select Mode 下仅点击首列正中央 Checkbox 控件自身触发全选，控件外留白归属普通空白区；Select Mode 下点击表头整行均可切换全选）
- Alignment：Horizontal Center / Vertical Center
- States（非 Hover 时表头均保持 `--color-bg-surface`，无常驻选中底色）
  - None Selected
  - Partially Selected
  - All Selected

### C-06.3 Table Row

#### Shared

##### Anatomy

- Row Container
- Cell Stack
- Selection Slot
  - Presence：Select Mode，或未选中行 / 表头 Hover 时显示（已失效条目除外，不显示行号且不可选中；有效条目跳过已失效条目按 1 递增编号）
- Action Slot
  - Component：Icon Button / Default（Icon `dots-three`）
  - Placement：`Cues` 列内部右侧（距右边缘 `--padding-table-cell-trailing`，与左侧文本或状态图标间距 `--spacing-2`，整行高度内垂直居中，恒定预留宽度空间）
  - Presence：非 Select Mode 下，仅在该行 Hover 或通过该按钮打开菜单期间显示（含 Unavailable 行）；Select Mode 下隐藏

##### Sizes

- Minimum Height：`--min-height-table-row`
- Padding Block：`--padding-table-row-y`

##### States

- Default
- Hover
  - Background：`--color-table-row-hover`
  - 菜单或对话框打开期间不随指针移动，右键菜单的关联行保持 Hover；菜单或对话框关闭、滚动停止满 `300ms`、以及应用切换回来时按当前指针位置重新判定 Hover
- Selected
  - Background：`--color-table-row-selected`
  - Select Mode 下 Shift 加左键点击按区间选中：无选中时从第 1 行选到点击行；点击行已选中时只取消该行；点击行未选中时选中它到最近选中行之间的全部行
  - Unavailable 行不可选中：点击不改变勾选，全选与 Shift 区间选中跳过它，表头的全选状态不计入它
  - 最近选中行是最近一次产生选中的操作所选中的最高行；取消选中不改变它，选中清空时它一并清空
- Disabled

### C-06.4 Table Cell

#### Shared

##### Anatomy

- Content Region
- Leading Slot
  - Presence：Optional
- Trailing Slot
  - Presence：Optional

##### Sizes

- Padding Inline
  - Leading：`--padding-table-cell-leading`
  - Trailing：`--padding-table-cell-trailing`

##### States

- Default
- Disabled

#### Variants

##### Text

- Font Family：`--font-family-base`
- Font Size：`--font-size-table`
- Line Height：`--line-height-table-cell`
- Font Weight：Regular
- Color：`--color-text-secondary`（Unavailable 行为 `--color-text-muted`）
- Alignment：Vertical Center
- Selection：Enabled（仅非 Select Mode；详见 `UI Text Selection Rules.md`）
- Pointer：I-beam
- Tooltip：普通模式下无打开菜单与拖拽选词时，悬停任意数据行（含 Unavailable 行）`Display Title` 单元格内的实际渲染文字满 `--delay-tooltip-hover`，锚定该段文字当前可见未遮挡矩形展示解码后的完整可读字幕文件路径（含文件名与后缀；文字右侧及高行上下空白处不触发）

##### Index Text

- Font Family：`--font-family-base`
- Font Size：`--font-size-caption`
- Font Weight：Regular
- Color：`--color-text-muted`
- Digits：Monospaced Digits
- Alignment：Horizontal Center / Vertical Center
- Selection：Disabled

##### Interactive Text

- Font Family：`--font-family-base`
- 目标字幕
  - Font Size：`--font-size-table`
  - Line Height：`--line-height-table-cue-primary`
  - Font Weight：Medium
  - Color：`--color-text-secondary`（Unavailable 行为 `--color-text-muted`）
- Cue Group 附加字幕
  - Font Size：`--font-size-caption`
  - Line Height：`--line-height-table-cue-secondary`
  - Font Weight：Regular
  - Color：`--color-text-secondary`（Unavailable 行为 `--color-text-muted`）
- Item Gap：`--gap-table-cue-group`
- Alignment：Vertical Center
- Hover Region
  - Padding Inline：`--padding-table-cell-hover-x`
  - Padding Block：`--padding-table-cell-hover-y`
  - Radius：`--radius-table-cell-hover`
- Selection：Enabled（仅非 Select Mode；详见 `UI Text Selection Rules.md`）
- Pointer：Grab（Unavailable 行文本为 I-beam）
- States
  - Default
  - Hover
    - Text Decoration：Underline
    - Underline Color：与该行文字同色
    - Text Color：不变
  - Focused
  - Disabled

## 2.7 Scrollbars

### C-07.1 Scrollbar

#### Shared

##### Anatomy

- Track
  - Color：`--color-scrollbar-track`
- Thumb
  - Color：`--color-scrollbar-thumb-default`；在 Player Chrome 上为 `--color-player-scrollbar-thumb-default`
  - Radius：`--scrollbar-radius`

##### Rendering

- Implementation：Custom Drawn
- Platform Native Scrollbar：None
- Layout：Overlay
- Reserved Gutter：None

##### Interaction

- Mouse Wheel：Supported
- Trackpad Scroll：Supported
- Thumb Drag：Supported

##### Sizes

- Thickness：`--scrollbar-size`
- Minimum Thumb Length：`--scrollbar-min-thumb-length`

##### States

- Hidden
- Hover Visible
  - Thumb Color：`--color-scrollbar-thumb-interactive`；在 Player Chrome 上为 `--color-player-scrollbar-thumb-interactive`（外部鼠标按住划过或未触发滑块拖拽的按下/拖出不点亮）
- Scrolling Visible
- Dragging Visible
  - Thumb Color：`--color-scrollbar-thumb-interactive`；在 Player Chrome 上为 `--color-player-scrollbar-thumb-interactive`（滑块拖拽期间持续维持高亮，松手按落点重算；仅活跃拖拽中途窗口失焦、关闭或切走应用时取消拖拽与高亮，平时未按鼠标切走应用保留暴露区 Hover）

##### Visibility

- No Overflow：Hidden
- Idle：Hidden
- Scroll Area Hover：Visible
- Scrolling：Visible
- Dragging：Visible

#### Variants

##### Vertical

##### Horizontal
