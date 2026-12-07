# 版本

`main`

# 关联设计

- `docs/human/design/workbench/Settings and Localization.md`
- `docs/human/design/playback/Playback Core.md`
- `docs/human/design/playback/Command Panel.md`
- `docs/human/design/playback/Controller.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/Toast Usage Registry.md`

# 需求描述

调整设置窗口中的解码模式、播放快进与快退间隔、默认当前台词选择、非 ASS 字幕默认字号及静态图片色彩渲染基准。本次变更不涉及数据库结构变更。

## 1. 设置项增删改总览与多语言词条

各分类卡片中的设置项增删改、控件规格、默认值与三语文案如下：

| 所属分类与分组 | 英文文案 | 简体中文 | 繁体中文 | 控件与取值规格 | 默认值与升级兼容 |
| --- | --- | --- | --- | --- | --- |
| `General -> Appearance` | （移除原 `HDR Screenshot` 行及上方分隔线） | （移除原 `HDR 截图` 行及上方分隔线） | （移除原 `HDR 截圖` 行及上方分隔线） | `Appearance` 卡片仅保留 `Appearance Mode` 一行，同步移除对应无障碍焦点节点与废弃词条 | 忽略本地历史开关记录，静态图片统一按标准动态范围渲染 |
| `Play -> Decode` | `Decoder`：`Hardware` / `Software`（移除 `Auto`） | `解码器`：`硬件解码` / `软件解码`（移除 `自动`） | `解碼器`：`硬體解碼` / `軟體解碼`（移除 `自動`） | `C-02.4 Segmented Control` 双项分段，同步移除第 3 项无障碍节点与废弃词条 | 默认 `Hardware`；本地历史保存为原 `Auto` 或未设置时自动归为 `Hardware`，已选 `Software` 的保持不变 |
| `Play -> Play`（位于 `Auto Switch Gap` 下方第 1 行） | `Seek Forward Interval` | `快进间隔` | `快轉間隔` | `C-01.4 Number Field`，范围 `1 ~ 60`，步进 `1`，右侧固定单位 `s` | 默认 `5 s`，跨应用重启持久化 |
| `Play -> Play`（位于 `Seek Forward Interval` 下方） | `Seek Backward Interval` | `快退间隔` | `倒轉間隔` | `C-01.4 Number Field`，范围 `1 ~ 60`，步进 `1`，右侧固定单位 `s` | 默认 `5 s`，跨应用重启持久化 |
| `Play -> Play`（位于 `Seek Backward Interval` 下方） | `Default Current Cue`；选项：`First Matching Cue` / `Last Matching Cue` | `默认当前台词选择`；选项：`符合要求的第一句` / `符合要求的最后一句` | `預設目前台詞選擇`；选项：`符合要求的第一句` / `符合要求的最後一句` | 触发按钮宽 `--width-settings-popup`，展开 `C-04.1 Dropdown Menu`（`Radio Menu Item`，菜单宽度不小于触发器且完整容纳单行选项文字不截断） | 默认选中 `Last Matching Cue`（`符合要求的最后一句`），跨应用重启持久化 |
| `Subtitle -> Text` | `Size`（文案不变） | `字号`（文案不变） | `字級`（文案不变） | `C-01.4 Number Field`（既有范围 `1 ~ 200`、单位 `px` 不变） | 全新默认及点击底部 `Restore Defaults` 恢复值由 `28 px` 改为 `70 px`；本地已保存过自定义字幕样式的保持原保存值不变 |

## 2. 各设置项生效规则

1. **硬件解码与软件解码**：
   - 选中 `Hardware` 时优先使用硬件加速解码，当设备不支持对应编码规格或硬件解码失败时自动回退至软件解码；选中 `Software` 时强制使用软件解码。
2. **快进间隔与快退间隔**：
   - 修改后立即生效于视频播放界面：按下快进或快退快捷键（含用户自定义键位与长按连发），以及使用手柄方向左/右键与左摇杆左/右拨动时，分别按当前设定的 `Seek Forward Interval` 与 `Seek Backward Interval` 秒数跳转。
   - 播放页左上角跳转反馈（`+ {N}s` / `- {N}s`、`+ {N}秒` / `- {N}秒`）按实际单次或连续累加跳转秒数展示。
3. **静态图片统一使用标准动态范围（SDR）渲染**：
   - 底层保留高动态范围静态图渲染能力，运行态固定使用标准动态范围静态图输出。
   - 高动态范围（`HDR10`、`HDR10+`、`HLG`）与杜比视界视频在全部 5 处静态图片——① 播放页无字幕/带字幕截图、② 播放页进度条悬停预览缩略图、③ 台词长截图预览与复制/导出、④ Anki 导出卡片配图、⑤ 后续生成的媒体库自动提取封面——一律按与关闭系统 HDR 时一致的标准动态范围画面输出；普通 SDR 视频静态图及开启系统 HDR 时的实时视频播放画面表现保持不变。
4. **默认当前台词选择**：
   - 在任意播放时间点解析「当前台词」时（涵盖 ASS 同时间戳多行及非 ASS 同时间戳多条台词），保持既有的目标时间段优先级（当前时刻存在多条长短重叠台词时优先最短时长、同长取较晚结束与较晚开始的时间段），并在命中的同一时间段多句台词中按设置选取首句或末句：

