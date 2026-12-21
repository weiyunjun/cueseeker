# Toast 与 Feedback 调用场景注册表 (Toast & Feedback Usage Registry)

## 规范总则

1. **持续时间分档（Stay Duration）**：
   - **轻提示（1.5秒）**：成功的瞬态操作反馈（复制成功、摘录成功、截图成功等）。
   - **报错与警示（3秒）**：操作失败、目标失效、条目已存在、媒体库拦截等。
   - **播放器常规 HUD（1秒）**：视频播放高频控制与导航边界提示（播放/暂停、快进快退松手后、音量、倍速、字幕开关、列表切换等）。
2. **标点规范**：所有 Toast 与 Feedback 文案（含英、简、繁）末尾**一律不加句号**。
3. **图标语义**：
   - 报错、警示、失效、已存在及不可用拦截统一使用 `warning`。
   - 成功与功能操作使用对应语义图标（`copy`、`export`、`bookmarkSimple`、`camera`、`play`、`pause` 等）。
4. **出现位置与组件**：
   - **Toast（Bottom Right）**：主窗口右下角最多 3 层折叠堆叠提示容器（全应用统一使用标准明暗样式，覆盖 Workbench、Player、Playback Overlay、Command Panel、模态弹窗与 Deep Link 提示）。
   - **Playback Feedback（Player Top-Left）**：播放器画面左上角单槽胶囊提示容器（仅用于视频播放画面直接触发的播放控制与状态反馈，无进出场动画）。

---

## 一、Workbench 表格操作（Table Toast）

### 复制单行台词文本
- 英文：Cue Text Copied
- 简体中文：已复制台词文本
- 繁体中文：已拷貝台詞文字
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：table.row.copy_cue_text
- 出现位置：App Center
- 动画：Default

### 复制单行台词组文本
- 英文：Cue Group Text Copied
- 简体中文：已复制台词组文本
- 繁体中文：已拷貝台詞組文字
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：table.row.copy_cue_group_text
- 出现位置：App Center
- 动画：Default

### 复制单行台词深度链接
- 英文：Cue Deep Link Copied
- 简体中文：已复制台词深度链接
- 繁体中文：已拷貝台詞深度連結
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：table.row.copy_deep_link
- 出现位置：App Center
- 动画：Default

### 复制单行台词组深度链接
- 英文：Cue Group Deep Link Copied
- 简体中文：已复制台词组深度链接
- 繁体中文：已拷貝台詞組深度連結
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：table.row.copy_cue_group_deep_link
- 出现位置：App Center
- 动画：Default

### 复制选中行深度链接
- 英文：Deep Links Copied
- 简体中文：已复制深度链接
- 繁体中文：已拷貝深度連結
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：table.selection.copy_deep_links
- 出现位置：App Center
- 动画：Default

### 复制选中多行表格内容
- 英文：Table Copied
- 简体中文：已复制表格
- 繁体中文：已拷貝表格
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：table.selection.copy_table
- 出现位置：App Center
- 动画：Default

---

## 二、摘录管理相关（Excerpt Toast）

### 目标写入成功，且已从来源列表移除
- 英文：Moved to “{List Name}”
- 简体中文：已移动到“{List Name}”
- 繁体中文：已移動至「{List Name}」
- 图标：bookmarkSimple (fill)
- 持续时间：1.5秒
- Scenario ID：excerpt.move.succeeded
- 出现位置：App Center
- 动画：Default

### 目标副本创建成功
- 英文：Duplicated to “{List Name}”
- 简体中文：已复制到“{List Name}”
- 繁体中文：已複製至「{List Name}」
- 图标：bookmarkSimple (fill)
- 持续时间：1.5秒
- Scenario ID：excerpt.duplicate.succeeded
- 出现位置：App Center
- 动画：Default

