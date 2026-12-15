# 版本

main

# 关联设计

- docs/human/design/ui/UI Layouts - Workbench.md
- docs/human/design/ui/UI Components - Domain.md
- docs/human/design/ui/UI Tokens.md
- docs/human/design/ui/UI Text Selection Rules.md
- docs/human/design/data/Data.md
- docs/human/design/workbench/Library and File.md
- docs/human/design/workbench/Settings and Localization.md

# 需求描述

## 1. `Files` 一级无文件夹空状态四条规则文案（简 / 繁 / 英）

当 `Files` 一级页面（`L-04.5` Level 1）尚无任何已入库根文件夹时，将空状态文件夹图标（`folder-hint`）与下方 `Add Folder` 按钮之间的原有单句提示语，替换为带 `1.`～`4.` 编号的四条入库与配对规则说明，降低首次添加文件夹时的理解与入库阻塞成本：

| 条目 | 简体中文 | 繁體中文 | English | 局部强调片段（调高字重与字色） |
| --- | --- | --- | --- | --- |
| 第 1 条 | `1. 添加的文件夹需要包含视频（支持 20 种主流格式）和外挂字幕（ass / ssa / srt / vtt），暂不支持内封字幕。` | `1. 加入的資料夾需要包含影片（支援 20 種主流格式）與外掛字幕（ass / ssa / srt / vtt），暫不支援內封字幕。` | `1. Added folders must contain videos (20 common formats) and external subtitles (ass / ssa / srt / vtt); embedded subtitles are not supported yet.` | 简：`暂不支持内封字幕`<br>繁：`暫不支援內封字幕`<br>英：`embedded subtitles are not supported yet`<br>（句末句号保持常规正文样式） |
| 第 2 条 | `2. 同一目录下（不包含子文件夹）的视频和字幕需要同名才可以配对（去掉最多 2 级后缀后名称完全相同即可配对）。` | `2. 同一目錄下（不包含子資料夾）的影片與字幕需要同名才可以配對（去掉最多 2 級副檔名後名稱完全相同即可配對）。` | `2. Videos and subtitles in the same directory (excluding subfolders) must share the same name to pair (exact match after removing up to 2 extensions).` | 无 |
| 第 3 条 | `3. 例如同一目录下，It's MyGO!!!!![01].mp4 可匹配 It's MyGO!!!!![01].scjp.ass 或 It's MyGO!!!!![01].srt。` | `3. 例如同一目錄下，It's MyGO!!!!![01].mp4 可匹配 It's MyGO!!!!![01].scjp.ass 或 It's MyGO!!!!![01].srt。` | `3. For example, in the same directory, It's MyGO!!!!![01].mp4 matches It's MyGO!!!!![01].scjp.ass or It's MyGO!!!!![01].srt.` | 无 |
| 第 4 条 | `4. 配对成功后，根据文件名自动进行分组排序（按数字和字母从小到大排序）。` | `4. 配對成功後，根據檔案名稱自動進行分組排序（按數字與字母從小到大排序）。` | `4. Once paired, files are automatically grouped and sorted by filename (numbers and letters in ascending order).` | 无 |

## 2. 排版字重、颜色、垂直间距与容器居中左对齐规则

| 维度 | 规格要求 |
| --- | --- |
| **整体居中与底部状态槽** | 「`folder-hint` 图标（`68 × 68 px`） + 说明文字外层容器 + `Add Folder` 按钮」三者作为整体，在 `Files` 页面标准空状态内容区内**水平居中、垂直居中**；处于正在索引或索引失败状态时，可点击状态指示器位于 `Add Folder` 按钮正下方 `12 px`（`--spacing-3`）处水平居中，其出现或消失不改变上方主体位置，且在应用最小窗口尺寸（`600 × 560 px`）下上方主体不被状态预留空间挤压或裁切 |
| **垂直间距** | ① 空状态图标底边 → 说明文字外层容器顶边：**`32 px`**（`--spacing-8`）；<br>② 相邻两条说明（`1.` → `2.` → `3.` → `4.`）之间：**`16 px`**（`--spacing-4`）；<br>③ 说明文字外层容器底边 → `Add Folder` 按钮顶边：**`32 px`**（`--spacing-8`） |
| **容器最宽行定尺与内部左对齐** | 宽窗口下不设额外窄宽度上限，四条说明在页面内容区可用宽度内排布；动态取当前语言与当前窗口可用宽度下这 **四条说明实际渲染出的最大视觉行宽**作为说明文字上层容器的宽度（宽窗口单行展示时等于最长单句的自然宽度；窄窗口发生折行时紧贴折行后四条的实际最宽视觉行收缩，不撑满两侧多余空白）；该上层容器在页面水平居中（与上方图标、下方按钮共用同一水平中心线），容器内部四条说明全部**左对齐** |
| **编号与悬挂缩进** | `1. `～`4. ` 前缀采用等宽数字度量以保证四条编号前缀宽度严格一致；当窗口缩窄导致单条折为多行时，折行后的后续行左边缘与该条首行编号空格后的**正文首字左边缘严格对齐**（悬挂缩进） |
| **字号、字重与颜色** | 字号 `14 px`（`--font-size-body`），单条内部折行行高 `20 px`；<br>• **四条常规正文**：颜色 `--color-text-secondary`（Light `#494949` / Dark `#B9B9B9`），字重 `500` Medium（`--font-weight-control`）；<br>• **第 1 条局部强调短语**：颜色 `--color-text-primary`（Light `#1F1F1F` / Dark `#E4E4E4`），字重 `600` Semibold |
| **只读选词、复制与语言切换** | 遵循纯静态可选文本规则：文字紧致区域悬停显示 `I-beam` 指针，支持跨条连续拖拽划选、双击选词、三击选段及快捷键 / 菜单栏静默复制（全选复制四条时剪贴板输出以单个换行符 `\n` 连接的四行带编号纯文本）；在 `Settings -> General -> Language` 切换语言或切换系统明暗外观时，文案、强调样式、悬挂缩进与容器宽度当场实时刷新 |

