# 版本

main

# 关联设计

- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/Tooltip Usage Registry.md`
- `docs/human/design/ui/Toast Usage Registry.md`
- `docs/human/design/workbench/Library and File.md`
- `docs/human/design/workbench/Excerpt and Export.md`
- `docs/human/design/workbench/Settings and Localization.md`
- `docs/human/design/playback/Command Panel.md`

# 需求描述

1. **访达定位菜单统一（`Reveal in Finder`）、跨页跳转菜单与系统菜单标点规范**
   - **访达定位统一**：将 `Library`、`Recent -> Videos`、`File` 各级文件夹与视频/字幕卡片菜单中的 `Open Folder`，以及 `Search`、`Excerpt` 表格行菜单中的 `Open Subtitle Folder`，统一改为 **`Reveal in Finder`**（简：**`在访达中显示`** / 繁：**`在 Finder 中顯示`**）。点击本地文件夹卡片的该菜单项时，与点击本地视频或字幕一致，改为在访达中打开其父目录并高亮选中该文件夹；对远程文件夹或远程文件点击该项时，轻提示同步改为 **`Only local items can be revealed in Finder`**（简：**`仅本地项目支持在访达中显示`** / 繁：**`僅本機項目支援在 Finder 中顯示`**）。
   - **最近摘录集跳转菜单**：`Recent -> Excerpt Lists` 卡片菜单项由 `View in Excerpt` 改为 **`Go to Excerpt List`**（简：**`前往摘录集`** / 繁：**`前往摘錄集`**）。
   - **系统菜单设置项省略号**：顶部系统菜单栏应用菜单中的英文 `Settings...` 规范为单字符省略号 **`Settings…`**。

2. **`Library` 二级详情真实配对字幕计数、全界面英文单复数补齐与媒体库术语统一**
   - **`Library` 二级详情页统计栏**：顶部封面摘要区的字幕数量改为统计当前单层文件夹（不含子文件夹，与下方视频网格范围一致）已配对入库的有效字幕真实总数；英文状态下视频数与字幕数各自按是否为 `1` 独立区分单复数，以两个半角空格拼接（如 `1 video  2 subtitles`、`2 videos  1 subtitle`；简/繁维持 `%d 个视频  %d 个字幕` / `%d 部影片  %d 個字幕`）。
   - **全界面其余单复数分支补齐**：

     | 界面位置与触发条件 | 英文（数量为 `1`） | 英文（数量不为 `1`） | 简中 / 繁中（有变更时列出） |
     | --- | --- | --- | --- |
     | `Search` 与 `Excerpt` 表格批量选择栏左侧已选计数（按总可选行数是否为 `1` 区分） | `%1$d / 1 row selected` | `%1$d / %2$d rows selected` | 保持不变 |
     | `Playback Overlay -> Collage` 底栏左侧已选计数（按总台词数是否为 `1` 区分） | `%1$d / 1 cue selected` | `%1$d / %2$d cues selected` | 保持不变 |
     | `Search` 与 `Excerpt` 表格批量选择栏点击 `Copy Deep Links` 时的轻提示（按实际复制有效条数是否为 `1` 区分） | `Deep Link Copied` | `Deep Links Copied` | `1` 条：`已复制 Deep Link` / `已拷貝 Deep Link`；多条保持复数 |
     | `Task` 面板 `Export to Anki` 排队中与已完成/未完成卡片计数 | `1 card` | `%d cards` | 保持不变 |
     | `Task` 面板与 `Task Info` 中 `Export to Anki` 实时进度（同步将 `unsuccessful` 改为 `failed`） | `%1$d / 1 card exported, %2$d failed` | `%1$d / %2$d cards exported, %3$d failed` | 保持不变 |
     | `Task` 面板与 `Task Info` 中 `Export to Anki` 全部卡片导出失败原因 | `Failed to export card.` | `All cards failed to export.` | `全部卡片导出失败。` / `全部卡片匯出失敗。` |

   - **`Library` 通用视频术语统一**：`Library` 一级文件夹卡片右下角数量徽章由 `1 episode` / `%d episodes`（`1 集` / `%d 集`）统一改为 **`1 video` / `%d videos`**（简：**`1 个视频` / `%d 个视频`**；繁：**`1 部影片` / `%d 部影片`**）；`Library` 一级总览无视频与二级详情无视频的空状态提示统一改为 **`No videos yet.`**（简：**`暂无视频。`** / 繁：**`尚無影片。`**）。

3. **摘录模块原子单位（`Cue`）与台词队列播放切句 HUD 统一**
   - **摘录集（`Excerpt List`）与单条台词（`Cue`）区分**：集合称 `Excerpt List`（简：`摘录集` / 繁：`摘錄集`），内部单条条目统一称 `cue`（简：`台词` / 繁：`台詞`）。相关界面文案统一如下：

     | 界面位置 | 英文目标文案 | 简体中文目标文案 | 繁体中文目标文案 |
     | --- | --- | --- | --- |
     | `Excerpt` 一级总览无摘录集空状态 | `Create an excerpt list to save cues.` | `创建摘录集以保存台词。` | `建立摘錄集以儲存台詞。` |
     | `Excerpt` 二级详情无台词空状态 | `Save cues from Search, Playback Overlay, or Command Panel.` | `可从搜索、播放浮层或命令面板保存台词。` | `可從搜尋、播放浮層或指令面板儲存台詞。` |
     | `Excerpt` 二级详情搜索无结果提示 | `No matching cues found.` | `未找到匹配的台词。` | `找不到相符的台詞。` |
     | `Excerpt` 二级详情右键菜单、批量按钮与移除确认弹窗标题 | `Remove Cue` | `移除台词` | `移除台詞` |
     | `Excerpt` 二级详情单行移除确认弹窗正文（填入当前摘录集名称） | `This cue will be removed from “%@”. The original cue will not be deleted.` | `该台词将从“%@”中移除。原始台词不会被删除。` | `此台詞將從「%@」中移除。原始台詞不會被刪除。` |
     | `Excerpt` 二级详情批量移除 `1` 条确认弹窗正文 | `Remove this cue from “%@”?` | `确定要从“%@”中移除这条台词吗？` | `確定要從「%@」中移除這條台詞嗎？` |
     | `Excerpt` 二级详情批量移除多条确认弹窗正文 | `Remove %1$d cues from “%2$@”?` | `确定要从“%2$@”中移除这 %1$d 条台词吗？` | `確定要從「%2$@」中移除這 %1$d 條台詞嗎？` |
     | 删除摘录集确认弹窗正文 | `The excerpt list “%@” will be deleted. The original cues will not be deleted.` | `摘录集“%@”将被删除。原始台词不会被删除。` | `摘錄集「%@」將被刪除。原始台詞不會被刪除。` |
     | 摘录集表格移动失败轻提示 | `Couldn’t move the cue` | `移动台词出错` | `移動台詞時發生錯誤` |
     | 摘录集表格复制失败轻提示 | `Couldn’t duplicate the cue` | `复制台词出错` | `複製台詞時發生錯誤` |
     | 保存/移动/复制至已含该台词的摘录集轻提示 | `This cue already exists in “%@”` | `“%@”中已存在该台词` | `「%@」中已有此台詞` |
     | 播放浮层移除台词后的 HUD | `Cue Removed` | `已移除台词` | `已移除台詞` |

   - **台词队列播放切句 HUD 合并统一**：无论从 `Search` 搜索结果还是从 `Excerpt` 摘录集进入台词队列播放，切换上一条/下一条、连续跳转、首末条边界与无可用条目的播放 HUD 不再区分 `Result` 与 `Excerpt`，统一使用 **`Previous Cue`** / **`Previous Cue ×%d`**、**`Next Cue`** / **`Next Cue ×%d`**、**`Already at First Cue`**、**`Already at Last Cue`**、**`No Available Cues`**（简：`上一条台词` / `上一条台词 ×%d`、`下一条台词` / `下一条台词 ×%d`、`已经是第一条台词`、`已经是最后一条台词`、`没有可用的台词`；繁：`上一條台詞` / `上一條台詞 ×%d`、`下一條台詞` / `下一條台詞 ×%d`、`已經是第一條台詞`、`已經是最後一條台詞`、`沒有可用的台詞`）。

4. **工作台、弹窗、任务报错、播放页、设置窗口与悬停/轻提示精简及规范化**
   - **远程连接弹窗报错多语言实时适配**：`WebDAV Folder`、`SMB Folder`、`FTP Folder` 与 `NFS Folder` 弹窗在连接校验或目录浏览失败时，不再在简/繁界面直接显示英文错误描述，改为按当前应用语言实时展示对应的简/繁/英本地化错误信息（弹窗打开期间切换应用语言同步刷新）。
   - **顶栏与底栏面板入口悬停提示独立**：播放页与播放浮层顶栏右侧命令面板图标、播放页底栏右侧播放浮层图标的悬停提示改为独立使用面板名称（去掉动词 `Open / 打开 / 開啟`），`Settings -> Shortcuts` 中的快捷键动作名称仍保留动词。
   - **各模块具体文案修订表**（表中标注 `（不变）` 的语种保持现行文案不动）：

     | 界面位置 | 英文目标文案 | 简体中文目标文案 | 繁体中文目标文案 |
     | --- | --- | --- | --- |
     | `Excerpt` 二级详情顶部创建日期 | `Created on %@` | （不变） | （不变） |
     | `File` 页顶栏状态栏：全部文件夹索引完成 | （不变） | `已索引全部文件夹` | `已索引全部資料夾` |
     | `File` 页顶栏状态栏：单文件夹索引完成 | （不变） | `已索引：%@` | `已索引：%@` |
     | `File` 页进入文件夹后无已入库内容空状态 | `No indexed items in this folder.` | `此文件夹中没有已入库的项目。` | `此資料夾中沒有已入庫的項目。` |
     | `Search` 与 `Excerpt` 表格批量选择栏操作提示 | `Click a row to select, Shift+click for a range` | `点击行选择，Shift+点击连选` | `點擊行選取，Shift+點擊連選` |
     | `Excerpt` 表格行状态圆点悬停提示：文件夹已移出库 | `Folder Not in Library` | `文件夹不在媒体库中` | `資料夾不在媒體庫中` |
     | `Excerpt` 表格行状态圆点悬停提示：字幕文件缺失 | `Subtitle file is missing` | `字幕文件缺失` | `字幕檔案遺失` |
     | `Excerpt` 表格行状态圆点悬停提示：视频文件缺失 | `Video file is missing; subtitle is still available` | `视频文件缺失，字幕仍可用` | `影片檔案遺失，字幕仍可使用` |
     | `Rename Folder` 弹窗输入框下方说明 | `The folder itself will be renamed.` | `文件夹本身会被重命名。` | `資料夾本身會被重新命名。` |
     | `Rename Files` 弹窗输入框下方说明 | `The video and subtitle files will be renamed.` | `视频和字幕文件会被重命名。` | `影片與字幕檔案會被重新命名。` |
     | `Edit Cover` 与摘录集弹窗封面格式说明 | `Supports JPG, JPEG, PNG, and GIF up to 20 MB.` | （不变） | （不变） |
     | 添加本地文件夹的系统选目录面板标题 | `Choose Folder` | `选择文件夹` | `選擇資料夾` |
     | 移除文件夹二次确认弹窗标题 | `Remove Folder` | `移除文件夹` | `移除資料夾` |
     | 移除文件夹二次确认弹窗正文（本地与远程共用） | `Remove “%@” from CueSeeker? Original files will not be deleted.` | `要从字幕求索中移除“%@”吗？原始文件不会被删除。` | `要從字幕求索中移除「%@」嗎？原始檔案不會被刪除。` |
     | `Filter` 筛选弹窗字符数分组标题 | `Characters` | （不变） | （不变） |
     | `File Info`、`Folder Info`、`Rename Folder` 与 `Task Info` 位置标签 | `Location` | （不变） | （不变） |
     | `File Info` 视频详情音频分组内的音轨名称标签 | `Track Name` | （不变） | （不变） |
     | `File Info` 视频与字幕详情底部分组标题 | `Details` | （不变） | （不变） |
     | `Task` 任务面板弹窗顶部标题 | `Tasks` | （不变） | （不变） |
     | `Task` 失败原因：导出 Anki 无可导出项 | `No Anki cards to export.` | `没有可导出的 Anki 卡片。` | `沒有可匯出的 Anki 卡片。` |
     | `Task` 失败原因：导出 Anki 遇文件正在重命名 | `These files are being renamed.` | `这些文件正在重命名。` | `這些檔案正在重新命名。` |
     | `Task` 失败原因：创建 Anki 导出包失败 | `Couldn’t create Anki package: %@` | `无法创建 Anki 导出包：%@` | `無法建立 Anki 匯出包：%@` |
     | `Task` 失败原因：写入 Anki 导出数据失败（原 4 类底层数据操作失败统一去技术黑话） | `Couldn’t write Anki package data: %@` | `无法写入 Anki 导出数据：%@` | `無法寫入 Anki 匯出資料：%@` |
     | `Task` 失败原因：Anki 导出外部处理进程异常退出 | `%1$@ failed (code %2$d).` | `%1$@ 失败（错误码 %2$d）。` | `%1$@ 失敗（錯誤碼 %2$d）。` |
     | `Task` 失败原因：目录扫描阶段中断（消除两句粘连与“索引发布”内部术语） | `Couldn’t finish scanning “%2$@”. Index was not updated: %1$@` | `未能完成扫描“%2$@”，索引未更新：%1$@` | `未能完成掃描「%2$@」，索引未更新：%1$@` |
     | `Task` 失败原因：视频匹配阶段中断（同上） | `Couldn’t finish matching videos in “%2$@”. Index was not updated: %1$@` | `未能完成匹配“%2$@”中的视频，索引未更新：%1$@` | `未能完成配對「%2$@」中的影片，索引未更新：%1$@` |
     | `Task` 面板移除进行中 `Export to Anki` 任务确认正文 | `Exporting “%@” will stop and move to Incomplete. Any exported cards will be discarded.` | （不变） | （不变） |
     | `Task` 面板移除进行中 `Index` 任务确认正文 | `Indexing will stop and move to Incomplete. Already-indexed folders will keep their data.` | （不变） | （不变） |
     | `Task` 面板移除进行中 `Add Folder` 任务确认正文 | `Adding “%@” will stop and move to Incomplete. The folder will not be added, and any indexed data will be removed.` | （不变） | （不变） |
     | `Task` 面板删除非导出任务历史记录确认正文 | `Only this record will be deleted. Changes made by the task will not be undone.` | `仅删除此条记录，不会撤销该任务已做的更改。` | `僅刪除此筆記錄，不會復原該任務已做的變更。` |
     | `Command Panel` 一级菜单底部退出项 | `Quit CueSeeker` | （不变） | （不变） |
     | `Playback Overlay -> Playlist` 无已入库内容提示 | `No indexed items in this playlist.` | `此播放列表中没有已入库的项目。` | `此播放列表中沒有已入庫的項目。` |
     | `Settings -> General -> Appearance` 外观行标题 | `Appearance` | `外观` | `外觀` |
     | `Settings -> Play` 自动暂停开关（及播放队列控制栏对应按钮提示） | `Auto Pause After Current Cue Finishes` | `当前台词结束后自动暂停` | `目前台詞結束後自動暫停` |
     | `Settings -> Play` 自动切换开关（及播放队列控制栏对应按钮提示） | `Auto Switch to Next Cue in Playlist` | （不变） | （不变） |
     | `Settings -> Shortcuts` 第 3 分组标题 | （不变） | `播放浮层与命令面板` | `播放浮層與指令面板` |
     | `Settings -> Shortcuts -> General` 边栏快捷键 | `Show / Hide Sidebar` | `显示 / 隐藏边栏` | `顯示 / 隱藏側邊欄` |
     | `Settings -> Shortcuts -> Playback` 减速 / 加速快捷键 | `Decrease Speed` / `Increase Speed` | （不变） | （不变） |
     | `Settings -> Shortcuts -> Playback` 字幕快捷键 | `Show / Hide Subtitles` | `显示 / 隐藏字幕` | `顯示 / 隱藏字幕` |
     | `Settings -> Shortcuts -> Playback` 全屏快捷键 | `Enter / Exit Full Screen` | `进入 / 退出全屏` | `進入 / 退出全螢幕` |
     | `Settings -> Shortcuts -> Playback` 播放浮层快捷键 | （不变） | `打开播放浮层` | `開啟播放浮層` |
     | `Settings -> Subtitle -> Border` 边框类型分段第 2 项 | （不变） | `背景框` | `背景框` |
     | `Settings -> About` 检查更新失败状态提示 | `Couldn’t check for updates. Please try again later.` | （不变） | （不变） |
     | 播放页与播放浮层顶栏右侧命令面板图标悬停提示 | `Command Panel` | `命令面板` | `指令面板` |
     | 播放页底栏右侧播放浮层图标悬停提示 | `Playback Overlay` | `播放浮层` | `播放浮層` |
     | 播放页底栏右侧截图按钮悬停提示 | `Copy Screenshot` | `复制截图` | `拷貝截圖` |
     | 播放页底栏全屏按钮悬停提示（未全屏 / 全屏） | `Enter Full Screen` / `Exit Full Screen` | （不变） | （不变） |
     | 播放页底栏全屏按钮禁用悬停提示 | `Full Screen is unavailable` | `无法切换全屏` | `無法切換全螢幕` |
     | `Settings -> Play` 自动切换开关禁用悬停提示 | `Enable “Auto Pause After Current Cue Finishes” first` | `请先开启“当前台词结束后自动暂停”` | `請先開啟「目前台詞結束後自動暫停」` |
     | 播放页台词队列控制栏自动切换间隔禁用悬停提示 | `Enable “Auto Switch to Next Cue in Playlist” first` | （不变） | （不变） |
     | 播放页台词队列控制栏自动切换间隔加减与极值悬停提示（共 4 条） | `(%dms)` 统一改为带空格的 `(%d ms)` | `(%dms)` 统一改为 `(%d ms)` | `(%dms)` 统一改为 `(%d ms)` |
     | 播放页台词队列控制栏图钉按钮悬停提示（未固定 / 已固定） | `Pin Control Bar` / `Unpin Control Bar` | `固定控制栏` / `取消固定控制栏` | `固定控制欄` / `取消固定控制欄` |
     | `File` 页任务运行期间「添加文件夹 / 索引全部」禁用悬停提示 | `Unavailable while a task is running` | `任务运行期间不可用` | `任務執行期間無法使用` |
     | 播放页左上角快进 / 快退 HUD 轻提示 | `Forward %d s` / `Backward %d s` | `快进 %d 秒` / `快退 %d 秒` | `快轉 %d 秒` / `倒轉 %d 秒` |
     | 播放页左上角加载中 HUD 轻提示 | （不变） | （不变） | `載入中` |

5. **表单校验提示、任务失败原因与播放报错横幅句末句号统一补齐**
   - **弹窗输入框下方红字表单校验提示**（与摘录集弹窗校验提示统一，英/简/繁句末全部补齐 `.` / `。`）：
     - `Rename` 弹窗 3 条：名称为空（`Enter a name.` / `请输入名称。` / `請輸入名稱。`）、名称未变（`The name is unchanged.` / `名称未改变。` / `名稱未變更。`）、非法文件名字符（补齐三语句末 `. / 。`，并将英文 `can't` 统一为弯撇号 `can’t`）。
     - `Export to Anki` 弹窗 3 条：正面为空（`Front cannot be empty.` / `正面不能为空。` / `正面不能為空。`）、背面为空（`Back cannot be empty.` / `背面不能为空。` / `背面不能為空。`）、导出目录无效（`Enter a valid folder path.` / `请输入有效的文件夹路径。` / `請輸入有效的資料夾路徑。`）。
     - `WebDAV` / `SMB` / `FTP` / `NFS` 远程连接弹窗 6 条：无效地址（4 条 `Enter a valid <Protocol> address.` / `请输入有效的 <协议> 地址。` / `請輸入有效的 <協定> 位址。`）与无效端口（2 条 `Enter a valid port (1–65535).` / `请输入有效的端口号（1–65535）。` / `請輸入有效的連接埠號碼（1–65535）。`）。
   - **`Task` 面板与 `Task Info` 独立失败原因**（英/简/繁句末统一补齐 `.` / `。`）：
     - 重命名 4 条失败原因：上次索引后文件已变化（`Files changed since the last index. Index again first.` / `文件在上次索引后已变化，请先重新索引。` / `檔案在上次索引後已變更，請先重新索引。`）、同名项已存在（`“%@” already exists in this folder.` / `文件夹中已存在“%@”。` / `資料夾中已存在「%@」。`）、重命名失败已恢复（`Couldn’t rename “%@”. Files were restored.` / `无法重命名“%@”，文件已恢复。` / `無法重新命名「%@」，檔案已還原。`）、更新数据库失败已恢复（`Couldn’t update the database. Files were restored.` / `无法更新数据库，文件已恢复。` / `無法更新資料庫，檔案已還原。`）。
     - 任务被取消与未完成中断 2 条原因：`Cancelled by user.` / `已被用户取消。` / `已被使用者取消。`；`Interrupted before the task finished.` / `任务未完成即被中断。` / `任務未完成即被中斷。`。
   - **播放页左上角报错横幅**：`This item is no longer in the library.` / `此项目已不在媒体库中。` / `此項目已不在媒體庫中。`。