### 保存成功
- 英文：Saved to “{List Name}”
- 简体中文：已保存到“{List Name}”
- 繁体中文：已儲存至「{List Name}」
- 图标：bookmarkSimple (fill)
- 持续时间：1.5秒
- Scenario ID：excerpt.save.succeeded
- 出现位置：App Center
- 动画：Default

### 通过深度链接添加台词成功
- 英文：Added 1 cue / Added {count} cues
- 简体中文：已添加 1 条台词 / 已添加 {count} 条台词
- 繁体中文：已加入 1 條台詞 / 已加入 {count} 條台詞
- 图标：bookmarkSimple (fill)
- 持续时间：1.5秒
- Scenario ID：excerpt.add_cues.succeeded
- 出现位置：Bottom Right
- 动画：Default
- 说明：在 Excerpt 二级详情页通过「添加台词」弹窗实际新写入至少 1 条台词时弹出，仅展示实际新添加条数（不展示跳过的重复或无效条数）。

### 执行时目标列表已经不存在
- 英文：“{List Name}” is no longer available
- 简体中文：“{List Name}”已不存在
- 繁体中文：「{List Name}」已不存在
- 图标：warning
- 持续时间：3秒
- Scenario ID：excerpt.destination.unavailable
- 出现位置：App Center
- 动画：Default

### 目标列表已经包含同一CueID的目标
- 英文：This cue already exists in “{List Name}”
- 简体中文：“{List Name}”中已存在该台词
- 繁体中文：「{List Name}」中已有此台詞
- 图标：warning
- 持续时间：3秒
- Scenario ID：excerpt.destination.cue.already_exists
- 出现位置：App Center
- 动画：Default

### 非目标消失原因导致移动失败，来源数据保持不变
- 英文：Couldn’t move the cue
- 简体中文：移动台词出错
- 繁体中文：移動台詞時發生錯誤
- 图标：warning
- 持续时间：3秒
- Scenario ID：excerpt.move.failed
- 出现位置：App Center
- 动画：Default

### 非目标消失原因导致保存失败
- 英文：Couldn’t save to “{List Name}”
- 简体中文：保存到“{List Name}”出错
- 繁体中文：儲存至「{List Name}」時發生錯誤
- 图标：warning
- 持续时间：3秒
- Scenario ID：excerpt.save.failed
- 出现位置：App Center
- 动画：Default

### 非目标消失原因导致复制失败
- 英文：Couldn’t duplicate the cue
- 简体中文：复制台词出错
- 繁体中文：複製台詞時發生錯誤
- 图标：warning
- 持续时间：3秒
- Scenario ID：excerpt.duplicate.failed
- 出现位置：App Center
- 动画：Default

### 没有可用的摘录集
- 英文：No Available Excerpt Lists
- 简体中文：没有可用的摘录集
- 繁体中文：沒有可用的摘錄集
- 图标：warning
- 持续时间：3秒
- Scenario ID：excerpt.no_available_lists
- 出现位置：Bottom Right
- 动画：Default
- 说明：在纯视频播放页台词队列播放中按下 `Quick Save to Excerpt List` 快捷键，当前队列台词仍在媒体库中但摘录集总数为 `0` 时拦截保存、不弹出新建弹窗并触发此提示。

---

## 三、媒体库边界拦截（Library Interception Toast）

### 台词不在媒体库中
- 英文：Cue Not in Library
- 简体中文：台词不在媒体库中
- 繁体中文：台詞不在媒體庫中
- 图标：warning
- 持续时间：3秒
- Scenario ID：cue_not_in_library
- 出现位置：App Center
- 动画：Default
- 说明：在 Workbench 表格行菜单或批量选择工具栏中点击 `Copy Cue Deep Link`、`Copy Cue Group Deep Link`、`Copy Deep Links` 或 `Save to Excerpt List` 且所属视频已从媒体库移除时，或外部唤起 `cueseeker://cue?id=...` 的目标 `CueID` 不存在/已不在媒体库中时触发拦截。

