# 版本

`main`

# 关联设计

- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/Tooltip Usage Registry.md`

# 需求描述

将全应用输入框聚焦外框、输入光标及快捷键录制框外框调整为柔和中性配色，将设置页 `Play` 与 `Subtitle` 的全部 11 处数字输入框升级为按最大数字位数自适应宽度的步进器（Stepper），并同步调整播放页台词队列控制条步进器的单位配色与动态宽度。

## 1. Design Tokens 变更

| 变更类型 | Token | 变更前 | 变更后 | 说明 |
| --- | --- | --- | --- | --- |
| **修改** | `--color-border-focus` | `macOS accent color` | Light `#9CA3AF`；Dark `#80808A` | 全应用可编辑输入框聚焦边框，以及 `C-01.5 Shortcut Field` 录制态外框（柔和冷灰） |
| **新增** | `--border-width-focus` | — | `1.5px` | 全应用可编辑输入框聚焦态与 `C-01.5 Shortcut Field` 录制态向内描边线宽（未聚焦态与报错/冲突态维持 `--border-width-control: 1px`） |
| **新增** | `--size-number-stepper-button` | — | `24px` | 设置页 Stepper 两侧 `−` / `+` 按钮宽高 |
| **新增** | `--size-number-stepper-icon` | — | `14px` | 设置页 Stepper 两侧 `−` / `+` 图标尺寸（与播放页 `--size-player-cue-stepper-icon` 一致） |
| **新增** | `--padding-number-stepper` | — | `3px` | 设置页 Stepper 外沿到 `−` / `+` 按钮的四周内距（含 `1px` 边框，即框内留白 `2px`） |
| **新增** | `--radius-number-stepper-button` | — | `4px` | 设置页 Stepper 两侧 `−` / `+` 按钮悬停/按下底色圆角 |
| **删除** | `--width-settings-number-field` | `114px` | — | 设置页 11 处 Stepper 改为按最大数字位数 + 单位动态算宽 |
| **删除** | `--width-player-cue-gap-value` | `64px` | — | 播放页 `C-12.7` `Gap Stepper` 数值区改为按最大数字位数 + `ms` 动态算宽 |

## 2. 全应用输入框与快捷键录制框中性配色

1. **中性聚焦外框**：全应用可编辑输入框（`C-01.1 Text Field`、`C-01.2 Text Area`、`C-01.3 Search Field`、`C-01.4 Number Field` Stepper、`C-02.3 Color Well` 十六进制输入框、远程连接密码框）聚焦时，以及 `C-01.5 Shortcut Field` 处于 `Recording` 录制态时，容器外框统一使用更新后的柔和冷灰 `--color-border-focus`（Light `#9CA3AF`；Dark `#80808A`）与 `--border-width-focus`（`1.5px` 向内描边，保持容器外形与文字几何零偏移）。报错/冲突态边框（`--color-danger-text`，维持 `--border-width-control: 1px`）优先级高于聚焦边框，保持不变。
2. **中性闪烁光标**：全应用可编辑输入框的输入插入点（闪烁光标）颜色由原强调色改为复用 `--color-text-primary`（Light `#1F1F1F`；Dark `#E4E4E4`），禁用态维持 `--color-text-disabled`。

## 3. 设置页 `Play` 与 `Subtitle` 数字框升级为 Stepper（`C-01.4`）

### 3.1 覆盖范围与数值规格（共 11 处）

| 页面 / 分组 | 设置项 | 取值范围 | 最大位数 | 单位 | 步长 | 禁用联动 |
| --- | --- | --- | --- | --- | --- | --- |
| `Play` / `Play` | `Auto Switch Gap` | `0 ~ 10000` | 5 位 | `ms` | `100` | 仅 `Auto Switch` 开启时可用；关闭时整体禁用 |
| `Subtitle` / `Text` | `Size` | `1 ~ 200` | 3 位 | `px` | `1` | 始终可用 |
| `Subtitle` / `Text` | `Letter Spacing` | `0 ~ 100` | 3 位 | `px` | `1` | 始终可用 |
| `Subtitle` / `Text` | `Line Spacing` | `0 ~ 100` | 3 位 | `px` | `1` | 始终可用 |
| `Subtitle` / `Position` | `Margin X` | `0 ~ 500` | 3 位 | `px` | `1` | 始终可用 |
| `Subtitle` / `Position` | `Margin Y` | `0 ~ 500` | 3 位 | `px` | `1` | 始终可用 |
| `Subtitle` / `Border` | `Outline Width` | `0 ~ 50` | 2 位 | `px` | `1` | 始终可用 |
| `Subtitle` / `Border` | `Background Opacity` | `0 ~ 100` | 3 位 | `%` | `1` | 始终可用 |
| `Subtitle` / `Border` | `Blur` | `0 ~ 50` | 2 位 | 无 | `1` | 始终可用 |
| `Subtitle` / `Shadow` | `Shadow Opacity` | `0 ~ 100` | 3 位 | `%` | `1` | 始终可用 |
| `Subtitle` / `Shadow` | `Shadow Offset` | `0 ~ 50` | 2 位 | `px` | `1` | 始终可用 |

