# 版本

`main`

# 关联设计

- `docs/human/design/data/Data.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Text Selection Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/Icon Registry.md`

# 需求描述

将文件夹与单集文件重命名弹窗（`L-06.3 Rename Dialog Layout`）由水平双列表单调整为单列纵向布局，弱化原名称的视觉权重，在顶部新增提示「修改真实名称」的中性灰框线胶囊，并在单集文件重命名（`Rename Files`）的原公共名下方展示保留后缀名胶囊行。

## 1. 新增设计变量（Tokens）

在 `docs/human/design/ui/UI Tokens.md` 新增独立语义的中性框线胶囊颜色变量（不随系统强调色变化）：

- `--color-chip-neutral-bg`：Light `#F3F4F6`；Dark `#27272A`
- `--color-chip-neutral-border`：Light `#D0D5DD`；Dark `#3F3F46`

## 2. 重命名弹窗单列纵向布局与视觉规格（`L-06.3`）

1. **容器与纵向间距**：
   - 弹窗宽度维持 `--width-dialog-medium`（`480px`），四边视觉内边距维持 `--inset-dialog`（`24px`）。
   - 取消原有的「左固定宽度标签 + 右内容」水平双列排版（将 `Rename` 移出水平双列表单范围），表单区域改为占满内容宽度的单列纵向排布。
   - Header、表单区域与 Footer 之间的间距，以及表单区域内部自上而下三大分组（`顶部警告胶囊` → `Current Name 组` → `New Name 组`）之间的间距统一为 **`--spacing-4`（`16px`）**。

2. **表单三大分组结构与两种模式差异**：

| 纵向分组 | `Rename Folder`（重命名文件夹） | `Rename Files`（重命名文件） | 尺寸、间距与配色规格 |
| --- | --- | --- | --- |
| **1. 顶部警告胶囊** | 显示文件夹改名警告文案（重点词组 `600` 加粗） | 显示单集视频与配对字幕同步改名警告文案（重点词组 `600` 加粗） | 撑满内容宽度；圆角 `--radius-control`（`8px`），描边 `--border-width-control`（`1px`）`--color-chip-neutral-border`，背景 `--color-chip-neutral-bg`，纵向内边距 `--spacing-2`（`8px`）、横向内边距 `--spacing-3`（`12px`）；左侧 `16px` `warning`（Regular）图标与首行文字垂直居中，图标与文字间距 `--spacing-2`（`8px`），图标与文字颜色均为 `--color-text-muted`，字号 `--font-size-caption`（`12px`），常规字重 `400`，多行自然折行 |
| **2. `Current Name` 组** | `Current Name` 标签 + 当前文件夹名称（**不显示**后缀名胶囊行） | `Current Name` 标签 + 视频与字幕去掉保留后缀后的公共名 + **保留后缀名胶囊行** | 标签同纵向输入框标签（`14px`、字重 `500`、`--color-text-primary`、左内边距 `--padding-field-x: 10px`）；标签与当前名称间距 **`--spacing-1`（`4px`）**；当前名称为 `14px`、字重 `400`、颜色统一为 **`--color-text-muted`**（Light `#717171` / Dark `#979797`）、左内边距 `--padding-field-x`（`10px`），多行自然折行 |
| **3. `New Name` 组** | 纵向 `New Name` 单行输入框 + 底部恒定预留 `1` 行报错槽位 | 同左（输入框下方**不重复显示**后缀名胶囊行） | 遵循 `C-01.1 Text Field` 纵向标准结构：标签（左内边距 `--padding-field-x: 10px`）与满宽输入框（高 `--height-field: 30px`）间距 `--spacing-2`（`8px`），输入框与下方 `1` 行红色校验报错预留位（左内边距 `--padding-field-x: 10px`）间距 `--spacing-1`（`4px`） |

3. **顶部警告胶囊三语文案与加粗词组**：

| 弹窗模式 | 语言 | 完整提示文案 | `600` 字重加粗片段（保持 `--color-text-muted` 同色） |
| --- | --- | --- | --- |
| **`Rename Folder`** | English | `This modifies the actual folder name in its source location.` | `actual folder name` |
| | 简体中文 | `此操作会直接修改源位置中的真实文件夹名称` | `真实文件夹名称` |
| | 繁體中文 | `此操作會直接修改來源位置中的真實資料夾名稱` | `真實資料夾名稱` |
| **`Rename Files`** | English | `This modifies the actual file names of the video and paired subtitles.` | `actual file names` |
| | 简体中文 | `此操作会同步修改源位置中视频与配对字幕的真实文件名` | `真实文件名` |
| | 繁體中文 | `此操作會同步修改來源位置中影片與配對字幕的真實檔案名稱` | `真實檔案名稱` |

4. **`Rename Files` 保留后缀名胶囊行规则**：
   - **位置与换行**：位于当前公共名正下方，间距 `--spacing-2`（`8px`），首颗胶囊左外缘贴齐弹窗内容左缘；从左到右单行流式排布，有多少个配对文件即完整展示多少颗胶囊（不截断、不折叠省略），超出弹窗内容宽度时自动换至下一行继续排布，横向间距与折行行距均为 `--spacing-2`（`8px`）。
   - **排序与内容**：排列顺序与 `File Info` 顶部配对文件下拉列表严格一致——**当前视频排第 `1` 个，全部配对字幕按 `docs/human/design/data/Data.md` 规定的字幕顺序紧随其后**；每颗胶囊展示该文件去掉公共名后保留的带前导 `.` 的 `1~2` 级后缀（如 `.mkv`、`.1080p.mkv`、`.ass`、`.cn.srt`）。
   - **单颗胶囊外观**：圆角 `--radius-chip`（`6px`），横向内边距 `--padding-chip-x`（`10px`，使首颗胶囊内后缀文字左缘与上方 `+10px` 文本基准线对齐），纵向内边距 `--padding-chip-y`（`4px`），描边 `--border-width-control`（`1px`）`--color-chip-neutral-border`，背景 `--color-chip-neutral-bg`，文字字号 `--font-size-caption`（`12px`）、字重 `400`、颜色 `--color-text-muted`。

