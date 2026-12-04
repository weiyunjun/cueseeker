# 版本

`main`

# 关联设计

- `docs/human/design/data/Data.md`
- `docs/human/design/workbench/Library and File.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Text Selection Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`

# 需求描述

重构文件夹与单集文件重命名弹窗（`L-06.3 Rename Dialog Layout`）为 `600px` 单列纵向结构，复用既有详情分组卡片展示目标信息，将「修改真实名称」提示移至输入框下方并与校验报错互斥切换；同步修正文件夹详情（`L-06.8`）中的 `Subfolder Count` 命名，并统一全应用输入框下方校验报错为多行自然折行完整显示。本次变更全部复用现有 Core Tokens（无新增、修改或删除 Token），不涉及数据库结构变更。

## 1. 全应用输入框下方校验报错多行完整显示

1. 取消 `C-01.1 Text Field`、`C-01.2 Text Area` 与 `C-01.5 Shortcut Field` 下方 `Validation Message` 的单行截断上限（原 `Maximum Lines: 1` 尾部省略），改为**多行自然折行完整显示**，确保超长报错文案（如英文非法字符提示、长连接报错、多快捷键冲突提示）不再被省略。
2. 既有预留高度规则与覆盖范围保持清晰一致：

| 生效范围 | 平时预留高度 | 报错超单行表现 |
| --- | --- | --- |
| `Rename`（`L-06.3`）、`Export to Anki`（`L-06.5`）、`WebDAV / SMB / FTP / NFS Folder` Step 1（`L-06.4`）、`Excerpt List Editor`（`L-06.2`） | 恒定预留 `1` 行基础高度（常见单行短报错仍零跳动） | 超出输入框宽度时自然向下折行完整展示（允许弹窗相应增高） |
| `Settings -> Shortcuts`（`L-02.4`） | 不预留高度（`0` 行） | 在输入框下方靠右对齐并向左延伸，超出该行右侧可用宽度时自然折行，不挤压左侧功能名称 |

## 2. 重命名弹窗整体结构与自适应滚动（`L-06.3`）

1. **尺寸与间距**：
   - 弹窗宽度改复用 `--width-dialog-large`（`600px`），四边视觉内边距维持 `--inset-dialog`（`24px`），区块间距统一为 `--spacing-4`（`16px`）。
   - 取消原有的水平双列表单排布（将 `Rename` 移出 `UI Design Rules` §4.3 水平双列表单范围）。
2. **固定顶底 + 仅 Info 卡片自适应滚动**：
   - **顶部固定**：左上角标题（`Rename Folder` / `Rename Files`）与右上角关闭按钮。
   - **中间自适应滚动区**：仅包含上方的 `Folder Info` 或 `File Info` 卡片分组；常规窗口高度下紧贴内容高度且无滚动条，仅当窗口较矮或路径/后缀名折行较多超出窗口可用高度时，仅该卡片分组区独立垂直滚动（滚动条位于右侧 `--inset-dialog` 通道内，上下保留 `--spacing-1` 防裁切余量）。
   - **底部固定**：`New Name` 纵向输入区（含下方提示/报错共用槽位）+ 间距 `--spacing-4`（`16px`）+ 右对齐 `Cancel` / `Rename` 按钮行，保证极矮窗口下默认聚焦的 `New Name` 输入框与操作按钮始终位于首屏。

## 3. Info 卡片复用与 `Subfolder Count` 修正

1. `Rename Folder` 与 `Rename Files` 上方均复用 `L-06.8` 的 `Settings` 风格分组卡片（小标题 `--font-size-body: 14px`、字重 `600`、`--color-text-primary`、左右内边距 `--spacing-4: 16px`，与卡片间距 `--spacing-2: 8px`；卡片表面 `--color-table-bg`、边框 `--color-border-control`、圆角 `--radius-settings-group: 10px`；行最小高度 `--min-height-settings-row: 52px`，分隔线 `--color-border-divider` 左右缩进 `--spacing-4: 16px`；左侧属性名 `--color-text-secondary`、最小宽 `--min-width-detail-label: 100px`，右侧值 `--color-text-primary` 等宽数字、多行自然折行）。
2. 两种重命名模式的卡片行定义如下：

