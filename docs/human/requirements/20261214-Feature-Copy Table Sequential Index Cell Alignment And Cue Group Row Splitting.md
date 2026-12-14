# 版本

`main`

# 关联设计

- `docs/human/design/workbench/Search and Filter.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Text Selection Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`

# 需求描述

统一工作台 `Search` 与 `Excerpt` 二级详情页在批量选择 `Copy Table` 与普通模式手动划选复制（`Cmd + C` / 系统菜单栏 `Edit -> Copy`）下的表格单元格拆分、数据类型、表头字重与格内换行规则：为 `Copy Table` 首列新增按实际复制顺序连续递增的整数数值 `#` 序号列；确保主台词与每条 `Cue Group Text` 各自独立占用单个单元格（内部多行文本在同格内换行不拆行），且 `Cue Group Text` 所在行的 `#`、`Display Title`、`Time Range`、`Date Added` 恒为未合并的独立空单元格；富文本表格表头统一取消加粗，单元格对齐交由粘贴目标应用按默认规则处理。

## 1. 批量选择 `Copy Table` 首列连续序号与行列结构

1. 在 `Search` 与 `Excerpt` 二级详情页进入批量选择模式（`Select Mode`）点击工具栏 `Copy Table` 时，纯文本制表符分隔格式与富文本表格结构保持完全一致的行列布局，统一在第 `1` 列输出表头为 `#` 的序号列：
   - **`Search` 表头（`4` 列）**：`#` | `Cues` | `Display Title` | `Time Range`
   - **`Excerpt` 二级详情页表头（`5` 列）**：`#` | `Cues` | `Display Title` | `Time Range` | `Date Added`
2. `#` 序号列按**本次勾选记录在当前表格中从上到下的实际复制顺序**，从 `1` 开始输出不带千分位逗号的连续阿拉伯数字整数（例如共 `10` 行中勾选第 `1`、`3`、`5`、`7`、`9` 行，复制结果中 `5` 条主台词行的 `#` 列依次为整数 `1`、`2`、`3`、`4`、`5`）：

| 当前 `Show Cue Group` 状态与第 `k` 条勾选记录（`k = 1, 2, ...`） | `Search` 表体输出行（`4` 列） | `Excerpt` 二级表体输出行（`5` 列） |
| --- | --- | --- |
| **未开启 `Show Cue Group`**，或虽已开启但该记录**不存在 `Cue Group Text`** | 输出 `1` 行：`k`（整数） \| `主台词` \| `Display Title` \| `Time Range` | 输出 `1` 行：`k`（整数） \| `主台词` \| `Display Title` \| `Time Range` \| `Date Added` |
| **已开启 `Show Cue Group`** 且该记录**存在 `N` 条 `Cue Group Text`**（`N >= 1`） | 共输出 `1 + N` 行：<br>1. 第 `1` 行：`k`（整数） \| `主台词` \| `Display Title` \| `Time Range`<br>2. 第 `2`～`1 + N` 行（按界面显示顺序逐条另起一行）：空单元格 \| `该条 Cue Group Text` \| 空单元格 \| 空单元格 | 共输出 `1 + N` 行：<br>1. 第 `1` 行：`k`（整数） \| `主台词` \| `Display Title` \| `Time Range` \| `Date Added`<br>2. 第 `2`～`1 + N` 行（按界面显示顺序逐条另起一行）：空单元格 \| `该条 Cue Group Text` \| 空单元格 \| 空单元格 \| 空单元格 |

## 2. 普通模式手动划选复制的 `Cue Group Text` 独立分格规则

1. 普通模式下在 `Search` 或 `Excerpt` 二级详情页用鼠标划选表格文本并执行复制时，**不输出 `#` 序号列**，表头与各数据行仍逐行横向裁剪为该行实际选到字符的连续数据列区间。
2. 开启 `Show Cue Group` 时，同一数据行 `Cues` 列内的**主台词**与**每条 `Cue Group Text`** 各自作为独立的逻辑单元格参与选区判定与行拆分，`Display Title`、`Time Range`、`Date Added` 仅归属主台词所在行，绝不与 `Cue Group Text` 同行：

| 普通模式有效选区覆盖范围 | 剪贴板输出格式与行列结构 |
| --- | --- |
| **单个逻辑单元格内**（表头单格、表体右侧单格、单条主台词内部，或开启 `Show Cue Group` 时的**单条 `Cue Group Text` 内部**，含该单条台词自身的多行文本） | 仅写入**干净纯文本**（不附加双引号转义与富文本表格结构） |
| **仅在同一数据行 `Cues` 列内跨越主台词与 `Cue Group Text`，或跨越多条 `Cue Group Text`**（未选到表头、右侧列及其他数据行） | 同时写入纯文本制表符分隔格式与富文本表格（`1` 列 × 实际选到字符的台词段行数，每段被选中的主台词或 `Cue Group Text` 各占独立 `1` 行 `1` 格） |
| **跨多列或跨多行，且该数据行同时选到主台词与 `Cue Group Text`** | 在该行命中的连续列区间内：<br>1. 第 `1` 行输出「已选主台词文本 + 右侧各列已选文本」；<br>2. 随后仅对**实际选到字符**的每条 `Cue Group Text` 按显示顺序各自另起一行，仅填 `Cues` 列、同一列区间内的右侧其余列均输出为空单元格 |
| **从某条 `Cue Group Text` 中途起手向右/向下跨列拖选**（该数据行未选到上方主台词，但同时选到了 `Cue Group Text` 与右侧列） | 在该行命中的连续列区间内：<br>1. 第 `1` 行先输出「`Cues` 列为空单元格 + 右侧各列已选文本」；<br>2. 随后将实际选到字符的每条 `Cue Group Text` 按显示顺序各自另起一行且右侧其余列均为空单元格，确保 `Cue Group Text` 绝不与非空右侧列同行 |