## 3. 静态文本选词、复制与防退步边界

1. **连续静态文本流与 `I-beam` 划选复制**：
   - 左上角标题、顶部警告胶囊文字、`Current Name` 标签、当前名称全文、`Rename Files` 中的全部后缀名胶囊文字、`New Name` 标签及底部校验报错红字均归入该弹窗的连续静态文本流，鼠标悬停显示 `I-beam` 指针，支持双击选词、三击选段及跨行/跨胶囊连续拖拽划选与复制。
   - 顶部警告胶囊左侧 `warning` 图标属于纯展示装饰图标（自身不可选，跨区拖选途经时自动跳过）；右侧整句警告文字内的常规字重与 `600` 加粗片段属于同一连续文本节点，跨字重划选与复制连续不断裂、不插入额外分隔符。
   - 同一视觉行内左右相邻的多颗后缀名胶囊同时处于选区内时，遵循同行静态文本节点规则以单个制表符 `\t` 连接；纵向跨行（含后缀胶囊自动折行后的上下行及跨分组文本）之间以单个换行符 `\n` 连接。
2. **防退步边界**：
   - 打开弹窗默认聚焦 `New Name` 输入框并全选预填文本、左键点击弹窗内只读文字或空白处使输入框失焦、输入框重新获焦（含点击、`Tab` 切入及点击 `Rename` 校验未通过自动聚焦）时清除同窗口已有只读文字选区的交互表现保持不变。
   - 按 `Tab` / `Shift + Tab` 的无障碍焦点遍历顺序（右上角关闭按钮 → `New Name` 输入框 → `Cancel` → `Rename`）保持不变，顶部警告胶囊与后缀名胶囊不参与无障碍遍历。
   - 本地与远程协议（WebDAV / SMB / FTP / NFS）的文件夹及单集重命名校验、冲突检测、后台任务执行与原地更新行为保持不变；其余水平双列表单弹窗（远程文件夹连接 Step 1、`Export to Anki` 底部表单）保持原有双列布局不变。

# 验收标准

1. **布局、配色、重点加粗与多语言切换**：
   - 在 `File` 界面分别对文件夹触发 `Rename Folder`、对含视频与多条配对字幕（含 `.1080p.mkv`、`.cn.srt` 等两级后缀）的单集触发 `Rename Files`，并在 Light Mode / Dark Mode、不同系统强调色及英 / 简 / 繁三语下检查：
   - 弹窗保持 `480px` 宽度，内部呈单列纵向排布，`Current Name` 标签、原名称、`New Name` 标签、输入框内文字与底部报错红字的左边缘严格对齐在同一条垂直线上（较弹窗内容左边界内缩 `10px`），而顶部警告胶囊左外框、首颗后缀名胶囊左外框与输入框左外框严格对齐弹窗 `24px` 左边界（同时首颗后缀胶囊内的 `.` 字符与上方原名称文字左对齐）。
   - 顶部警告胶囊与后缀名胶囊始终呈现中性灰底与中性灰细描边（不染系统强调色），原名称全文、警告胶囊图标与文字、后缀胶囊文字均为柔和的 `--color-text-muted` 灰色；三语警告文案中的 `actual folder name` / `actual file names`、`真实文件夹名称` / `真实文件名`、`真實資料夾名稱` / `真實檔案名稱` 呈 `600` 加粗且颜色与句中其余文字一致。
2. **后缀名胶囊展示范围、顺序与折行**：
   - `Rename Folder` 弹窗中不显示后缀名胶囊行；`Rename Files` 弹窗中仅在 `Current Name` 原公共名下方显示后缀名胶囊行，`New Name` 输入框下方不重复显示。
   - 对比同一单集的 `File Info` 顶部配对下拉列表，`Rename Files` 中后缀名胶囊的排列顺序与之完全一致（视频后缀居首，全部配对字幕后缀按既定顺序排列）；当配对字幕较多超出单行宽度时，胶囊自动换至下一行完整显示；点击 `Rename` 触发空值、未修改或非法字符报错时，红字紧贴在 `New Name` 输入框下方预留槽位显现，弹窗总高度零跳动。
3. **`I-beam` 连续选词复制、焦点与无障碍遍历**：
   - 将鼠标移至顶部警告胶囊文字、原名称及各颗后缀名胶囊文字上均显示 `I-beam` 指针；在警告胶囊内横跨普通文字与加粗词组拖选并按 `Cmd + C` 复制，粘贴结果为连续完整的纯文本句子；从弹窗标题一路向下拖选跨过警告文案、`Current Name`、原名称、多颗同行后缀胶囊及 `New Name` 标签并复制，同行后缀胶囊之间以 `\t` 分隔、跨行以 `\n` 分隔。
   - 重新打开弹窗验证 `New Name` 默认自动聚焦且全选；按 `Tab` 键依次在「右上角关闭按钮 → `New Name` 输入框 → `Cancel` → `Rename`」之间循环切换，确认重命名任务正常完成。