| 弹窗模式 | 分组小标题 | 卡片行（自上而下）与数据口径 |
| --- | --- | --- |
| **`Rename Folder`** | `Folder Info` | 1. `Path`：目标文件夹路径（远程地址解码为可读字符）<br>2. `Subfolder Count`：与 `Folder Info` 详情页口径一致（根目录统计其下含索引视频的子文件夹数，子文件夹沿用单层口径显示 `0`）<br>3. `Video Count`：文件夹视频数（口径同 `Folder Info` 详情页）<br>4. `Subtitle Count`：文件夹字幕数（口径同 `Folder Info` 详情页） |
| **`Rename Files`** | `File Info` | 1. `Current Name`：视频与配对字幕按现行最多去 2 级扩展名规则拆出的公共名<br>2. `Extensions`：按「当前视频排第 1，其余配对字幕按 `Data.md` 既定字幕顺序」列出各自去掉公共名后保留的带前导 `.` 后缀，以英文逗号加空格 `, ` 连接（如 `.5.mp4, .5.ass, .6.srt`）<br>3. `Folder Path`：父文件夹路径（远程地址解码为可读字符）<br>4. `Video Count`：视频数量（按现行逻辑为 `1`）<br>5. `Subtitle Count`：配对字幕数量 |

3. **同步修正 `Folder Info`（`L-06.8`）文案**：将文件夹详情弹窗中的 `Folder Count` 一并更正为 `Subfolder Count`；任务详情弹窗（`L-06.11`）中 `Index All` 展示的 `Folder Count` 表示参与索引的目标根目录数量，语义准确保持不变。

## 4. `New Name` 纵向输入区与下方提示 / 报错互斥逻辑

1. **排版**：`New Name` 标签独占一行，样式与上方 `Folder Info` / `File Info` 小标题保持一致（`14px`、字重 `600`、`--color-text-primary`、左内边距 `--spacing-4: 16px`），与下方满宽单行输入框（高 `--height-field: 30px`、最大字符数 `200` 静默截断）间距 `--spacing-2`（`8px`）。
2. **下方提示与报错共用槽位交互**：
   - 位于输入框正下方间距 `--spacing-1`（`4px`），左内边距 `--padding-field-x`（`10px`，与输入框内文本左对齐），字号 `--font-size-caption`（`12px`），字重 `400`，至少保持 `1` 行高度，超长多行自然折行。

| 状态 | 触发条件 | 输入框边框 | 下方槽位文案与颜色 |
| --- | --- | --- | --- |
| **默认提示态** | 弹窗初始打开，或报错后用户在输入框内重新编辑文字 | 常规 / 聚焦边框 | 显示对应模式的真实改名提示文案，颜色 `--color-text-muted`（无局部加粗） |
| **报错覆盖态** | 点击 `Rename`（或无障碍触发 `Rename`）校验未通过（空值 / 未变更 / 非法字符） | `1px` `--color-danger-text` | 原位切换为红色校验报错文案（覆盖提示文字），颜色 `--color-danger-text`；**不自动转移焦点至输入框** |
| **编辑恢复态** | 报错态下输入框内容发生任意变化（键入、粘贴、删改；输入法未上屏组字期间不提前触发） | 立即恢复聚焦/常规边框 | 报错红字立即消失，原位恢复默认灰色提示文案（不再每次击键实时重算报错；下次点击 `Rename` 时重新校验） |

   - 打开弹窗期间切换应用语言时，当前若正显示报错红字则报错文案同步切换为新语言，若正显示默认提示则提示文案同步切换为新语言。
3. **新增与更新三语文案**：

| 文案项 | English | 简体中文 | 繁體中文 |
| --- | --- | --- | --- |
| `Subfolder Count` | `Subfolder Count` | `子文件夹数量` | `子資料夾數量` |
| `File Info`（分组小标题） | `File Info` | `文件信息` | `檔案資訊` |
| `Extensions` | `Extensions` | `后缀名` | `副檔名` |
| `Folder Path` | `Folder Path` | `文件夹路径` | `資料夾路徑` |
| `Rename Folder` 默认提示 | `This modifies the actual folder name in its source location.` | `此操作会直接修改源位置中的真实文件夹名称` | `此操作會直接修改來源位置中的真實資料夾名稱` |
| `Rename Files` 默认提示 | `This modifies the actual file names of the video and paired subtitles.` | `此操作会同步修改源位置中视频与配对字幕的真实文件名` | `此操作會同步修改來源位置中影片與配對字幕的真實檔案名稱` |

## 5. 文字选中、无障碍与防退步边界

