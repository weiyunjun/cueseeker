# Tooltip 调用场景注册表 (Tooltip Usage Registry)

## 规范总则

1. **悬停触发延迟（Hover Delay）**：
   - 默认统一为 **1秒（`1s`）**，即指针移入目标热区并保持在目标内满 1 秒后展示 Tooltip。
   - 已展示的 Tooltip 处于显示期间，或因指针移出隐藏后的 **`0.3s`（`--delay-tooltip-skip-window`）** 内移入其他目标热区时，跳过等待立即展示；因点击、滚轮、按键、打开菜单或对话框被动隐藏时重置该时间窗（鼠标按住期间不触发；其中因滚轮或触控板滚动隐藏时，在停止滚动满 `300ms` 防抖结束且未处于 Hover 抑制态的同一时刻自动解除滚动锁定并按当前指针落点重新开始 `1s` 延迟计时，无需额外移动鼠标；其余被动隐藏在目标内再次实际移动指针并保持满 `1s` 后重新展示）。
   - 各场景均显式标注 `触发延迟`，后续可按具体交互高频度单独微调。
2. **标点规范**：
   - **功能与动作短标签**（含带单位步进动作）及**截断原文 / 文件路径补全**：末尾不加句号（截断与路径保持原文原样）。
   - **说明性质的完整语句**（含表头规则说明、摘录状态异常原因说明及全部控件禁用原因说明）：简体中文与繁体中文末尾统一带 `。`，英文末尾统一带 `.`。
3. **快捷键动态跟随规则**：
   - 绑定了快捷键的纯图标按钮，在可用（Enabled）状态下，Tooltip 同时展示**功能名称**与**当前快捷键**。
   - 本文档各词条中标注的快捷键（如 `Space`、`A`、`D`、`Q`、`R`、`P`、`F` 等）均为**默认键位说明**。
   - 实际运行时，凡属于 `Settings / Shortcuts` 可配置的快捷键，**必须动态读取当前生效键位（Effective Key）**：
     - 用户改键后，Tooltip 同步展示修改后的键位；
     - 用户清空该快捷键（Empty）或该键位处于冲突失效状态（Conflict）时，**不显示快捷键部分，仅显示功能文案**；
     - 不可修改的固定快捷键（如打开设置的 `⌘,`、关闭/退出的 `Esc`）恒定显示。
4. **禁用态（Disabled）展示规则与排除范围**：
   - 当按钮处于 `Disabled` 状态时，悬停达到触发延迟后展示对应的**禁用原因 Tooltip**。
   - 若按钮本身在正常态下有功能 Tooltip（如 `Back`、`Previous`、`Restore Default Shortcut`），进入 `Disabled` 态后统一切换为展示**禁用原因文案**（不再附带快捷键）。
   - **所有菜单触发按钮（`More` 按钮）及菜单项（Menu Items，含正常态与禁用态）均不展示 Tooltip**。
5. **截断文本（Truncated Text）触发与排除边界**：
   - 仅当文本因容器宽度或折叠行数限制**实际发生省略（`...` / `…`）**时，悬停才触发 Tooltip 展示完整未截断原文；文本完整可见时不触发。
   - **明确不展示截断 Tooltip 的范围**：全应用媒体封面卡片网格（`C-11.5 Media Card` 标题与 `Excerpt` 卡片描述）、`Library` / `Excerpt` 二级 `Cover Summary` 主标题与 `Excerpt` 二级描述（由点击原地详情浮层承载）、下拉菜单触发器（`File Info` 配对文件切换框、`Settings` 下拉选择框）及菜单项、`Command Panel` 一级「粘贴当前台词」预览、播放字幕流底部单行元数据、`Task Panel` 窄宽直接裁切角标标签页。

---

## 一、顶栏与导航纯图标控件（Topbar & Navigation Icon Tooltips）

### 1. 侧边栏展开 / 收起（Sidebar Toggle）
- 英文（展开态下悬停）：Hide Sidebar
- 英文（收起态下悬停）：Show Sidebar
- 简体中文（展开态下悬停）：隐藏边栏
- 简体中文（收起态下悬停）：显示边栏
- 繁体中文（展开态下悬停）：隱藏側邊欄
- 繁体中文（收起态下悬停）：顯示側邊欄
- 快捷键：默认 `⌘B`（动态跟随 `Settings / Shortcuts -> Show / Hide Sidebar`）
- 触发延迟：1秒
- Scenario ID：topbar.sidebar.toggle
- 所在位置：App Topbar