## 3. 防退步与不改动边界

1. 不涉及数据库结构升/降级，不改变任何文件夹扫描、视频与字幕匹配、字幕解析或排序逻辑。
2. 仅修改 `Files` 一级无已入库根文件夹时的空状态说明区域与上述垂直间距；`Search`、`Recent`、`Library` 一级、`Excerpts` 一级及播放页 `Command Panel -> Recent` 的无文件夹引导空状态（`Add a folder to get started.` + `Go to Files` 按钮），以及全应用其余所有空状态（含 `Files` 二/三级空状态与失效态、`Task` 面板各标签页空状态等）的既有文案、`--color-text-muted` 颜色、`400` 字重与 `14 px` 间距均保持不变。
3. `Files` 一级空状态中 `Add Folder` 按钮的展开菜单（本地 / WebDAV / SMB / FTP / NFS）、任务运行期间的禁用互斥规则、键盘与手柄无障碍遍历顺序，以及底部状态指示器点击打开对应 `Task Info` 详情弹窗的行为保持不变。

# 验收标准

1. **三语文案、字重字色与明暗模式验证**：
   - 在无任何已入库文件夹的状态下进入 `Files` 一级页面，依次在 `Settings -> General -> Language` 切换 `简体中文`、`繁體中文` 与 `English`，并切换系统浅色 / 深色模式：确认图标与 `Add Folder` 按钮之间实时展示对应语言的 `1.`～`4.` 四条说明，常规正文呈 `500` 字重与 `--color-text-secondary` 色值，第 1 条末尾「暂不支持内封字幕 / 暫不支援內封字幕 / embedded subtitles are not supported yet」呈 `600` 字重与更醒目的 `--color-text-primary` 色值（句末句号不加粗）。
2. **垂直间距、最宽行居中容器与窄窗悬挂缩进验证**：
   - 在宽窗口（如 `1200 px`）下确认四条说明各自单行显示，四条整体以最长单句宽度在页面水平居中（与上方文件夹图标、下方 `Add Folder` 按钮共用同一水平中心线），内部四条左边缘整齐对齐，图标到文字、文字到按钮间距明显舒展（各 `32 px`），相邻两条间距清晰（`16 px`）。
   - 连续拖动窗口右边缘缩窄至最小尺寸 `600 × 560 px`（中途经过左侧边栏自动收起阈值）：确认发生折行的条目后续行与首行编号后的正文首字严格左对齐（悬挂缩进），外层文本容器紧贴折行后四条的实际最宽行保持水平居中（不偏向页面左侧），且在最矮窗口高度下整体依然完整垂直居中、无上下裁切或挤压；触发一次无效文件夹添加使底部出现 `Index Failed` 状态行时，上方「图标 + 说明文字 + 按钮」主体位置保持静止不跳动。
3. **文本划选复制与其它页面空状态防退步验证**：
   - 在 `Files` 一级空状态说明文字上悬停确认显示 `I-beam` 指针，从第 1 条拖拽划选至第 4 条末尾后按复制快捷键粘贴到纯文本编辑器，确认为以单个换行符分隔的四行完整带编号文本。
   - 依次切换到 `Search`、`Recent`、`Library`、`Excerpts` 一级页面及 `Task` 面板空标签页，确认其余页面的单句空状态文案、浅灰字色、细字重与 `14 px` 紧凑间距均无任何变化。