| 当前播放时间位置 | 选中 `First Matching Cue`（`符合要求的第一句`） | 选中 `Last Matching Cue`（`符合要求的最后一句`，默认） |
| --- | --- | --- |
| 当前时间点存在正在显示的台词 | 取命中时间段内按字幕流排列顺序的第 1 句台词 | 取命中时间段内按字幕流排列顺序的最后 1 句台词 |
| 当前时间点处于两句台词之间的空白间隙 | 回退至当前时间点之前最近开始的时间段，取该时间段内第 1 句台词 | 回退至当前时间点之前最近开始的时间段，取该时间段内最后 1 句台词 |
| 当前时间点位于全片首句台词之前 | 定位至全片最早出现的时间段，取该时间段内第 1 句台词 | 定位至全片最早出现的时间段，取该时间段内最后 1 句台词 |

   - **两处联动作用范围**：修改后立即生效于后续触发的 ① **打开 `Playback Overlay` 时的初始焦点台词**（`Current` 模块默认聚焦台词，以及同次打开浮层切换到 `Collage` 时的初始默认勾选台词）；② **`Command Panel` 一级界面的 `Paste Current Cue`（粘贴当前台词）**（从普通视频播放页或 `Playback Overlay -> Video Playlist` 剧集卡片列表打开 `Command Panel` 时，右侧预览与粘贴至顶部搜索框的台词）。

## 3. 防退步边界

1. 从 `Playback Overlay` 的 `Current`、台词 `Playlist` 或 `Collage` 模块（已聚焦具体台词时）打开 `Command Panel`，`Paste Current Cue` 继续取该浮层当前聚焦的台词不变。
2. 播放页 `Replay Current Cue`（重播当前台词）跳回命中时间段起始时刻继续播放的规则保持不变。
3. ASS / SSA 字幕仍按字幕文件自身定义的字号与排版渲染，不受 `Settings -> Subtitle -> Size` 默认值调整影响；本地磁盘已生成的既有媒体库封面文件不主动重算覆盖。
4. `Settings` 窗口的无障碍光圈遍历顺序（按更新后的在场可用控件从上到下、从左到右遍历）、下拉菜单模态屏蔽与切换分类自动收起规则保持不变。

# 验收标准

1. **解码器双项与默认态验证**：
   - 打开 `Settings -> Play`，确认 `Decode` 分组仅显示 `Hardware` 与 `Software` 两项且默认选中 `Hardware`；切换英 / 简 / 繁三语及无障碍 `Tab` 遍历正常无残留项，切换硬解/软解后打开视频正常播放。
2. **快进间隔与快退间隔验证**：
   - 在 `Settings -> Play` 的 `Play` 分组中，确认 `Auto Switch Gap` 下方依次显示 `Seek Forward Interval` 与 `Seek Backward Interval`（默认均为 `5 s`，`−` / `+` 步进 `1 s`，边界钳制在 `1 ~ 60 s`）；分别改为不同秒数（如快进 `10 s`、快退 `3 s`）后，在播放页按快进/快退快捷键（含长按连发）及手柄左右方向/摇杆，确认进度跳转秒数与左上角 `+ {N}s` / `- {N}s` 累加反馈一致，重启应用后设置保留。
3. **非 ASS 字幕默认字号 `70` 验证**：
   - 在 `Settings -> Subtitle` 点击底部 `Restore Defaults`，确认 `Size` 变为 `70 px` 且此时 `Restore Defaults` 按钮进入禁用态（悬停 1 秒显示已在默认值提示）；修改 `Size` 为其他数值后按钮恢复可用，播放外挂 SRT 字幕视频时画面字号实时跟随。
4. **移除 `HDR Screenshot` 与 5 处静态图统一 SDR 验证**：
   - 打开 `Settings -> General`，确认 `Appearance` 分组仅显示 `Appearance Mode` 一行，不再出现 `HDR Screenshot` 开关；
   - 在开启系统 HDR 的显示器上播放 HDR 或杜比视界视频，确认实时播放画面仍保持 HDR 高动态范围效果，而复制实时截图、悬停进度条查看缩略图、打开 `Collage` 预览并导出长截图、导出 Anki 卡片配图以及新索引文件夹生成的自动封面，5 处静态图片明暗色彩彼此一致且均为标准动态范围画面。
5. **默认当前台词选择与两处联动验证**：
   - 准备带有同时间戳双语上下两句台词的视频（如上排外语、下排中文），在 `Settings -> Play` 打开 `Default Current Cue` 下拉菜单，确认默认选中 `Last Matching Cue`（三语切换完整显示无截断）：
     1. 保持 `Last Matching Cue` 时，分别在台词显示中途、两句台词空白间隙及片头首句之前：① 打开 `Playback Overlay`，确认 `Current` 默认聚焦下排最后一句（切到 `Collage` 同样默认勾选该句）；② 返回播放页直接打开 `Command Panel`，确认 `Paste Current Cue` 预览并粘贴进搜索框的也是最后一句；
     2. 切换为 `First Matching Cue` 后重复上述三个时间位置的操作，确认 `Playback Overlay` 初始焦点（及 `Collage` 初始勾选）与播放页打开 `Command Panel` 的 `Paste Current Cue` 均变为上排第一句；而在 `Playback Overlay -> Current` 手动上下移动到另一句后再按 `K` 打开 `Command Panel`，`Paste Current Cue` 仍保持取刚才手动聚焦的那一句。