### 文件夹不在媒体库中
- 英文：Folder Not in Library
- 简体中文：文件夹不在媒体库中
- 繁体中文：資料夾不在媒體庫中
- 图标：warning
- 持续时间：3秒
- Scenario ID：library.folder.not_in_library
- 出现位置：Bottom Right
- 动画：Default
- 说明：在 Library 一级卡片菜单或二级顶部次按钮点击 `View in Files`、以及在 File 一/二级文件夹卡片菜单点击 `View in Library` 时，若目标文件夹已不在媒体库中，触发拦截且不切页。

### 视频不在媒体库中
- 英文：Video Not in Library
- 简体中文：视频不在媒体库中
- 繁体中文：影片不在媒體庫中
- 图标：warning
- 持续时间：3秒
- Scenario ID：library.video.not_in_library
- 出现位置：Bottom Right
- 动画：Default
- 说明：在工作台 `Recent -> Videos` 或 Library 二级视频卡片菜单点击 `View in Files`、以及在 File 二/三级视频行菜单点击 `View in Library` 时，若目标视频已不在媒体库中，触发拦截且不切页。

### 字幕不在媒体库中
- 英文：Subtitle Not in Library
- 简体中文：字幕不在媒体库中
- 繁体中文：字幕不在媒體庫中
- 图标：warning
- 持续时间：3秒
- Scenario ID：library.subtitle.not_in_library
- 出现位置：Bottom Right
- 动画：Default
- 说明：在 File 二/三级字幕行菜单点击 `View in Library` 时，若目标字幕已不在媒体库中，触发拦截且不切页。

### 摘录集不在媒体库中
- 英文：Excerpt List Not in Library
- 简体中文：摘录集不在媒体库中
- 繁体中文：摘錄集不在媒體庫中
- 图标：warning
- 持续时间：3秒
- Scenario ID：library.excerpt_list.not_in_library
- 出现位置：Bottom Right
- 动画：Default
- 说明：在工作台 `Recent -> Excerpt Lists` 卡片菜单点击 `Go to Excerpt List` 时，若目标摘录集已被删除，触发拦截且不切页。

### 找不到文件夹
- 英文：Folder Not Found
- 简体中文：找不到文件夹
- 繁体中文：找不到資料夾
- 图标：warning
- 持续时间：3秒
- Scenario ID：library.folder.not_found
- 出现位置：Bottom Right
- 动画：Default
- 说明：对本地文件夹、视频或字幕点击 `Reveal in Finder`（媒体卡片菜单、File 一至三级卡片/文件行菜单、Search 与 Excerpt 二级表格行菜单）或在 Library 二级顶部点击本地文件夹路径时，若目标自身不存在且上一级父文件夹也已失效或不可访问（含已断开拔出的外接移动存储卷顶层根目录），触发拦截且不调起访达。

---

## 四、播放器、Playback Overlay 与 Command Panel 操作（Playback Toast）

### 轻提示（1.5秒）

#### 复制选中的字幕文本
- 英文：Selected Text Copied
- 简体中文：已复制选中文本
- 繁体中文：已拷貝選取文字
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：playback.feedback.selected_text_copied
- 出现位置：Bottom Right
- 动画：Default

#### 复制单句字幕台词
- 英文：Cue Text Copied
- 简体中文：已复制台词文本
- 繁体中文：已拷貝台詞文字
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：playback.feedback.cue_text_copied
- 出现位置：Bottom Right
- 动画：Default

#### 复制单句台词深度链接
- 英文：Cue Deep Link Copied
- 简体中文：已复制台词深度链接
- 繁体中文：已拷貝台詞深度連結
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：playback.feedback.deep_link_copied
- 出现位置：Bottom Right
- 动画：Default

#### 复制单句台词组深度链接
- 英文：Cue Group Deep Link Copied
- 简体中文：已复制台词组深度链接
- 繁体中文：已拷貝台詞組深度連結
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：playback.feedback.cue_group_deep_link_copied
- 出现位置：Bottom Right
- 动画：Default