6. **防退步边界**
   - **不涉及数据库结构升级或降级**（本地数据库结构版本保持 `72` 不变，且已持久化的历史任务报错记录仍可无损解码展示）。
   - 左侧导航栏 `File / 文件 / 檔案`、`Go to File`、`View in File`、`View in Library`、表格与导出中的 `Display Title`、重命名弹窗 `Extensions / 后缀名 / 副檔名`、`Excerpt` 统计与搜索框中的 `cue(s) / 台词`、`Settings` 中的 `Default Current Cue` 及选项、`Hardware / Software` 解码选项、`Open Tasks / 打开任务面板` 快捷键、`Margin X / Margin Y`、`About` 产品简介、三语既有引号字符以及未列入上表的悬停提示与轻提示（如 `Close Current Dialog First`、`返回上一级`、`清除已输入内容`、`请先添加文件夹后再索引`、`当前没有…` 等）均保持原样不改动。
   - 所有 `Tooltip`、`Toast` 与播放 `HUD` 末尾继续遵守无句末句号规范。

# 验收标准

1. **访达定位、跨页跳转与 `Library` 二级统计单复数验证**：
   - 在英文、简体中文与繁体中文下，分别检查 `Library` 一/二级、`Recent -> Videos`、`File` 各级卡片以及 `Search`、`Excerpt` 表格行的右键/更多菜单：原打开文件夹项均显示为 `Reveal in Finder` / `在访达中显示` / `在 Finder 中顯示`；对本地文件夹卡片与本地视频/字幕点击该项均在访达中打开父目录并高亮选中对应文件夹或文件，对远程项目点击均弹出更新后的本地限制轻提示；`Recent -> Excerpt Lists` 卡片菜单显示 `Go to Excerpt List` / `前往摘录集` / `前往摘錄集` 并正确跳转。
   - 导入含 `1` 个视频配对 `2` 条有效字幕（及 `2` 个视频配对 `1` 条有效字幕）的文件夹，在英文下查看 `Library` 一级卡片徽章（`1 video` / `2 videos`）与二级顶部统计（`1 video  2 subtitles`），确认字幕数为当前单层真实配对数且单复数准确；检查无视频时的 `Library` 空状态为 `No videos yet.` / `暂无视频。` / `尚無影片。`。