### 2. 顶栏后退（Back Action）
- 英文（可用）：Back
- 简体中文（可用）：后退
- 繁体中文（可用）：後退
- 英文（Disabled - 已在历史起点）：No previous page.
- 简体中文（Disabled - 已在历史起点）：没有可后退的页面。
- 繁体中文（Disabled - 已在历史起点）：沒有可後退的頁面。
- 快捷键（可用）：默认 `⌘[`（动态跟随 `Settings / Shortcuts -> Back`）
- 触发延迟：1秒
- Scenario ID：topbar.navigation.back
- 所在位置：App Topbar / Settings Topbar

### 3. 顶栏前进（Forward Action）
- 英文（可用）：Forward
- 简体中文（可用）：前进
- 繁体中文（可用）：前進
- 英文（Disabled - 已在历史终点）：No next page.
- 简体中文（Disabled - 已在历史终点）：没有可前进的页面。
- 繁体中文（Disabled - 已在历史终点）：沒有可前進的頁面。
- 快捷键（可用）：默认 `⌘]`（动态跟随 `Settings / Shortcuts -> Forward`）
- 触发延迟：1秒
- Scenario ID：topbar.navigation.forward
- 所在位置：App Topbar / Settings Topbar

### 3.1 命令面板入口（Command Panel Entry）
- 英文：Command Panel
- 简体中文：命令面板
- 繁体中文：指令面板
- 快捷键：默认 `K`（动态跟随 `Settings / Shortcuts -> Open Command Panel`）
- 触发延迟：1秒
- Scenario ID：topbar.entry.command_panel
- 所在位置：Player Topbar / Playback Overlay Topbar

### 4. 任务面板入口（Task Entry）
- 英文：Tasks
- 简体中文：任务
- 繁体中文：任務
- 快捷键：默认 `T`（动态跟随 `Settings / Shortcuts -> Open Tasks`）
- 触发延迟：1秒
- Scenario ID：topbar.entry.tasks
- 所在位置：App Topbar / Player Topbar / Playback Overlay Topbar

### 5. 设置入口（Settings Entry）
- 英文：Settings
- 简体中文：设置
- 繁体中文：設定
- 快捷键：`⌘,`（系统固定快捷键）
- 触发延迟：1秒
- Scenario ID：topbar.entry.settings
- 所在位置：App Topbar / Player Topbar / Playback Overlay Topbar

### 6. 播放页返回工作台（Player Return Action）
- 英文：Return to Workbench
- 简体中文：返回工作台
- 繁体中文：返回工作台
- 快捷键：默认 `⌘Esc`（动态跟随 `Settings / Shortcuts -> Return to Workbench`）
- 触发延迟：1秒
- Scenario ID：player.topbar.return
- 所在位置：Player Topbar

### 7. 播放浮层返回播放（Playback Overlay Return Action）
- 英文：Return to Playback
- 简体中文：返回播放
- 繁体中文：返回播放
- 快捷键：`Esc`（固定键位）
- 触发延迟：1秒
- Scenario ID：playback_overlay.topbar.return
- 所在位置：Playback Overlay Topbar

### 9. 命令面板二级页返回上一级（Command Panel Back Action）
- 英文：Back
- 简体中文：返回上一级
- 繁体中文：返回上一級
- 快捷键：`Esc`（固定键位）
- 触发延迟：1秒
- Scenario ID：command_panel.header.back
- 所在位置：Command Panel Secondary Header（Subtitles / Audio Track / Speed）

---

## 二、播放器底栏控制区（Player Bottom Control Bar Tooltips）

> **说明**：以下词条标注的快捷键均为默认键位，实际展示时动态跟随 `Settings / Shortcuts` 中的用户配置；若快捷键被清空或冲突失效，则仅显示功能名称。

### 10. 播放 / 暂停（Play / Pause）
- 英文（暂停中）：Play
- 英文（播放中）：Pause
- 简体中文（暂停中）：播放
- 简体中文（播放中）：暂停
- 繁体中文（暂停中）：播放
- 繁体中文（播放中）：暫停
- 快捷键：默认 `Space`（动态跟随 `Settings / Shortcuts -> Play / Pause`）
- 触发延迟：1秒
- Scenario ID：player.control.play_pause
- 所在位置：Player Bottom Control Bar

