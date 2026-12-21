# 版本

`main`

# 关联设计

- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/Toast Usage Registry.md`
- `docs/human/design/workbench/Excerpt and Export.md`
- `docs/human/design/workbench/Settings and Localization.md`
- `docs/human/design/playback/Playback Core.md`
- `docs/human/design/playback/Playback Edge Cases.md`

# 需求描述

在纯视频播放页的台词队列播放场景下，新增独立的「快速保存到摘录集」快捷键功能（类比游戏快速存档）：按下用户自定义快捷键后，将当前队列条目对应的台词直接保存到「保存到摘录集」菜单的第一个摘录集，并通过主窗口右下角 Toast 反馈结果。本功能默认不分配快捷键、不提供任何界面交互按钮、不新增手柄键位，不影响现有打开 `Playback Overlay` 后保存到摘录集的交互范式。

## 1. 设置项位置、默认键位与三语文案

1. **设置页分组与排序**：在 `Settings -> Shortcuts` 的 `Playback Overlay & Command Panel` 分组内，新增项排在 `Save to Excerpt List` 正下方、`Open More Menu` 正上方。
2. **默认键位与重置行为**：该项默认无快捷键（初始为 `Empty` 空状态，不显示 `Restore Default` 图标按钮）；用户绑定快捷键后跨重启持久化并显示 `Restore Default` 按钮，点击 `Restore Default` 或在录制态点击清除按钮均恢复为空状态且隐藏 `Restore Default` 按钮。
3. **三语文案**：

| 位置 / 提示场景 | English | 简体中文 | 繁體中文 |
| --- | --- | --- | --- |
| `Settings -> Shortcuts` 动作名称 | `Quick Save to Excerpt List` | `快速保存到摘录集` | `快速儲存到摘錄集` |
| 摘录集总数为 `0` 时的警告 Toast（右下角，`warning` 图标，持续 `3` 秒，末尾不加句号） | `No Available Excerpt Lists` | `没有可用的摘录集` | `沒有可用的摘錄集` |

## 2. 生效界面、冲突判定与输入屏蔽

1. **生效界面与冲突范围**：该快捷键**严格仅在纯视频播放页生效**；在 `Settings -> Shortcuts` 中仅与同样作用于纯视频播放页的快捷键参与冲突判定（`Playback` 分组全部项、`Open Tasks`、`Open Command Panel`），与 `Playback Overlay` 及 `Command Panel` 的快捷键互不冲突（例如可直接绑定为 `S`，与 `Save to Excerpt List` 的默认 `S` 不冲突）。
2. **单次触发与上层屏蔽**：按住不连发（仅首次按下触发一次，后续连发静默消费不响提示音）；当主窗口打开任意模态 `Dialog`、`Command Panel`、`Playback Overlay`、播放页弹出菜单，或处于进度条拖拽、窗口尺寸过渡、文本框聚焦状态时，一律屏蔽不触发。

## 3. 目标台词解析与各状态行为表

1. **目标台词**：在台词队列播放（搜索结果、摘录集、特定台词 Deep Link）中，始终取当前队列条目指向的那条台词（即 `Playback Overlay -> Playlist` 当前对应的那条台词）；在视频内快进/快退、拖动进度条，或在 `Playback Overlay -> Current` 跳播同视频的其他台词均不改变该目标台词；仅在切换队列上一条/下一条、自动切换至下一条或从 `Playback Overlay -> Playlist` 播放另一队列条目时更新。
2. **目标摘录集**：取与「保存到摘录集」菜单第一项完全一致的摘录集（实时跟随工作台 `Excerpt` 一级页当前排序方式，不受 `Excerpt` 一级页搜索词过滤影响）。
3. **各场景行为矩阵**：

| 当前播放模式与状态 | 目标台词与摘录集条件 | 按下已绑定快捷键后的表现 |
| --- | --- | --- |
| 非纯视频播放页（如打开了 `Dialog`、`Command Panel`、`Playback Overlay`、播放页菜单，或位于工作台） | 任意 | 不触发快速保存；按当前最上层界面既有规则处理（例如在 `Playback Overlay` / `Command Panel` 台词页按 `S` 照常触发 `Save to Excerpt List`） |
| 纯视频播放页 — **非队列播放**（媒体库、文件、最近观看的视频播放） | 任意 | 不拦截、不弹提示，交还系统按未绑定按键默认处理（发出系统默认无效按键提示音） |
| 纯视频播放页 — **队列播放**（含视频物理文件缺失黑屏态） | 当前队列台词已不在媒体库中 | 拦截保存，右下角弹出 `Cue Not in Library` 警告 Toast（`3` 秒） |
| 纯视频播放页 — **队列播放**（含视频物理文件缺失黑屏态） | 台词仍在库中，但摘录集总数为 `0` | 拦截保存、不弹出新建弹窗，右下角弹出 `No Available Excerpt Lists` 警告 Toast（`3` 秒） |
| 纯视频播放页 — **队列播放**（含视频物理文件缺失黑屏态） | 台词仍在库中，且首位摘录集已包含该台词 | 不重复写入、不更新编辑时间，右下角弹出与现有保存一致的已存在警告 Toast（`3` 秒） |
| 纯视频播放页 — **队列播放**（含视频物理文件缺失黑屏态） | 台词仍在库中，且首位摘录集尚未包含该台词 | 直接写入该摘录集并更新其编辑时间（不改变当前播放队列内容），右下角弹出与现有保存一致的 `Saved to “{List Name}”` 成功 Toast（`1.5` 秒，实心书签图标）；若写入失败或目标已失效则复用现有保存失败/目标不存在报错 Toast（`3` 秒） |

## 4. 防退步边界

1. 不修改视频播放页顶底栏、台词队列控制栏、`Playback Overlay` 底栏与 `Command Panel` 的任何按钮与交互布局。
2. 未绑定本快捷键（默认空状态）时，纯视频播放页与现有行为完全一致，不引入任何额外拦截或提示。
3. 不改变工作台、`Playback Overlay` 与 `Command Panel` 既有的 `Save to Excerpt List` 菜单展示、排序、新建摘录集流与 Toast 行为，也不改变手柄按键映射。
4. 保持现有快捷键冲突双向失效与持久化机制不变，且不涉及数据库结构变更。

# 验收标准

1. **设置页排序、默认空态、三语与冲突验证**：
   - 打开 `Settings -> Shortcuts`，确认 `Playback Overlay & Command Panel` 分组中 `Save to Excerpt List` 下方、`Open More Menu` 上方出现 `Quick Save to Excerpt List`，初始为空且无 `Restore Default` 按钮；切换 `English` / `简体中文` / `繁體中文` 确认动作名实时刷新为三语预期文案。
   - 将其绑定为 `S`，确认无冲突提示、出现 `Restore Default` 按钮且重启应用后保留；再尝试绑定为播放页已有键位（如 `F` 或 `K`），确认双向报红冲突且双方均失效；点击 `Restore Default` 或录制时点清除按钮确认恢复为空并隐藏 `Restore Default` 按钮。
2. **队列播放快速保存、Seek 不变与 Toast 验证**：
   - 将本快捷键绑定为 `S`，确认至少存在两个摘录集并在 `Excerpt` 一级页记住当前排第一的摘录集名称。
   - 分别从搜索结果、摘录集与单条台词 Deep Link 进入队列播放：在纯视频播放页直接按 `S`，确认右下角弹出 `已保存到“XXX”`（或当前语言对应文案），前往该摘录集确认已存入对应台词且当前播放队列未改变；再次按 `S` 确认弹出已存在警告 Toast；长按 `S` 确认不连发不响提示音。
   - 在视频内快进/快退或拖动进度条到其他台词，或进 `Playback Overlay -> Current` 跳播同视频另一句台词后回到播放页按 `S`，确认保存的仍是当前队列条目（即 `Playback Overlay -> Playlist` 对应的台词）；按下一条切到新队列条目后再按 `S`，确认保存新的队列台词。
   - 在队列播放时将目标视频物理文件临时移走造成黑屏报错后按 `S`，确认仍可正常保存（若该台词已被后台移出媒体库，则弹出 `台词不在媒体库中` 警告 Toast）。
3. **0 摘录集、非队列播放与上层屏蔽验证**：
   - 删除全部摘录集（总数为 `0`）后，在队列播放页按 `S`，确认不弹新建弹窗、右下角弹出三语对应的无可用摘录集警告 Toast（切换语言验证三语）。
   - 从媒体库、文件或最近观看进入非队列视频播放，在播放页按 `S`，确认不弹提示且发出系统默认无效按键提示音。
   - 在队列播放期间分别打开 `Playback Overlay`、`Command Panel`、任务面板或播放页弹出菜单后按 `S`，确认不触发快速保存（在 `Playback Overlay` 与 `Command Panel -> Search Results` 按 `S` 照常打开 `Save to Excerpt List` 菜单）。
