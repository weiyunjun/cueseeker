# 版本

`main`

# 关联设计

- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/Icon Registry.md`
- `docs/human/design/ui/Toast Usage Registry.md`
- `docs/human/design/workbench/Excerpt and Export.md`

# 需求描述

统一全应用台词时间范围（`Time Range`）为毫秒级格式并按所属视频总时长对齐小时位，调整工作台表格 `Time Range` 列最小宽度并移除鸡肋的「复制时间范围」菜单项，同步补齐视频封面卡片、`Library` 二级 `Cover Summary`、`File` 文件行与 `File Info` 详情弹窗的时长展示规范，并将 `Export to Anki` 与 `Collage` 长截图导出的默认文件名统一为精确到秒且不含多余 `.` 的时间后缀。本次变更保持当前数据库结构版本 `72` 不变（无数据库版本升级或降级，旧版客户端与既有版本 `72` 数据库完全兼容，且既有已入库媒体无需重新索引即可直接呈现新时间格式）。

## 1. 全应用台词时间范围、视频进度与时长展示规范

| 界面 / 数据位置 | 精度与取整 | 小时位显示规则 | 格式与显示示例 |
| --- | --- | --- | --- |
| **全界面台词 `Time Range`**（工作台 `Search` 表格与 `Excerpt` 二级表格［含划选复制与批量 `Copy Table`］、`Export to Anki` 导出的 `Time Range` 字段、播放页 `Playback Overlay` 的 `Current` / `Playlist` / `Collage` 右侧字幕流、`Command Panel -> Search Results`） | **毫秒级**（固定 3 位补零毫秒 `.SSS`） | 所属视频总时长按秒向下取整 **`>= 1` 小时（`3600` 秒）** 时，起止两侧均强制显示 `2+` 位小时位（不足 1 小时补 `00:`，超百小时按总时长实际小时位数补前导零）；视频总时长未知（如原视频已移走的失效摘录行或未探测出总时长）时，以**该条台词自身结束时间 `>= 1` 小时**作为强制两侧显示小时位的兜底条件 | `< 1` 小时视频：`15:18.120 - 15:21.450`<br>`>= 1` 小时视频：`00:15:18.120 - 00:15:21.450`、`00:59:58.050 - 01:00:02.400` |
| **4 处视频封面卡片左下角角标**（`C-08.3 Cover Badge`：工作台 `Recent -> Videos`、`Library` 二级剧集网格、播放页 `Playback Overlay -> Video Playlist`、`Command Panel -> Recent Videos`） | **秒级**（不带毫秒，按秒向下取整） | 与播放器底栏进度条一致：视频总时长按秒向下取整 **`>= 1` 小时** 时，斜杠左右两侧均强制显示 `2+` 位小时位；未知总时长时仅显示已播放时间（按其自身是否达 1 小时显示 `MM:SS` 或 `HH:MM:SS`） | `< 1` 小时视频：`00:00/24:12`、`05:30/24:12`<br>`>= 1` 小时视频：`00:00:00/01:30:00`、`00:15:20/01:30:00` |
| **`Library` 二级顶部 `Cover Summary` 进度行**（`L-04.3`，`Resume` 态） | **秒级**（不带毫秒，按秒向下取整） | 同视频封面卡片角标：目标剧集总时长按秒向下取整 **`>= 1` 小时** 时，斜杠左侧当前进度同样强制补齐 `2+` 位小时位 | `< 1` 小时视频：`EP01  05:30 / 24:12`<br>`>= 1` 小时视频：`EP01  00:15:20 / 01:30:00` |
| **`File` 页面单集分组内视频文件行副标题 `<时长>`**（`L-04.6`） | **秒级**（不带毫秒，统一改为**按秒向下取整**） | 视频总时长按秒向下取整 `< 1` 小时无小时位，`>= 1` 小时显示 `2+` 位小时位（未知或缺失时照常省略该项） | `24:12`、`01:42:05` |
| **`File Info` 详情弹窗视频 `Duration` 行**（`L-06.8`） | **毫秒级**（四舍五入至最近 1 毫秒，固定 3 位补零毫秒 `.SSS`） | 视频总时长 `< 1` 小时显示 `MM:SS.SSS`，`>= 1` 小时显示 `HH:MM:SS.SSS`（超百小时按实际小时位数；未知或缺失时仍显示 `-`） | `24:12.800`、`01:42:05.320` |

## 2. 表格 `Time Range` 列宽调整与移除「复制时间范围」

1. **表格 `Time Range` 列最小宽度调整（`L-05.5`）**：
   - 工作台 `Search` 与 `Excerpt` 二级详情表格中，`Time Range` 列的**最小宽度由 `140pt` 上调为 `220pt`**，**列宽权重保持 `2` 不变**（其余列的固定宽度、最小宽度与权重均保持不变），确保 `99` 小时内的毫秒级时间范围在任意窗口宽度下均稳定单行完整显示，不因折行撑高单行台词的行高。
2. **移除「复制时间范围」菜单项与对应轻提示（`C-04.1`）**：
   - 从工作台 `Search` 表格与 `Excerpt` 二级详情表格的行菜单（右键菜单与行尾 `dots-three` 按钮菜单）中彻底移除 `Copy Time Range` / `复制时间范围` / `拷貝時間範圍`；
   - 同分组内的 `Copy Cue Text`、`Copy Deep Link`、`Copy Cue Group Text`（仅开启展示台词组时显示）顺序与可用性规则保持不变；
   - 同步移除 `Time Range Copied` / `已复制时间范围` / `已拷貝時間範圍` 轻提示词条。

## 3. `Export to Anki` 与 `Collage` 导出默认文件名统一

1. **统一导出时间后缀格式**：
   - 统一使用本地时区、精确到秒且扩展名前不含 `.` 的 `yyyy-MM-dd HH-mm-ss`（例如 `2026-12-10 04-18-54`），前缀与时间后缀之间统一以 ` - `（两侧各 1 个英文空格的短横线）连接。
2. **两处导出的默认文件名规则**：
   - **`Export to Anki`（`L-06.5`）**：每次打开弹窗时默认生成的 `File Name` 改为 `CueSeeker - yyyy-MM-dd HH-mm-ss.apkg`（例如 `CueSeeker - 2026-12-10 04-18-54.apkg`）；
   - **`Playback Collage` 导出长截图（`L-08.6`）**：点击导出打开系统保存面板时的默认文件名改为 `<Display Title> - yyyy-MM-dd HH-mm-ss.png`（例如 `Ave Mujica - 01 - 2026-12-10 04-18-54.png`），不再包含台词起止时间戳或已选台词条数。若 `Display Title` 含 `/`、`:` 或不可见控制字符则替换为 `-`，去除前导 `.` 与首尾空白后若为空则回退为 `CueSeeker`。

## 4. 防退步边界

- 播放器底栏左右时间显示（`C-12.2`）、进度条悬停时间胶囊（`C-12.4`）、左上角快进/快退与视频首尾边界反馈第二行（`C-09.5`）保持既有秒级规范不变；
- 普通模式下对表格 `Time Range` 单元格的鼠标拖选、双击、三击选词复制，以及批量选择模式下的 `Copy Table` 保持可用；
- `Export to Anki` 弹窗的手动改名校验、自动补齐 `.apkg` 后缀，以及 `Collage` 长截图图像拼接与复制到剪贴板逻辑保持不变。

# 验收标准

1. **全界面毫秒级 `Time Range`、1 小时补零与免重索引生效**：
   - 直接使用既有版本 `72` 媒体库启动应用（不执行重新索引），在 `Search`、`Excerpt` 二级详情页、播放页 `Playback Overlay`（`Current`、`Playlist`、`Collage` 右侧）及 `Command Panel -> Search Results` 中分别查看 `< 1` 小时视频与 `>= 1` 小时视频的台词：`< 1` 小时视频均显示为 `MM:SS.SSS - MM:SS.SSS`；`>= 1` 小时视频中哪怕位于前 59 分钟的台词也统一显示为 `00:MM:SS.SSS - 00:MM:SS.SSS`；对 `Excerpt` 中原视频已被移走但台词时间在 1 小时以上的失效行，同样保留两侧 `HH:MM:SS.SSS` 小时位。
   - 在 `Search` 或 `Excerpt` 表格缩小窗口宽度，确认 `Time Range` 列缩至最小宽度 `220pt` 时含 2 位小时的毫秒时间范围仍保持单行不折行；批量选择执行 `Copy Table` 及 `Export to Anki`（包含 `Time Range` 项）后，粘贴出的表格文本与导入 Anki 的卡片 `Time Range` 字段均为上述毫秒级新格式。
2. **移除「复制时间范围」菜单项**：
   - 在 `Search` 表格与 `Excerpt` 二级详情表格中（分别在关闭与开启台词组展示、有效行与失效行下）右键行或点击行尾 `dots-three` 按钮，确认菜单中已无 `Copy Time Range` / `复制时间范围` / `拷貝時間範圍`，其余复制项与划选单元格文字复制正常。
3. **视频封面卡片、`Cover Summary`、`File` 列表行与 `File Info` 时长对齐**：
   - 查看总时长 `>= 1` 小时视频在未观看（`0` 进度）及观看进度不足 1 小时状态下的 4 处封面卡片（`Recent -> Videos`、`Library` 二级、`Playback Overlay -> Video Playlist`、`Command Panel -> Recent Videos`）左下角角标，以及 `Library` 二级顶部 `Cover Summary` 的 `Resume` 进度文字，确认均按秒级强制补齐左侧 `00:` 小时位（如 `00:00:00/01:30:00`、`00:15:20/01:30:00`、`EP01  00:15:20 / 01:30:00`），不出现毫秒；
   - 在 `File` 页面查看同一视频的单集文件行副标题时长与封面卡片总时长秒数一致（均为秒级向下取整），右键打开该视频的 `Get Info`（`File Info`），确认 `Duration` 行精确显示到 3 位毫秒（如 `24:12.800` 或 `01:42:05.320`）。
4. **两处导出默认文件名**：
   - 打开 `Export to Anki` 弹窗，确认 `File Name` 默认预填为 `CueSeeker - yyyy-MM-dd HH-mm-ss.apkg`；在播放页打开 `Playback Overlay -> Collage` 点击导出，确认系统保存面板默认文件名为 `<Display Title> - yyyy-MM-dd HH-mm-ss.png`，扩展名前均无多余 `.` 且精确到秒。
