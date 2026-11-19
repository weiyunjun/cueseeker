# 版本

main

# 关联设计

- `docs/human/design/ui/UI Index.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/Toast Usage Registry.md`

# 需求描述

所有界面调整均严格遵循既有 UI 设计规范与 Token 体系，禁止硬编码与私自特殊实现：

1. **表格批量选择模式 `Exit Selection` 按钮样式调整（`L-05.4`）**：
   - Search 与 Excerpt 二级详情页表格进入批量选择模式（Select Mode）后，工具栏第一行右侧的 `Exit Selection` 按钮由 `Button / Destructive` 改为 `Button / Neutral`（`C-03.1`），保留 `sign-out` 图标、靠右对齐表格右外框的位置、Tooltip 与无障碍聚焦行为不变。

2. **Workbench 顶部操作栏状态与统计信息右对齐及换行搜索框撑满（`L-04.1`、`L-04.5`、`L-05.1`）**：
   - **Library 一级（`L-04.1`）`xx folders` 与 Excerpt 一级（`L-05.1`）`xx lists  yy cues`**：
     - 当单行可用宽度足以容纳常规宽度搜索框（`--width-overview-search-field`）、按钮组与统计文本时，左侧依次排列搜索框与按钮组，统计文本靠右对齐页面内容区右边界（与下方最右侧封面图右边缘齐平）。
     - 当单行可用宽度不足导致统计文本自动换至第二行时，统计文本保持换至第二行靠左显示（维持现状）；第一行搜索框自动增加宽度占满按钮组左侧的全部剩余空间（最小宽度下限仍为 `--min-width-overview-search-field`），使第一行最右侧按钮严格贴齐页面内容区右边界，消除第一行右侧留空。
   - **File 页面（`L-04.5`）顶部状态指示器**（含闲置 `Last Updated` 及索引/移除进行中、完成、失败状态）：
     - 有已入库文件夹时的顶部操作栏保持单行，左侧 `Add Folder` 与 `Index All` 按钮靠左固定，右侧状态指示器（图标与文字整体）改为靠右对齐页面内容区右边界（与下方文件夹卡片右边缘对齐）。
     - 当状态文字较长或窗口较窄空间不足时，按钮组与状态指示器之间保持至少 `--spacing-4` 间距，状态文字尾部省略 `...` 且省略后整体依然贴齐右边界，不在最右侧留下多余空白。
     - Level 1 无任何已入库文件夹时的居中空状态及按钮下方居中状态指示器保持不变。

3. **Excerpt 二级详情页计数与检索文案统一为 `cues`（`L-05.3`、`L-05.4`、`L-06.6`）**：
   - 仅修改以下 4 处 Excerpt 二级详情页相关文案（英 / 简 / 繁同步更新），其余页面与组件文案均保持不变：
     - 顶部 Cover Summary 第 1 行副信息：`1 cue` / `xx cues`（简中 `1 条台词` / `xx 条台词`，繁中 `1 條台詞` / `xx 條台詞`），完整格式为 `xx cues  Created yyyy-MM-dd`；
     - 表格工具栏第 2 行计数：`1 cue` / `xx cues`（简中 `1 条台词` / `xx 条台词`，繁中 `1 條台詞` / `xx 條台詞`）；
     - 搜索框占位提示：`Search cues`（简中 `搜索台词`，繁中 `搜尋台詞`）；
     - Filter 弹窗右下角主按钮：`Show 1 cue` / `Show xx cues`（简中 `显示 1 条台词` / `显示 xx 条台词`，繁中 `顯示 1 條台詞` / `顯示 xx 條台詞`）。