### 3.2 结构、样式与动态宽度

1. **容器与按钮样式**：沿用 `--height-field`（`30px`）、`--radius-field`（`6px`）、默认/禁用边框宽度 `--border-width-control`（`1px`，聚焦态同步使用 `--border-width-focus: 1.5px` 向内描边）及输入框各状态填充/边框色；**内部无竖向分隔线**。容器四周内距 `--padding-number-stepper`（`3px`），左右两侧为 `--size-number-stepper-button`（`24×24px`）的 `minus` / `plus` 按钮（图标尺寸 `--size-number-stepper-icon: 14px`，圆角 `--radius-number-stepper-button: 4px`）：
   - 按钮纳入按下态（`Pressed`）白名单：默认透明底 + `--color-text-secondary` 图标；悬停 `--color-bg-hover`；按下 `--color-bg-pressed`；触及下限/上限或整个 Stepper 禁用时按钮禁用（透明底 + `--color-text-disabled` 图标，不显示悬停/按下底色）。
2. **固定居中数字区、固定右侧单位与清空无灰字**：
   - 两侧按钮之间分为**固定宽度的居中数字区**与**固定在右侧的单位**（无单位的 `Blur` 则数字区占满左右按钮之间全部空间）：
     - 有单位时，单位（`--color-text-muted`）固定在右侧且距右侧 `+` 按钮保持 `--spacing-2`（`8px`）留白，**不随数字位数增减或输入编辑左右移动**；
     - 数字（等宽数字字体、`--color-text-primary`）与闪烁光标始终在**除单位以外的固定空间内水平居中**；鼠标点击聚焦、清空、连续输入多位数或点击 `−` / `+` 时，数字区宽度与单位位置均固定不动，数字与单位均无抖动；禁用态数字与单位均为 `--color-text-disabled`。
   - 整个中间区域（含单位区，不含左右 `−` / `+` 按钮）呈现 `I-beam` 指针，左键点击任意位置均可聚焦输入（点在数字区按点击位置落光标，点在单位区落至数字末尾）；左右 `−` / `+` 按钮保持默认箭头指针。
   - **去掉灰色占位数字**：移除 `Auto Switch Gap` 删空时显示的灰色 `500`（首次安装的默认初始值仍保留 `500 ms`）；全部 11 处 Stepper 删空后不显示任何灰色默认数字，失焦仍按既有规则恢复原值或钳制至下限；维持既有数字过滤、小数点/换行截断与超上限实时钳制规则；**不新增键盘 `↑` / `↓` 增减数值行为**。
3. **动态宽度计算**：不再使用写死宽度，按 `2 × --padding-number-stepper` + `2 × --size-number-stepper-button` + `2 × --spacing-2`（中间区左右基准留白各 `8px`）+ 当前字号等宽数字字体下最大数字位数（2 / 3 / 5 位）的实测宽度 + 单位实测宽度（有单位时含 `--spacing-1` 间距）动态计算每个 Stepper 的固定总宽；其中单位固定靠右留白 `--spacing-2`（`8px`），剩余固定空间全部归居中数字区，确保从空值输入到最大位数全程不裁切、不抖动。

### 3.3 联动禁用、点击焦点与无障碍规则

1. **`Auto Switch Gap` 联动禁用与提示**：`Settings -> Play` 中 `Auto Switch` 关闭时（含因关闭 `Auto Pause` 联动关闭，或从播放页同步关闭），`Auto Switch Gap` Stepper 整体进入禁用态（若正聚焦则自动提交草稿并失焦），整框悬停 1 秒显示与播放页一致的禁用 Tooltip（英文 `Enable “Auto Switch to Next Cues in Playlist” first`，简繁中文复用既有文案）。可用状态下，全部 11 处 Stepper 的 `−` / `+` 按钮**不添加额外悬停 Tooltip**。
2. **鼠标点击 `−` / `+` 即失焦**：中间输入框已聚焦时，左键点击 `−` 或 `+` 先提交/规范化当前输入草稿并按步长增减数值，同时**取消输入框聚焦**；未聚焦时点击 `−` 或 `+` 仅改值，不拉起输入框聚焦。
3. **无障碍遍历与退出**：
   - 整体禁用时整个 Stepper 跳过，不参与无障碍。
   - 可用时遵循「先整体、再部分」顺序，依次遍历可用节点：**① 整个 Stepper 外围**（外圈光环套在整个 Stepper 容器外围，中间输入框自动聚焦并全选已有数字） → **② 左侧 `−` 按钮**（未达下限时参与，光环套在 `−` 按钮外围，移入时输入框立即失焦；达下限禁用时跳过） → **③ 右侧 `+` 按钮**（未达上限时参与，光环套在 `+` 按钮外围，输入框保持失焦；达上限禁用时跳过）。
   - 光圈停留在 `−` 或 `+` 按钮上时：按 `Space` / `Return` / 手柄 `✕` 连续步进，若操作后当场触及下限/上限变为禁用，按既有规则立即自动退出无障碍；无论通过 `Esc` / 手柄 `◯`、触及极值变禁用还是鼠标点击退出无障碍，**均不向中间输入框返还输入焦点**。