### 11. 上一条台词 / 上一个视频（Previous）
- **台词播放列表（Search / Excerpt 进入）**：
  - 英文（可用）：Previous Cue
  - 简体中文（可用）：上一条台词
  - 繁体中文（可用）：上一條台詞
  - 英文（Disabled - 已在首项或无可用项）：Already at first cue.
  - 简体中文（Disabled - 已在首项或无可用项）：已经是第一条台词。
  - 繁体中文（Disabled - 已在首项或无可用项）：已經是第一條台詞。
- **视频播放列表（Library 进入）**：
  - 英文（可用）：Previous Video
  - 简体中文（可用）：上一个视频
  - 繁体中文（可用）：上一部影片
  - 英文（Disabled - 已在首项或无可用项）：Already at first video.
  - 简体中文（Disabled - 已在首项或无可用项）：已经是第一个视频。
  - 繁体中文（Disabled - 已在首项或无可用项）：已經是第一部影片。
- 快捷键（可用）：默认 `A`（动态跟随 `Settings / Shortcuts -> Previous Video / Previous Cue`）
- 触发延迟：1秒
- Scenario ID：player.control.previous
- 所在位置：Player Bottom Control Bar

### 12. 下一条台词 / 下一个视频（Next）
- **台词播放列表（Search / Excerpt 进入）**：
  - 英文（可用）：Next Cue
  - 简体中文（可用）：下一条台词
  - 繁体中文（可用）：下一條台詞
  - 英文（Disabled - 已在末项或无可用项）：Already at last cue.
  - 简体中文（Disabled - 已在末项或无可用项）：已经是最后一条台词。
  - 繁体中文（Disabled - 已在末项或无可用项）：已經是最後一條台詞。
- **视频播放列表（Library 进入）**：
  - 英文（可用）：Next Video
  - 简体中文（可用）：下一个视频
  - 繁体中文（可用）：下一部影片
  - 英文（Disabled - 已在末项或无可用项）：Already at last video.
  - 简体中文（Disabled - 已在末项或无可用项）：已经是最后一个视频。
  - 繁体中文（Disabled - 已在末项或无可用项）：已經是最後一部影片。
- 快捷键（可用）：默认 `D`（动态跟随 `Settings / Shortcuts -> Next Video / Next Cue`）
- 触发延迟：1秒
- Scenario ID：player.control.next
- 所在位置：Player Bottom Control Bar

### 13. 静音 / 取消静音（Volume Button）
- 英文（有声态）：Mute
- 英文（静音态）：Unmute
- 简体中文（有声态）：静音
- 简体中文（静音态）：取消静音
- 繁体中文（有声态）：靜音
- 繁体中文（静音态）：取消靜音
- 快捷键：默认 `M`（动态跟随 `Settings / Shortcuts -> Mute / Unmute`）
- 触发延迟：1秒
- Scenario ID：player.control.mute
- 所在位置：Player Bottom Control Bar

### 13.1 播放浮层入口（Playback Overlay Entry）
- 英文：Playback Overlay
- 简体中文：播放浮层
- 繁体中文：播放浮層
- 快捷键：默认 `↩`（动态跟随 `Settings / Shortcuts -> Open Playback Overlay`）
- 触发延迟：1秒
- Scenario ID：player.control.playback_overlay
- 所在位置：Player Bottom Control Bar

### 14. 重播当前台词（Replay Current Cue）
- 英文：Replay Current Cue
- 简体中文：重播当前台词
- 繁体中文：重播目前台詞
- 快捷键：默认 `R`（动态跟随 `Settings / Shortcuts -> Replay Current Cue`）
- 触发延迟：1秒
- Scenario ID：player.control.repeat
- 所在位置：Player Bottom Control Bar
- 交互说明：触发该操作时**不弹出 Toast / HUD 提示**

### 15. 复制截图（Copy Screenshot）
- 英文：Copy Screenshot
- 简体中文：复制截图
- 繁体中文：拷貝截圖
- 快捷键：默认 `P`（动态跟随 `Settings / Shortcuts -> Copy Screenshot`）
- 触发延迟：1秒
- Scenario ID：player.control.copy_screenshot
- 所在位置：Player Bottom Control Bar