## 3. 富文本表格表头字重、数据类型与格内换行防拆行规则

1. 以下规则同时适用于**批量选择 `Copy Table`** 与**普通模式跨多个逻辑单元格手动划选复制**（含从表格上方页面静态文字一路拖入表格多个逻辑单元格时的下方表格部分）：
   - **表头不加粗**：表头行所有单元格与表体单元格一致，统一使用普通不加粗字重；不附加自定义水平或垂直对齐声明，由目标应用按自身默认对齐规则渲染。
   - **`#` 整数数值类型、空单元格与非空文本列防转型分工**：
     1. `Copy Table` 中主台词行的 `#` 序号单元格不附加强制纯文本样式，粘贴至电子表格应用时直接识别为**真实整数数值**（不存储为文本型数字、不触发文本存储数字警告）；
     2. 所有空单元格（含 `Cue Group Text` 附加行的 `#` 列与右侧空列，以及手动从 `Cue Group Text` 中途起选时的空 `Cues` 单元格）直接输出无附加样式的纯空单元格，确保电子表格定位空值能力不受影响；
     3. 表头文本以及 `Cues`、`Display Title`、`Time Range`、`Date Added` 等非空文本单元格保持纯文本单元格格式保护，粘贴至电子表格应用时不被自动转换为日期或数值。
   - **单格内部换行不拆行、相邻列不跨行合并**：单条主台词、单条 `Cue Group Text` 或任意单格多行文本的内部换行严格作为**同一单元格内的换行**输出；粘贴至电子表格应用后，该条多行文本完整保留在 `1` 个单元格内多行显示，不拆分为上下多个单元格，相邻列对应位置亦保持单行独立单元格而不触发跨行合并。

## 4. 防退步边界

1. 表格界面自身的视觉排版、首列 `#` 与复选框居中显示、行菜单项、`Copy Cue Text`、`Copy Cue Group Text`、`Copy Deep Link` / `Copy Deep Links`、`Export to Anki`、失效条目拦截规则及 `Table Copied` 轻提示保持不变。
2. 普通模式表格的指针形状、拖选锚点投影、边缘自动滚屏、省略号截断完整还原、上方页面静态文本与下方表格的换行拼接顺序，以及播放字幕流选词菜单保持不变。

# 验收标准

1. **`Copy Table` 连续整数序号、表头不加粗与同格换行验证**：
   - 在 `Search` 与 `Excerpt` 二级详情页准备至少 `6` 行结果（包含台词自身带多行换行的条目），关闭 `Show Cue Group`，进入批量选择模式后跳跃勾选第 `1`、`3`、`5` 行并点击 `Copy Table`，分别粘贴到纯文本编辑器与 Excel：
     1. 确认首列为 `#`（`Search` 共 `4` 列、`Excerpt` 共 `5` 列），`3` 条记录的 `#` 列依次为 `1`、`2`、`3`，且在 Excel 中为**真实数值单元格**（左上角无文本型数字绿色警告小三角），表头行不加粗；
     2. 确认自身带换行的主台词完整保留在**同一个 `Cues` 单元格内换行显示**，未拆成上下两行，右侧 `Display Title`、`Time Range`（及 `Date Added`）亦为同一行的普通单格、无跨行合并。
2. **`Copy Table` 开启 `Show Cue Group` 的独立行与空单元格定位验证**：
   - 开启 `Show Cue Group`，同时勾选「含多条 `Cue Group Text`（含内部带换行的 `Cue Group Text`）的行」与「无 `Cue Group Text` 的行」并点击 `Copy Table`，粘贴到 Excel：
     1. 确认每条勾选记录的主台词行在 `#` 列按勾选顺序为真实整数编号，且主台词单元格内容与关闭 `Show Cue Group` 时完全一致；
     2. 确认每条 `Cue Group Text` 按显示顺序各自另起一行独立占用 `1` 个 `Cues` 单元格（自身换行留在同格内），其所在行的 `#`、`Display Title`、`Time Range`（及 `Date Added`）全部为**未合并的独立空单元格**（可在 Excel 中通过定位空值直接筛出全部 `Cue Group Text` 行）。
3. **普通模式手动划选复制（`Cmd + C`）一致性验证**：
   - 退出批量选择模式，在开启 `Show Cue Group` 的 `Search` 或 `Excerpt` 表格中执行以下划选并按 `Cmd + C` 粘贴至纯文本编辑器与 Excel：
     1. 仅在单条多行主台词内部，或仅在单条 `Cue Group Text` 内部划选：确认仅粘贴出干净纯文本、不带表格框线结构；
     2. 跨多行或多列划选包含 `Cue Group Text` 的条目（以及从某条 `Cue Group Text` 中途起手向右/向下跨列拖选）：确认输出不含 `#` 列，选到的每条 `Cue Group Text` 各自独立占 `1` 行 `Cues` 单元格且同行右侧列全为空单元格，表头不加粗且格内换行不拆行。