## 4. 播放界面台词队列控制条 Stepper（`C-12.7`）

1. **开启态 `ms` 单位配色**：`Auto Switch` 开启时，数值区数字维持 `--color-player-text-primary`（`rgba(255,255,255,0.94)`），`ms` 单位改为复用左侧队列总数分母同色的 `--color-player-text-secondary`（`rgba(255,255,255,0.62)`）；`Auto Switch` 关闭（禁用态）时数字与 `ms` 仍维持 `--color-player-text-tertiary`（`rgba(255,255,255,0.34)`）不变。
2. **动态宽度计算**：取消写死固定宽度 `64px`，数值区宽度改为按当前等宽字体下最大位数（5 位 `10000`）+ 空格与 `ms` 实测宽度加上左右各 `--spacing-1`（`4px`）水平留白动态计算，调节过程不裁切、不抖动。
3. **保持只读不可输入**：维持禁止手动输入与不可聚焦设定，仅通过 `−` / `+` 按钮调整数值，既有禁用提示与无障碍顺序（`Auto Pause` → `Auto Switch` → `−` → `+`）保持不变。

## 5. 防退步与非改动边界

- **不改动非焦点/非步进器视觉**：系统强调色在主按钮、侧栏选中项、勾选框、分段控制器与进度条中的使用保持不变；输入框报错红框、无外发光环与几何零偏移规则保持不变。
- **不改动既有搜索框、弹窗与无障碍全局机制**：搜索框 `✕` 焦点交还、`Command Panel` 一级首页焦点交还、对话框校验报错不抢焦点与无障碍退出时机保持不变。
- **不改动既有数据持久化默认值**：新安装应用时 `Auto Switch Gap` 初始持久化值仍为 `500 ms`，设置页与播放页双向实时同步不变。

# 验收标准

1. **柔和中性聚焦边框、光标与快捷键录制框**：在 Light 与 Dark 模式下依次聚焦搜索框、`Command Panel` 搜索框、弹窗单行/多行文本框与密码框、`Settings -> Subtitle` 颜色面板十六进制框及设置页 Stepper，容器外框均为柔和冷灰（Light `#9CA3AF` / Dark `#80808A`）与 `1.5px` 向内描边、闪烁光标为正文中性色且几何零偏移；未聚焦与触发校验报错时维持 `1px` 线宽（报错仍优先显示红框）；在 `Settings -> Shortcuts` 点击任意行进入录制态，外框同样显示 `1.5px` 柔和冷灰，冲突时仍显示 `1px` 红框。
2. **设置页 11 处 Stepper 外观、固定居中零抖动与连续输入**：检查 `Settings -> Play`（`Auto Switch Gap`）与 `Settings -> Subtitle` 全部 10 处数字设置项（含切换 `Outline` / `Background Box` 两种边框模式）：均呈无内分隔线的 `30px` Stepper，2 位（`Blur` 无单位、`Outline Width` / `Shadow Offset` 带 `px`）、3 位（`px` / `%`）与 5 位（`ms`）各自宽度贴合最大位数；单位固定在右侧不移动，数字与闪烁光标在除单位以外的固定空间内居中（`Blur` 在左右按钮正中）；鼠标点入聚焦不抖动，删空后无任何灰色占位数字（含 `Auto Switch Gap` 不显示灰色 `500`）且可连续键入多位数（如 `12`、`200`、`5000`）而光标不消失、数字与单位均不抖动，失焦正确恢复原值或钳制下限；输入期间按 `↑` / `↓` 不改变数值。
3. **设置页 Stepper 联动禁用、点击失焦与无障碍**：在 `Settings -> Play` 关闭 `Auto Switch`（或关闭 `Auto Pause` 联动关闭，或在播放页关闭 `Auto Switch`），`Auto Switch Gap` Stepper 立即整体置灰禁用并自动失焦，悬停 1 秒显示开启 `Auto Switch` 提示；开启后聚焦任意 Stepper 输入框再左键点击 `−` / `+`，输入草稿先提交并步进且输入框立即失焦，按钮悬停/按下底色正常且无多余 Tooltip；在设置页按 `Tab` 遍历可用 Stepper，按「整个 Stepper 外围（聚焦全选） → `−`（失焦，达下限时跳过） → `+`（失焦，达上限时跳过）」依次落位；光圈停在 `−` 或 `+` 上按 `Space` / `Return` 连续步进，触及极值变禁用时自动退出无障碍，按 `Esc` / 手柄 `◯` 退出无障碍时亦不把焦点返还给输入框。
4. **播放页台词队列 Stepper**：进入台词队列播放页，开启 `Auto Switch` 时 `ms` 单位呈与左侧队列总数一致的浅白色、数字呈亮白色，点击数字区不聚焦且不可手动输入，反复按 `−` / `+` 至 `0 ms` 与 `10000 ms` 宽度稳定不裁切不抖动；关闭 `Auto Switch` 时禁用态灰白配色、悬停提示与既有无障碍顺序均保持不退步。