### 17. 播放倍速（Playback Speed）
- 英文：Playback Speed
- 简体中文：播放速度
- 繁体中文：播放速度
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：player.control.speed
- 所在位置：Player Bottom Control Bar

### 18. 全屏切换（Full Screen Toggle）
- 英文（未全屏时）：Enter Full Screen
- 英文（已全屏时）：Exit Full Screen
- 简体中文（未全屏时）：进入全屏
- 简体中文（已全屏时）：退出全屏
- 繁体中文（未全屏时）：進入全螢幕
- 繁体中文（已全屏时）：退出全螢幕
- 快捷键：默认 `F`（动态跟随 `Settings / Shortcuts -> Enter / Exit Full Screen`）
- 英文（Disabled）：Full Screen is unavailable.
- 简体中文（Disabled）：无法切换全屏。
- 繁体中文（Disabled）：無法切換全螢幕。
- 触发延迟：1秒
- Scenario ID：player.control.fullscreen
- 所在位置：Player Bottom Control Bar

### 18.1 当前台词结束后自动暂停（Cue Queue Auto Pause）
- 英文：Auto Pause After Current Cue Finishes
- 简体中文：当前台词结束后自动暂停
- 繁体中文：目前台詞結束後自動暫停
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：player.control.auto_pause
- 所在位置：Player Cue Queue Control Bar

### 18.2 自动切换到下一条台词（Cue Queue Auto Switch）
- 英文（可用）：Auto Switch to Next Cue in Playlist
- 简体中文（可用）：自动切换到播放列表中的下一条台词
- 繁体中文（可用）：自動切換至播放列表中的下一條台詞
- 英文（Disabled - 未开启自动暂停）：Enable “Auto Pause After Current Cue Finishes” first.
- 简体中文（Disabled - 未开启自动暂停）：请先开启“当前台词结束后自动暂停”。
- 繁体中文（Disabled - 未开启自动暂停）：請先開啟「目前台詞結束後自動暫停」。
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：player.control.auto_switch
- 所在位置：Player Cue Queue Control Bar

### 18.3 减少自动切换间隔（Decrease Auto Switch Gap）
- 英文（可用）：Decrease Auto Switch Gap (100 ms)
- 简体中文（可用）：减少自动切换间隔 (100 ms)
- 繁体中文（可用）：減少自動切換間隔 (100 ms)
- 英文（Disabled - 已达最小间隔）：Already at minimum gap (0 ms).
- 简体中文（Disabled - 已达最小间隔）：已达到最小间隔 (0 ms)。
- 繁体中文（Disabled - 已达最小间隔）：已達到最小間隔 (0 ms)。
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：player.control.auto_switch_gap.decrease
- 所在位置：Player Cue Queue Control Bar（`Auto Switch` 开启时）

### 18.4 增加自动切换间隔（Increase Auto Switch Gap）
- 英文（可用）：Increase Auto Switch Gap (100 ms)
- 简体中文（可用）：增加自动切换间隔 (100 ms)
- 繁体中文（可用）：增加自動切換間隔 (100 ms)
- 英文（Disabled - 已达最大间隔）：Already at maximum gap (10000 ms).
- 简体中文（Disabled - 已达最大间隔）：已达到最大间隔 (10000 ms)。
- 繁体中文（Disabled - 已达最大间隔）：已達到最大間隔 (10000 ms)。
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：player.control.auto_switch_gap.increase
- 所在位置：Player Cue Queue Control Bar（`Auto Switch` 开启时）

### 18.5 自动切换间隔步进框禁用（Auto Switch Gap Stepper Disabled）
- 英文：Enable “Auto Switch to Next Cue in Playlist” first.
- 简体中文：请先开启“自动切换到播放列表中的下一条台词”。
- 繁体中文：請先開啟「自動切換至播放列表中的下一條台詞」。
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：player.control.auto_switch_gap.disabled
- 所在位置：Player Cue Queue Control Bar（`Auto Switch` 关闭时整框触发）

---

## 三、通用输入、对话框与设置纯图标按钮（Inputs, Dialogs & Settings Icon Tooltips）