#### 复制台词长截图
- 英文：Collage Copied
- 简体中文：已复制长截图
- 繁体中文：已拷貝長截圖
- 图标：copy
- 持续时间：1.5秒
- Scenario ID：playback.feedback.collage_copied
- 出现位置：Bottom Right
- 动画：Default

#### 导出台词长截图
- 英文：Collage Exported
- 简体中文：已导出长截图
- 繁体中文：已匯出長截圖
- 图标：export
- 持续时间：1.5秒
- Scenario ID：playback.feedback.collage_exported
- 出现位置：Bottom Right
- 动画：Default

#### 复制视频截图
- 英文：Screenshot Copied
- 简体中文：已复制截图
- 繁体中文：已拷貝截圖
- 图标：camera
- 持续时间：1.5秒
- Scenario ID：playback.feedback.screenshot_copied
- 出现位置：Bottom Right
- 动画：Default

---

### 报错与警示（3秒）

#### 当前无字幕
- 英文：No Subtitle
- 简体中文：无字幕
- 繁体中文：沒有字幕
- 图标：warning
- 持续时间：3秒
- Scenario ID：playback.feedback.no_subtitle
- 出现位置：Bottom Right
- 动画：Default

#### 复制失败
- 英文：Copy Failed
- 简体中文：复制失败
- 繁体中文：拷貝失敗
- 图标：warning
- 持续时间：3秒
- Scenario ID：playback.feedback.copy_failed
- 出现位置：Bottom Right
- 动画：Default

#### 导出失败
- 英文：Export Failed
- 简体中文：导出失败
- 繁体中文：匯出失敗
- 图标：warning
- 持续时间：3秒
- Scenario ID：playback.feedback.export_failed
- 出现位置：Bottom Right
- 动画：Default

#### 台词长截图未就绪
- 英文：Collage Not Ready
- 简体中文：长截图未就绪
- 繁体中文：長截圖未就緒
- 图标：warning
- 持续时间：3秒
- Scenario ID：playback.feedback.collage_not_ready
- 出现位置：Bottom Right
- 动画：Default

#### 台词长截图未选择台词
- 英文：Select at Least One Cue
- 简体中文：请至少选择一条台词
- 繁体中文：請至少選擇一條台詞
- 图标：warning
- 持续时间：3秒
- Scenario ID：playback.feedback.collage_no_cue_selected
- 出现位置：Bottom Right
- 动画：Default

#### 台词不在媒体库中
- 英文：Cue Not in Library
- 简体中文：台词不在媒体库中
- 繁体中文：台詞不在媒體庫中
- 图标：warning
- 持续时间：3秒
- Scenario ID：playback.feedback.not_in_library
- 出现位置：Bottom Right
- 动画：Default
- 说明：在 Playback Overlay 或 Command Panel 中，当所属视频已从媒体库移除，用户尝试保存到摘录或执行 `Copy Cue Deep Link` / `Copy Cue Group Deep Link` 时触发拦截；在纯视频播放页台词队列播放中按下 `Quick Save to Excerpt List` 快捷键且当前队列台词已不在媒体库中时同样触发此拦截。

---

## 四（续）、播放器画面反馈与 HUD（Playback Feedback）

### 播放器画面反馈（Player Top-Left）

#### 加载中
- 英文：Loading
- 简体中文：加载中
- 繁体中文：載入中
- 图标：Spinner
- 持续时间：随加载状态（延迟 300ms 出现，画面就绪或失败时消失）
- Scenario ID：playback.hud.loading
- 出现位置：Player Top-Left
- 动画：None

#### 播放 / 暂停
- 英文：Play / Pause
- 简体中文：播放 / 暂停
- 繁体中文：播放 / 暫停
- 图标：play (fill) / pause (fill)
- 持续时间：1秒
- Scenario ID：playback.hud.play_pause
- 出现位置：Player Top-Left
- 动画：None

