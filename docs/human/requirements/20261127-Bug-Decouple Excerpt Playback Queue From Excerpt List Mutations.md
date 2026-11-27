# 版本

main

# 关联设计

- `docs/human/design/workbench/Excerpt and Export.md`
- `docs/human/design/playback/Playback Core.md`
- `docs/human/design/playback/Command Panel.md`
- `docs/human/design/playback/Playback Edge Cases.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/Empty State Icon Registry.md`

# 需求描述

1. **摘录播放队列与摘录集实体解耦**：
   - 从任意摘录集入口（工作台 `Excerpt` 二级界面点击表格行、点击顶部 `Play` / `Resume` 按钮、工作台 `Recent -> Excerpt Lists` 点击卡片、播放页 `Command Panel -> Recent Excerpt Lists` 点击卡片）进入播放时，按起播瞬间该摘录集在当前搜索词、筛选条件与排序方式下的有效台词序列生成**独立的当前播放队列快照**，与点击搜索结果生成的台词播放队列一致，队列本身不等于原摘录集实体。
   - 队列仅保留来源摘录集关联用于回写播放进度：当队列内某句台词实际起播时（含首次起播、上/下一条切集、自动连播、在 `Playback Overlay -> Playlist` 中选句播放），若来源摘录集仍存在且仍包含该有效台词，则按单个列表内台词唯一性更新该摘录集的目标摘录进度与最近播放时间；若来源摘录集已被删除或该台词已不在该摘录集中，则跳过进度回写，不影响当前播放与队列操作。

2. **播放期间摘录集变更与媒体库变更的状态边界**：

| 播放期间发生的操作 | 当前播放与上/下一条切集 | `Playback Overlay -> Playlist` | 来源摘录集进度回写 | 退出播放页返回 `Excerpt` 二级界面 |
| --- | --- | --- | --- | --- |
| 向来源摘录集添加新摘录 | 保持原队列顺序与边界不变 | 保持原队列条目与总数不变 | 切集播放原队列台词时正常更新进度 | 立即刷新并展示包含新摘录的最新表格，顶部有效摘录数与进度分母同步更新 |
| 在 `Command Panel -> Recent Excerpt Lists` 删除来源摘录集 | 视频继续正常播放，上/下一条切集与自动连播按原队列照常可用 | 完整保留并正常展示原队列全部台词，支持播放、复制文本、复制深链接与保存到其它摘录集（绝不因摘录集删除而变空白） | 停止回写（摘录集已不存在） | 若进入播放前位于该被删摘录集二级界面，返回后停留在该二级页面并展示失效空状态（顶栏保持 `Excerpt`，隐藏封面简介、工具栏与表格骨架，正文居中展示 `excerpt-question` 图标与「该摘录集已不在媒体库中。 / `This list is no longer in the library.` / 該摘錄集已不在媒體庫中。」）；再次点击顶栏后退才返回已移除该卡片的 `Excerpt` 一级总览 |
| 在 `Command Panel -> Recent Excerpt Lists` 重新点击该摘录集（含有效项） | 按该摘录集最新内容重新解析起播项并替换切集范围 | 替换为包含最新摘录的新播放队列 | 按该摘录集正常记录与更新进度 | 返回后展示最新表格与更新后的播放进度 |
| 后台移除文件夹或重新索引导致台词离开媒体库 | 维持既有非干扰性与失效切集规则（全部失效时切集提示 `No Available Excerpts`） | 维持既有规则（浮层打开期间冻结，关闭重开后按台词本身是否仍在媒体库中剔除失效项） | 目标摘录离开媒体库时按既有规则永久清空 | 按既有边界刷新规则更新可用与失效状态 |

3. **修复 `Excerpt` 二级界面返回后表格未刷新的问题**：
   - 在播放页内（`Playback Overlay` 或 `Command Panel` 搜索结果）将台词保存到当前工作台正打开的摘录集（含新建摘录集并保存、单条保存）后，待新摘录落库完成并退出播放页返回 `Excerpt` 二级界面时（无论保存后立即返回还是停留后再返回），表格必须拉取最新数据完成刷新，不再停留在旧表格内容，且二级界面表格刷新不得反向改写当前播放队列。

4. **防退步边界**：
   - 直接在工作台 `Excerpt` 二级界面通过顶部 `More -> Delete List` 删除当前摘录集后自动退回 `Excerpt` 一级总览，以及搜索结果播放队列、媒体库视频播放列表、`Recent Excerpt Lists` 时间分组规则、`Excerpt` 二级界面顶部 `Cover Summary` 三态规则、过滤后无有效摘录时拦截播放并弹出 `No Available Excerpts` 提示的既有行为保持不变。

# 验收标准

1. **播放期间添加摘录不改变当前队列，返回二级界面展示最新表格**：
   - 在工作台打开某摘录集（例如含 2 条摘录）的 `Excerpt` 二级界面，点击其中 1 条进入播放页，打开 `Playback Overlay -> Playlist` 确认显示 2 条。
   - 切到 `Playback Overlay -> Current`（或打开 `Command Panel` 搜索结果），将另 1 句新台词保存到该摘录集：再看 `Playback Overlay -> Playlist` 仍保持原 2 条不变，上/下一条切集范围仍为原 2 条。
   - 在保存后立即按 `Esc` 退出播放页返回 `Excerpt` 二级界面（以及重复一次在保存后等待数秒再退出播放页）：二级界面表格均立即显示包含新增台词在内的 3 条摘录，顶部计数与进度分母同步为 3。
   - 再次进入播放后打开 `Command Panel -> Recent Excerpt Lists` 点击该摘录集卡片，此时播放队列更新为最新的 3 条摘录。

2. **播放期间删除来源摘录集后，播放队列照常显示，退出播放返回二级失效页**：
   - 从某摘录集（例如含 3 条摘录）进入播放页，打开 `Command Panel -> Recent Excerpt Lists`，右键点击该摘录集卡片执行 `Delete List` 并确认删除：卡片从 `Recent Excerpt Lists` 中移除，视频播放不中断。
   - 关闭 `Command Panel` 后打开 `Playback Overlay -> Playlist`：列表完整显示原队列的 3 条台词（不出现空白或空状态提示），在列表中切换选中项点击 `Play`、复制台词、复制深链接、将台词保存到其它摘录集，以及在播放器中触发上/下一条切集与自动连播均正常工作。
   - 退出播放页返回工作台：若进入播放前位于该被删摘录集的二级界面，主窗口停留在 `Excerpt` 二级失效页面（顶栏标题为 `Excerpt`，无封面简介、搜索筛选栏与表格，正文居中展示书签问号图标与「该摘录集已不在媒体库中。」提示）；再次点击主窗口左上角后退按钮，回到已移除该卡片的 `Excerpt` 一级总览。而在工作台 `Excerpt` 二级界面直接点击顶部 `More -> Delete List` 删除当前摘录集时，确认后仍直接自动退回 `Excerpt` 一级总览。

3. **媒体库失效边界不退步**：
   - 从摘录集进入播放后，若后台移除对应视频/字幕所在文件夹使队列内台词离开媒体库，重新打开 `Playback Overlay -> Playlist` 正确剔除已离开媒体库的台词，全部离开媒体库时展示无可用项空状态并在切集时弹出 `No Available Excerpts` 反馈。