### 19. 对话框关闭按钮（Dialog Close Button）
- 英文：Close
- 简体中文：关闭
- 繁体中文：關閉
- 快捷键：`Esc`（固定键位）
- 触发延迟：1秒
- Scenario ID：dialog.header.close
- 所在位置：Edit Cover / Excerpt List Editor / Add Cues / Rename / WebDAV Folder / SMB Folder / FTP Folder / NFS Folder / Export to Anki / Filter / File Info / Confirmation / Task Panel 右上角 `X` 按钮

### 20. 搜索框清空按钮（Search Field Clear Button）
- 英文：Clear Input
- 简体中文：清除已输入内容
- 繁体中文：清除已輸入內容
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：input.search.clear
- 所在位置：Search / Excerpt Toolbar 搜索框、Command Panel 搜索框

### 21. 快捷键录入清空按钮（Shortcut Field Inline Clear）
- 英文：Clear Shortcut
- 简体中文：清除快捷键
- 繁体中文：清除快速鍵
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：input.shortcut.clear
- 所在位置：Settings -> Shortcuts（Recording 状态下右侧 `✕` 按钮）

### 22. 恢复默认快捷键（Settings Shortcuts Restore Default）
- 英文（可用）：Restore Default Shortcut
- 简体中文（可用）：恢复默认快捷键
- 繁体中文（可用）：恢復預設快速鍵
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：settings.shortcuts.restore_default
- 所在位置：Settings -> Shortcuts 每行最右侧

### 23. 选择导出文件夹（Export to Anki Location Folder Button）
- 英文：Choose Export Folder
- 简体中文：选择导出文件夹
- 繁体中文：選擇匯出資料夾
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：anki_export.location.choose_folder
- 所在位置：Export to Anki Dialog -> Location 行右侧 `folder` 图标按钮

### 24. 添加 Anki 卡片数据对象（Export to Anki Add Card Item Button）
- 英文（可用）：Add Item
- 简体中文（可用）：添加项目
- 繁体中文（可用）：加入項目
- 英文（Disabled - 已添加全部 7 个项目）：All items added.
- 简体中文（Disabled - 已添加全部 7 个项目）：已添加全部项目。
- 繁体中文（Disabled - 已添加全部 7 个项目）：已加入全部項目。
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：anki_export.card.add_item
- 所在位置：Export to Anki Dialog -> `Front` / `Back` 标题右侧 `+` 图标按钮

### 25. 移除 Anki 卡片数据对象（Export to Anki Remove Card Item Button）
- 英文：Remove Item
- 简体中文：移除项目
- 繁体中文：移除項目
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：anki_export.card.remove_item
- 所在位置：Export to Anki Dialog -> `Front` / `Back` 卡片内数据对象右侧 `✕` 图标按钮

### 26. 批量选择退出按钮（Toolbar Exit Selection Button）
- 英文：Exit Selection
- 简体中文：退出选择
- 繁体中文：退出選取
- 快捷键：`Esc`（固定键位）
- 触发延迟：1秒
- Scenario ID：toolbar.selection.exit
- 所在位置：Search / Excerpt Toolbar（Select Mode 第一行最右侧）

### 26.1 联系作者：电子邮箱（Settings About Contact Email）
- 英文：Email
- 简体中文：电子邮箱
- 繁体中文：電子郵件
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：settings.about.contact.email
- 所在位置：Settings -> About -> Contact 行右侧第 1 个图标按钮

### 26.2 联系作者：哔哩哔哩（Settings About Contact Bilibili）
- 英文：Bilibili
- 简体中文：哔哩哔哩
- 繁体中文：嗶哩嗶哩
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：settings.about.contact.bilibili
- 所在位置：Settings -> About -> Contact 行右侧第 2 个图标按钮

### 26.3 联系作者：X（Settings About Contact X）
- 英文：X
- 简体中文：X
- 繁体中文：X
- 快捷键：无
- 触发延迟：1秒
- Scenario ID：settings.about.contact.x
- 所在位置：Settings -> About -> Contact 行右侧第 3 个图标按钮

---

## 四、表格说明与状态异常指示器（Table & Status Indicator Tooltips）

### 30. 摘录台词内容已变更（Cue State: Content Changed）
- 英文：This cue changed after reindexing.
- 简体中文：该台词在重新索引后发生了变化。
- 繁体中文：此台詞在重新索引後已變更。
- 触发延迟：1秒
- Scenario ID：table.cue_state.content_changed
- 所在位置：Excerpt 二级页表格行状态图标（`clock-counter-clockwise`）