#### 快进 / 快退
- 英文（第一行）：Forward {N} s / Backward {N} s
- 简体中文（第一行）：快进 {N} 秒 / 快退 {N} 秒
- 繁体中文（第一行）：快轉 {N} 秒 / 倒轉 {N} 秒
- 第二行：<目标时间>/<视频总时长>（按当前视频总时长统一使用 `MM:SS` 或 `HH:MM:SS`，斜杠两侧无空格）
- 图标：caretRight / caretLeft
- 持续时间：按住期间常显，松手后 1 秒
- Scenario ID：playback.hud.seek
- 出现位置：Player Top-Left
- 动画：None

#### 视频开头 / 末尾边界
- 英文（第一行）：Already at Start of Video / Already at End of Video
- 简体中文（第一行）：已经在视频开头 / 已经在视频末尾
- 繁体中文（第一行）：已經在影片開頭 / 已經在影片結尾
- 第二行：00:00/<视频总时长>（或 00:00:00/<视频总时长>）/ <视频总时长>/<视频总时长>
- 图标：caretLeft / caretRight
- 持续时间：按住期间常显，松手后 1 秒
- Scenario ID：playback.hud.video_edge
- 出现位置：Player Top-Left
- 动画：None

#### 音量调节与静音
- 英文：{volume}% / Muted
- 简体中文：{volume}% / 已静音
- 繁体中文：{volume}% / 已靜音
- 图标：speakerSimpleHigh / speakerSimpleLow / speakerSimpleX
- 持续时间：1秒
- Scenario ID：playback.hud.volume
- 出现位置：Player Top-Left
- 动画：None

#### 倍速调节
- 英文：{speed}x
- 简体中文：{speed}x
- 繁体中文：{speed}x
- 图标：speedometer
- 持续时间：1秒
- Scenario ID：playback.hud.speed
- 出现位置：Player Top-Left
- 动画：None

#### 字幕开关与切换
- 英文：Subtitles On / Subtitles Off / Subtitle Switched
- 简体中文：字幕已开 / 字幕已关 / 字幕已切换
- 繁体中文：字幕已開 / 字幕已關 / 字幕已切換
- 图标：subtitles / subtitlesSlash / subtitles
- 持续时间：1秒
- Scenario ID：playback.hud.subtitles
- 出现位置：Player Top-Left
- 动画：None

#### 播放列表导航
- 英文（第一行）：Previous Cue / Next Cue / Auto Switch / Previous Video / Next Video（不附加 `×N` 计数；`Auto Switch` 仅用于台词队列自动切词倒计时触发，手动触发下一条始终显示 `Next Cue`）
- 简体中文（第一行）：上一条台词 / 下一条台词 / 自动切换 / 上一个视频 / 下一个视频
- 繁体中文（第一行）：上一條台詞 / 下一條台詞 / 自動切換 / 上一部影片 / 下一部影片
- 第二行：<当前序号>/<列表有效总数>（不带 `#` 前缀、无千分位逗号、斜杠两侧无空格）
- 图标：caretLeft / caretRight
- 持续时间：按住快捷键/手柄期间常显，松手后 1 秒（点击底栏按钮或台词 `Auto Switch` 自动切换为 1 秒）
- Scenario ID：playback.hud.navigation
- 出现位置：Player Top-Left
- 动画：None

#### 播放列表到达边界
- 英文（第一行）：Already at First Cue / Already at Last Cue / Already at First Video / Already at Last Video
- 简体中文（第一行）：已经是第一条台词 / 已经是最后一条台词 / 已经是第一个视频 / 已经是最后一个视频
- 繁体中文（第一行）：已經是第一條台詞 / 已經是最後一條台詞 / 已經是第一部影片 / 已經是最後一部影片
- 第二行：1/<列表有效总数> / <列表有效总数>/<列表有效总数>
- 图标：caretLeft / caretRight
- 持续时间：按住快捷键/手柄期间常显，松手后 1 秒
- Scenario ID：playback.hud.navigation_edge
- 出现位置：Player Top-Left
- 动画：None