4. **封面卡片组件标题最多 2 行与同排等高对齐（`C-11.5 Media Card`）**：
   - 覆盖全应用所有复用封面卡片组件与自适应网格的界面：Workbench（Recent 视频与摘录集、Library 一级文件夹、Library 二级剧集、Excerpt 一级摘录集）以及播放页弹层（Playback Overlay → Video Playlist、Command Panel → Recent Videos / Recent Excerpt Lists）。
   - 封面卡片标题（文件夹名称 / 摘录集名称）由最多 1 行改为最多显示 2 行，超出 2 行尾部省略 `...`；摘录集卡片描述（Description）仍保持最多 1 行不变。
   - 同一排卡片的标题区域高度统一由该排标题高度最大的卡片决定：全排均为 1 行标题时按 1 行高度占位；同排存在任意卡片折成 2 行时，该排全部卡片标题区域均按 2 行高度占位（1 行标题文字顶部对齐、下方留空），使同排下方的副信息行（`EPxx` 与观看状态徽章 / 摘录集描述）及卡片 Hover/Selected 背景框底边严格水平对齐；不同排之间互不影响。

5. **远程文件夹保留 `Open Folder`（及表格 `Open Subtitle Folder`）并拦截弹出右下角 Toast**：
   - 适用范围覆盖全部打开本地目录的菜单项：Library 一级文件夹卡片菜单、Library 二级详情页顶部 `...` 菜单、全部视频卡片菜单（Recent → Videos、Library 二级剧集、Playback Overlay → Video Playlist、Command Panel → Recent Videos）中的 `Open Folder`，以及 Search 与 Excerpt 二级表格行菜单中的 `Open Subtitle Folder`。
   - 对于远程文件夹（WebDAV / SMB / FTP / NFS）及其下属视频与字幕，保留对应菜单项；用户点击后拦截操作、不调用系统文件管理器，并在界面右下角弹出 Toast（`C-09.1`）：
     - 图标：`warning`
     - 持续时间：`3 秒`
     - 文案（末尾无句号）：
       - 英文：`Only local folders can be opened`
       - 简体中文：`仅支持打开本地文件夹`
       - 繁体中文：`僅支援開啟本機資料夾`

# 验收标准

1. **批量选择退出按钮样式正确**：在 Search 与 Excerpt 二级表格进入批量选择模式，工具栏第一行右侧 `Exit Selection` 显示为标准 Neutral 样式按钮（图标、位置、Tooltip 与无障碍聚焦无退步）。
2. **Workbench 三处信息右对齐且窄宽无多余留白**：
   - Library 一级与 Excerpt 一级在较宽窗口下，统计文本贴齐内容区右边界；拉窄窗口使统计文本换行后，统计文本靠左位于第二行，第一行搜索框自动拉宽使最右侧按钮严格贴齐内容区右边界。
   - File 页面顶部状态指示器在闲置、进行中、已完成与失败状态下均贴齐内容区右边界；超长文件夹名发生尾部省略时仍贴齐右边界且与左侧按钮至少保持 `16px` 间距；无文件夹空状态居中布局无退步。
3. **Excerpt 二级详情页 4 处文案全部统一为 `cues`**：切换英文、简体中文、繁体中文验证 Excerpt 二级详情页 Cover Summary 计数、表格工具栏计数、搜索框占位提示与 Filter 弹窗确认按钮均显示对应 `cues` / `台词` / `台詞` 文案，其他页面与按钮文案未受影响。
4. **封面卡片 2 行标题与同排对齐表现准确**：在 Workbench 各卡片页及播放页弹层（Video Playlist、Command Panel）中，长标题最多显示 2 行并尾部省略；同排既有 1 行标题又有 2 行标题时，1 行标题顶部对齐且该排副信息行与卡片底边完全水平齐平；全排均为 1 行标题时不产生多余第 2 行空白。
5. **远程文件夹打开拦截与 Toast 正确**：在 Library 文件夹卡片、Library 详情页 `...` 菜单、各处视频卡片（含播放页弹层与 Command Panel）点击 `Open Folder`，以及在 Search / Excerpt 表格点击远程字幕行的 `Open Subtitle Folder`，均不调起访达并在右下角弹出持续 3 秒、带 `warning` 图标的对应三语文案 Toast；本地文件夹与本地文件的打开/定位行为保持正常无退步。