### 31. 摘录台词不可用（Cue State: Unavailable）
- 原因分支 1（文件夹不在媒体库中）：
  - 英文：This folder is not in the library.
  - 简体中文：文件夹不在媒体库中。
  - 繁体中文：資料夾不在媒體庫中。
- 原因分支 2（视频文件缺失）：
  - 英文：Video file is missing; subtitle is still available.
  - 简体中文：视频文件缺失，字幕仍可用。
  - 繁体中文：影片檔案遺失，字幕仍可使用。
- 原因分支 3（字幕文件缺失）：
  - 英文：Subtitle file is missing.
  - 简体中文：字幕文件缺失。
  - 繁体中文：字幕檔案遺失。
- 原因分支 4（字幕内找不到该台词）：
  - 英文：This cue could not be found in the current subtitle file.
  - 简体中文：在当前字幕文件中找不到该台词。
  - 繁体中文：在目前的字幕檔案中找不到此台詞。
- 触发延迟：1秒
- Scenario ID：table.cue_state.unavailable
- 所在位置：Excerpt 二级页表格行状态图标（`question`）

### 31.1 表格「显示标题」表头格式说明（Table Display Title Header）
- 英文：Composed of the folder name and video number, such as “Folder - 01”.
- 简体中文：由文件夹名称与视频序号组成，格式如“文件夹 - 01”。
- 繁体中文：由資料夾名稱與影片序號組成，格式如「資料夾 - 01」。
- 触发延迟：1秒
- Scenario ID：table.header.display_title
- 所在位置：Search 与 Excerpt 二级页表格普通模式（`Normal Mode`）下 `Display Title` 表头实际渲染文字（锚定当前可见未遮挡文字矩形，文字外空白不触发）

### 31.2 表格「显示标题」单元格完整字幕路径（Table Display Title Cell Path）
- 显示内容：该行对应字幕文件的完整可读路径（含字幕文件名与后缀名；远程协议路径解码为可读字符，末尾不加句号）
- 触发延迟：1秒
- Scenario ID：table.cell.display_title
- 所在位置：Search 与 Excerpt 二级页表格普通模式（`Normal Mode`）下任意数据行（含 Unavailable 行）`Display Title` 单元格实际渲染文字（锚定当前可见未遮挡文字矩形，文字外空白不触发）

---

## 五、禁用态控件原因说明（Disabled Controls Tooltips）

> **说明**：本章节控件在可用（Enabled）状态下已有明确文字标签，无需展示常规 Tooltip；**仅当其处于 `Disabled` 状态时**，悬停 1 秒展示以下原因说明。

### 32. Cover Summary 播放 / 继续播放按钮禁用（Cover Summary Play / Resume Disabled）
- 英文：No playable content available.
- 简体中文：没有可播放的内容。
- 繁体中文：沒有可播放的內容。
- 触发延迟：1秒
- Scenario ID：disabled.cover_summary.no_playable_content
- 所在位置：Library 二级页、Excerpt 二级页顶部 Cover Summary 的 `Play` / `Resume` 按钮

### 33. File 页面“添加文件夹”按钮禁用（Add Folder Disabled）
- 英文：Unavailable while a task is running.
- 简体中文：任务运行期间不可用。
- 繁体中文：任務執行期間無法使用。
- 触发延迟：1秒
- Scenario ID：disabled.file.add_folder
- 所在位置：File 页面 `Add Folder` 按钮（顶部操作栏与一级空状态）

### 34. File 页面“索引全部”按钮禁用（Index All Disabled）
- 原因分支 A（尚未添加任何文件夹）：
  - 英文：Add a folder before indexing.
  - 简体中文：请先添加文件夹后再索引。
  - 繁体中文：請先加入資料夾後再索引。
- 原因分支 B（存在进行中的任务或数据库压缩中）：
  - 英文：Unavailable while a task is running.
  - 简体中文：任务运行期间不可用。
  - 繁体中文：任務執行期間無法使用。
- 触发延迟：1秒
- Scenario ID：disabled.file.index_now
- 所在位置：File 页面左上角 `Index All` 按钮