2. **摘录模块 `Cue` 术语统一与播放页 HUD 验证**：
   - 在英/简/繁下查看无摘录集的 `Excerpt` 一级空状态、新建空摘录集后的二级空状态（明确提示可从搜索、播放浮层或命令面板保存台词）、搜索无结果提示、单行与批量移除确认弹窗（单行正文显示具体摘录集名称，批量单条/多条及移除菜单标题均为 `Cue / 台词 / 台詞`）、删除摘录集确认弹窗（不含 `and its excerpts`）及移动/复制/重复轻提示。
   - 分别从 `Search` 搜索结果和 `Excerpt` 摘录集进入台词队列播放，切换上一条/下一条（含连续按切句与首末条边界）及快进/快退，确认左上角切句 HUD 统一显示 `Cue / 台词 / 台詞`，快进/快退 HUD 数字与单位间带空格（`Forward 5 s` / `快进 5 秒` / `快轉 5 秒`），繁中加载 HUD 显示 `載入中`。
3. **设置窗口、悬停/轻提示、远程连接报错多语言与句末句号验证**：
   - 切换英/简/繁核对 `Settings` 各分类修订文案（`Appearance`、`Auto Pause After Current Cue Finishes`、`Auto Switch to Next Cue in Playlist`、快捷键 `Show / Hide` 与 `Enter / Exit Full Screen` 及 `Decrease / Increase Speed`、字幕边框 `背景框`、`About` 检查更新失败英文提示），以及播放页顶栏 `Command Panel`、底栏 `Playback Overlay`、`Copy Screenshot`、`Full Screen`、队列图钉与间隔 `(%d ms)` 悬停提示（确认快捷键列表仍保留 `Open Command Panel` / `Open Playback Overlay`）。
   - 在简/繁语言下打开 `WebDAV / SMB / FTP / NFS` 连接弹窗输入无效格式或错误凭据，确认输入框下方红字校验提示均带句末句号，且认证/连接失败提示显示对应简/繁中文（弹窗打开时切换语言实时刷新）；触发重命名校验与冲突、导出 `1` 张 Anki 卡片（含排队计数 `1 card`、进度 `failed` 与单张失败提示）、批量勾选 `1` 行复制 Deep Link、`Collage` 仅 `1` 条台词计数及任务取消，确认单复数、去技术黑话文案与全部句末句号均准确生效。