#### 播放列表无可用台词
- 英文：No Available Cues
- 简体中文：没有可用的台词
- 繁体中文：沒有可用的台詞
- 图标：warning
- 持续时间：1秒（Player Top-Left）/ 3秒（Bottom Right Toast）
- Scenario ID：playback.hud.no_available_cues
- 出现位置：Player Top-Left（Search 或 Excerpt 台词播放列表手动切句无有效项时；Auto Switch 无可用项时静默保持暂停，不触发）/ Bottom Right（两处 Recent Excerpt Lists 或未刷新的 Excerpt 二级界面 Play / Resume 打开在当前搜索与筛选下无有效台词的摘录集时）
- 动画：None（Player Top-Left）/ Default（Toast）

#### 播放列表无可用视频
- 英文：No Available Videos
- 简体中文：没有可用的视频
- 繁体中文：沒有可用的影片
- 图标：warning
- 持续时间：1秒
- Scenario ID：playback.hud.no_available_videos
- 出现位置：Player Top-Left
- 动画：None

---

## 五、任务队列与卡片操作（Task Toast）

### 任务状态已经改变
- 英文：Task status has changed
- 简体中文：任务状态已经改变
- 繁体中文：任務狀態已經改變
- 图标：warning
- 持续时间：3秒
- Scenario ID：task.action.status_changed
- 出现位置：App Center
- 动画：Default
- 说明：在 Task 卡片弹出菜单打开期间，若任务状态已改变（如进行中转为已结束），用户点击移除任务时触发拦截报错。

### 任务记录已不存在
- 英文：Task record no longer exists
- 简体中文：任务记录已不存在
- 繁体中文：任務記錄已不存在
- 图标：warning
- 持续时间：3秒
- Scenario ID：task.detail.record_not_found
- 出现位置：App Center
- 动画：Default
- 说明：在 File 界面点击状态文字查看任务详情时，若对应任务记录已在任务面板中删除，触发拦截提示。

---

## 六、外部唤起校验与拦截（Deep Link Toast）

### 无效的深度链接
- 英文：Invalid Deep Link
- 简体中文：无效的深度链接
- 繁体中文：無效的深度連結
- 图标：warning
- 持续时间：3秒
- Scenario ID：deep_link.invalid
- 出现位置：Bottom Right
- 动画：Default
- 说明：外部唤起的 `cueseeker://` 链接动作未知、参数缺失或格式非法，或 `cueseeker://search?q=` 解码并剔除不可见控制字符与首尾空白后为空时触发（目标 `CueID` 不在媒体库中时复用 `cue_not_in_library`）。

### 模态弹窗打开期间拦截 Deep Link
- 英文：Close Current Dialog First
- 简体中文：请先关闭当前弹窗
- 繁体中文：請先關閉目前對話框
- 图标：warning
- 持续时间：3秒
- Scenario ID：deep_link.blocked_by_dialog
- 出现位置：Bottom Right
- 动画：Default
- 说明：主窗口任意模态 Dialog 打开期间收到合法 `search` 或 `cue` Deep Link 时拦截提示，保持当前弹窗与已展开菜单不变。

### Command Panel 打开期间拦截台词播放 Deep Link
- 英文：Close Command Panel First
- 简体中文：请先关闭命令面板
- 繁体中文：請先關閉命令面板
- 图标：warning
- 持续时间：3秒
- Scenario ID：deep_link.blocked_by_command_panel
- 出现位置：Bottom Right
- 动画：Default
- 说明：播放页打开 Command Panel（上方无模态 Dialog）期间收到合法 `cueseeker://cue?id=...` 时拦截提示，保持面板、已展开菜单与播放状态不变。
