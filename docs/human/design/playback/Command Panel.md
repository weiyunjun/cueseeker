# 默认条目
1. Paste Current Cue（存在可用台词时显示；从 `Playback Overlay` 的 `Current`、台词 `Playlist`、`Collage` 打开时取当前聚焦台词，从播放页或 `Video Playlist` 打开时按 `Default Current Cue` 规则取当前时间点命中台词；触发后按单行搜索框规则粘贴进顶部搜索框当前选区/光标处并将光标停在刚粘贴台词之后，列表选中归位至首项 `Search`，不修改系统剪贴板、不弹 Toast，保持面板打开）
2. Recent Videos
3. Recent Excerpt Lists
4. Return to Workbench（关闭面板与播放页及下层已打开的 Playback Overlay，保存播放记录并返回进入播放前的工作台页面）
5. Exit CueSeeker（保存播放记录并退出应用）

# 搜索行为
1. 在这个界面，使用 Deep Link（URL Scheme）调用搜索或者直接搜索，都会视为一次正式搜索。
2. 第1条涉及的2种搜索行为，都会保留当前Filter与排序。
3. 搜索框与搜索结果界面同Workbench的Search界面在应用运行期间持久共用同一套搜索词、Filter、排序与搜索结果。
4. 一级界面有搜索词时仅实时统计精确结果数，统计完成后在 `Search <搜索词>` 行右侧显示 `xx results`；进入搜索结果界面时再执行搜索并加载结果。
5. 搜索结果界面全量按需展示，不设条数上限；默认排序下首屏 100 条就绪后即刻渲染，后台继续加载全量结果并在原结果集尾部平滑扩展（保持当前焦点、滚动与已划选文本不中断）。若一级界面在相同搜索词与 Filter 且索引未变更下已统计出精确总数，进入结果页后在全量加载期间立即承接并显示该总数，加载完成后同步为最新精确总数（一级未算完、变更 Filter/排序/索引、划词重搜或搜索失败时不残留旧总数）。