1. **连续静态文本流**：左上角标题、`Folder Info` / `File Info` 小标题与各行左右属性名/属性值（同行左右以 `\t` 连接、跨行以 `\n` 连接）、`New Name` 标签及下方提示/报错文案均归入该弹窗的连续静态文本流（悬停 `I-beam`，支持双击选词、三击选段与跨区拖选，含跨过中间滚动区连选固定标题与底部固定区静态文字）。当槽位在默认提示与报错红字之间原地切换时，仅清除该文本节点自身陈旧选区，不误清上方 Info 卡片内已选文字。
2. **无障碍与焦点防退步**：
   - `Folder Info` / `File Info` 卡片及输入框下方提示/报错均不参与无障碍遍历；
   - 打开弹窗初始不带无障碍光圈，默认赋予 `New Name` 输入框普通输入焦点并全选预填文本；左键点击弹窗内只读文字或空白处使输入框失焦；按 `Tab` 循环顺序保持「右上角关闭按钮 → `New Name` 输入框 → `Cancel` → `Rename`」不变；
   - 无障碍触发 `Rename` 被校验拦截时，无障碍光圈保留在 `Rename` 按钮上；无障碍光圈停在 `New Name` 输入框上直接打字清错时，无障碍光圈继续保留在输入框上不退出。
3. **业务与其余弹窗防退步**：本地与远程协议（WebDAV / SMB / FTP / NFS）的文件夹及单集重命名校验规则、冲突检测、后台任务执行与原地更新行为保持不变；其余水平双列表单弹窗（远程文件夹 Step 1、`Export to Anki`）保持原有双列布局不变。

# 验收标准

1. **弹窗布局、Info 卡片与 `Subfolder Count`**：
   - 在 `File` 页面分别对根目录、子文件夹触发 `Rename Folder`，对含视频与多条配对字幕（含两级后缀）的单集触发 `Rename Files`，并在 Light / Dark 模式与英 / 简 / 繁三语下核对：
   - 弹窗宽 `600px`，顶部固定标题与关闭按钮，中间为 `Folder Info`（4 行：`Path`、`Subfolder Count`、`Video Count`、`Subtitle Count`，数值与同目标 `Folder Info` 详情页完全一致）或 `File Info`（5 行：`Current Name`、`Extensions`、`Folder Path`、`Video Count`、`Subtitle Count`，其中 `Extensions` 顺序与 `File Info` 顶部下拉一致且以 `, ` 连接）；底部固定 `New Name` 纵向输入区（标签 `14px` 加粗左缩进 `16px` 与上方小标题齐平）与 `Cancel` / `Rename` 按钮。
   - 打开文件夹详情弹窗（`Get Info`）确认原 `Folder Count` 已同步改为 `Subfolder Count` / `子文件夹数量` / `子資料夾數量`；打开 `Index All` 任务详情确认其 `Folder Count` 保持不变。
   - 将窗口缩至最小高度（或打开超长路径/多字幕单集），确认仅中间 Info 卡片区出现滚动条并可独立滚动，底部 `New Name` 与操作按钮始终固定在首屏不被裁切。
2. **下方提示 / 报错互斥与全应用多行报错折行**：
   - 打开 `Rename Folder` / `Rename Files` 确认输入框下方默认显示柔和灰色提示文案；直接点击 `Rename` 触发「名称未改变」，或清空、输入非法字符后点击 `Rename`，确认红框出现且红色报错文案覆盖下方提示、焦点不自动跳回输入框，且英文非法字符长报错完整多行折行显示不被 `...` 截断；随后在输入框键入或删除任意 1 个字符，确认红框与报错红字立即消失、下方立刻恢复灰色提示文字；切换语言确认当前显示的报错或提示实时切语。
   - 在 `Export to Anki`（`File Name` 输入非法字符）、远程文件夹连接 Step 1（触发较长连接报错）、`Excerpt List Editor`（窄宽触发校验报错）与 `Settings -> Shortcuts`（触发多动作快捷键冲突）验证报错红字均完整多行折行显示，不再尾部省略，且平时预留行行为与既有规则一致。
3. **文字选中、无障碍与重命名执行**：
   - 悬停标题、Info 卡片文字、`New Name` 标签及下方提示/报错均显示 `I-beam`，从标题一路向下拖选跨过 Info 卡片到下方提示文字并按 `Cmd + C` 复制，确认同行键值以 `\t` 分隔、跨行以 `\n` 分隔；先拖选灰色提示文字再点 `Rename` 触发报错，确认陈旧选区立即清空；先拖选 Info 卡片路径再点 `Rename` 触发报错，确认上方路径选区保留。
   - 重新打开弹窗验证 `New Name` 默认聚焦全选；按 `Tab` 依次遍历「关闭按钮 → `New Name` 输入框 → `Cancel` → `Rename`」；在 `Rename` 按钮上按 `Space` 触发拦截确认光圈留在 `Rename` 上，切回 `New Name` 打字清错确认光圈保留在输入框上；最终修改为合法新名称并提交，确认重命名任务正常完成。