### 35. 筛选对话框“重置”按钮禁用（Filter Reset Disabled）
- 英文：No active filters to reset.
- 简体中文：当前没有可重置的筛选条件。
- 繁体中文：目前沒有可重設的篩選條件。
- 触发延迟：1秒
- Scenario ID：disabled.filter.reset
- 所在位置：Filter Dialog 左下角 `Reset` 按钮

### 36. 设置 -> 播放“自动切换到下一条台词”开关禁用（Auto Switch Disabled）
- 英文：Enable “Auto Pause After Current Cue Finishes” first.
- 简体中文：请先开启“当前台词结束后自动暂停”。
- 繁体中文：請先開啟「目前台詞結束後自動暫停」。
- 触发延迟：1秒
- Scenario ID：disabled.settings.play.auto_switch
- 所在位置：Settings -> Playback -> `Auto Switch to Next Cue in Playlist` 开关

### 36.1 设置 -> 播放“自动切换间隔”步进框禁用（Settings Auto Switch Gap Disabled）
- 英文：Enable “Auto Switch to Next Cue in Playlist” first.
- 简体中文：请先开启“自动切换到播放列表中的下一条台词”。
- 繁体中文：請先開啟「自動切換至播放列表中的下一條台詞」。
- 触发延迟：1秒
- Scenario ID：disabled.settings.play.auto_switch_gap
- 所在位置：Settings -> Playback -> `Auto Switch Gap` 步进框（`Auto Switch` 关闭时整框触发；可用状态下设置页全部 14 处 Stepper 的 `−` / `+` 按钮不展示 Tooltip）

### 37. 设置 -> 字幕“恢复默认”按钮禁用（Subtitle Restore Defaults Disabled）
- 英文：All subtitle settings are already at default values.
- 简体中文：当前全部字幕设置均为默认值。
- 繁体中文：目前全部字幕設定皆為預設值。
- 触发延迟：1秒
- Scenario ID：disabled.settings.subtitle.restore_defaults
- 所在位置：Settings -> Subtitles 底部 `Restore Defaults` 按钮

### 38. 编辑封面弹窗“保存”按钮禁用（Edit Cover Save Disabled）
- 英文：Choose an image first.
- 简体中文：请先选择一张图片。
- 繁体中文：請先選擇一張圖片。
- 触发延迟：1秒
- Scenario ID：disabled.edit_cover.save
- 所在位置：Edit Cover Dialog 右下角 `Save` 按钮

---

## 六、截断文本补全（Truncated Text Tooltips）

> **说明**：以下组件仅在文本因宽度限制发生截断省略（`...`）时，悬停 1 秒后展示完整原文本；未发生截断时不触发。

### 39. 工作台顶栏页面标题（Workbench Page Title）
- 显示内容：完整的当前页面或层级标题文本
- 触发条件：单行文本超出顶栏可用宽度发生尾部省略（`...`）时
- 触发延迟：1秒
- Scenario ID：truncated.topbar.page_title
- 所在位置：App Topbar 标题区

### 40. 播放页顶栏视频标题（Player Title）
- 显示内容：完整的当前视频实际文件名（含扩展名）
- 触发条件：文件名超出顶栏居中元素可用宽度发生单行省略（`…`，右侧完整保留 `1～2` 级保留后缀并在公共名称尾部省略，或极端窄宽尾部省略）时
- 触发延迟：1秒
- Scenario ID：truncated.player.title
- 所在位置：Player Topbar 中心标题区

### 41. 筛选对话框筛选项胶囊文本（Filter Chip Label）
- 显示内容：完整的筛选项名称文本
- 触发条件：胶囊文本达到 `332px` 最大宽度上限发生单行尾部省略（`...`）时
- 触发延迟：1秒
- Scenario ID：truncated.filter.chip_label
- 所在位置：Filter Dialog 筛选项胶囊按钮

### 42. 批量选择横幅提示文本（Batch Selection Banner Hint）
- 显示内容：完整的批量选择提示文本
- 触发条件：单行提示文本因工具栏宽度不足发生尾部省略（`...`）时
- 触发延迟：1秒
- Scenario ID：truncated.toolbar.batch_selection_banner
- 所在位置：Search / Excerpt Toolbar（Select Mode 第一行中间提示文本）

### 43. 命令面板二级页顶栏标题（Command Panel Secondary Title）
- 显示内容：完整的当前二级页标题文本（搜索词、`Recent Videos` 或 `Recent Excerpt Lists`）
- 触发条件：单行标题超出顶栏可用宽度发生尾部省略（`...`）时
- 触发延迟：1秒
- Scenario ID：truncated.command_panel.secondary_title
- 所在位置：Command Panel Secondary Header 标题区

### 44. 台词队列控制栏来源文本（Cue Queue Source）
- 显示内容：完整的台词队列来源原文本（搜索词、摘录集名称或单条台词链接来源 `Deep Link` / `深度链接` / `深度連結`）
- 触发条件：单行来源文本超出控制栏上排可用宽度发生尾部省略（`...`）时
- 触发延迟：1秒
- Scenario ID：truncated.player.cue_queue_source
- 所在位置：Player Cue Queue Control Bar 上排来源内容区

### 45. 设置窗口顶栏分类标题（Settings Topbar Title）
- 显示内容：完整的当前设置分类标题文本
- 触发条件：单行分类标题超出顶栏可用宽度发生尾部省略（`...`）时
- 触发延迟：1秒
- Scenario ID：truncated.settings.topbar.title
- 所在位置：Settings Topbar 标题区

### 46. Cover Summary 辅助元数据与进度台词预览（Cover Summary Metadata & Progress）
- 显示内容：对应行的完整未截断原文（可读文件夹路径、数量与创建日期统计、或进度条上方完整序号与原台词）
- 触发条件：单行超出可用宽度发生尾部省略（`...`），或多行原台词被折叠为首行 `...` 省略时
- 触发延迟：1秒
- Scenario ID：`truncated.cover_summary.path` / `truncated.cover_summary.primary_metadata` / `truncated.cover_summary.progress`
- 所在位置：Library 二级与 Excerpt 二级 Cover Summary 第 1 行统计、Library 二级第 2 行文件夹路径、Excerpt 二级进度条上方台词预览

### 47. 面包屑导航各级目录节点（Breadcrumb Item）
- 显示内容：该面包屑节点的完整目录名称
- 触发条件：单个目录节点发生单行尾部省略（`...`）时
- 触发延迟：1秒
- Scenario ID：truncated.breadcrumb.item
- 所在位置：File 二/三级页面与远程文件夹（WebDAV / SMB / FTP / NFS）Step 2 面包屑各级节点

### 48. 远程目录浏览列表项名称（Remote Folder Browser Item Name）
- 显示内容：完整的文件夹或视频/字幕文件名称
- 触发条件：卡片标题发生单行尾部省略（`...`）时
- 触发延迟：1秒
- Scenario ID：truncated.remote_folder.item_name
- 所在位置：远程文件夹（WebDAV / SMB / FTP / NFS）Step 2 目录浏览列表中的未添加文件夹、已添加文件夹及视频/字幕文件卡片

### 49. 页面状态指示器文本（Workbench Status Indicator）
- 显示内容：完整的状态指示器文本
- 触发条件：窄窗空间不足发生单行尾部省略（`...`）时
- 触发延迟：1秒
- Scenario ID：truncated.status_indicator
- 所在位置：File 页面顶部操作栏右侧（及一级空状态下方）等 `Workbench Status Indicator`

### 50. 任务面板任务卡片文本（Task Card Title, Subtitle & Error）
- 显示内容：对应行的完整标题、进度/数量时间副标题或红色失败原因原文
- 触发条件：单行文本发生中间或尾部省略（`...`）时
- 触发延迟：1秒
- Scenario ID：`truncated.task_card.title` / `truncated.task_card.subtitle` / `truncated.task_card.error`
- 所在位置：Task Panel 各标签页任务卡片第 1 行标题、第 2 行统计副标题及 `Incomplete` 第 3 行红色失败原因

### 51. 对话框左上角标题与详情弹窗静态对象名称（Dialog Title & Detail Header Name）
- 显示内容：完整的对话框左上角标题或详情对象名称
- 触发条件：普通无居中标签对话框左上角标题单行省略，或 `Folder Info` / `Task Info` 顶部静态名称超出 2 行发生省略时
- 触发延迟：1秒
- Scenario ID：`truncated.dialog.title` / `truncated.detail_dialog.header_title`
- 所在位置：普通模态对话框左上角标题、`Folder Info` 与 `Task Info` 顶部图标右侧静态名称