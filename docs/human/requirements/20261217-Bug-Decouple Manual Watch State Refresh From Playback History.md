# 版本

`main`

# 关联设计

- `docs/human/design/workbench/Library and File.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`

# 需求描述

修复对新添加、从未播放过的文件夹或单集视频执行手动标记观看状态（`Mark as Finished` / `Mark All as Finished`、`Mark as Watching` / `Mark All as Watching`、`Mark as Unwatched` / `Mark All as Unwatched`）时，界面卡片上的观看状态徽章无法更新、始终停留在 `Unwatched` 的问题。本需求不涉及数据库结构变更。

## 1. 观看状态展示与手动标记刷新规则

媒体库与最近观看的视频卡片展示数据直接以独立的观看状态（`Unwatched` / `Watching` / `Finished`）驱动状态徽章展示，不再依赖播放历史记录是否存在，也不通过播放历史起止时间间接反推观看状态。

在全应用所有支持标记观看状态的入口（工作台 `Library` 一级文件夹卡片菜单、工作台 `Library` 二级顶部 `Cover Summary` `More` 菜单与单集视频卡片菜单、工作台 `Recent -> Videos` 卡片菜单，以及播放页 `Playback Overlay -> Video Playlist` 与 `Command Panel -> Recent Videos` 底栏 `More` 菜单和对应快捷键 `1` / `2` / `3`）执行手动标记，或通过实际播放推进观看状态时，各状态组合下的界面表现遵循下表：

| 视频当前播放历史状态 | 触发动作 | 卡片观看状态徽章 | 播放进度与最近播放记录（`Recent` 分组及 `Play` / `Resume`） |
| --- | --- | --- | --- |
| **新添加、从未播放过**（位于 `Recent -> Videos` 的 `Never Played` 分组，菜单首项为 `Play`） | 手动标记为 `Finished`、`Watching` 或 `Unwatched`（含文件夹级批量标记与单集标记） | **立即原地更新为所选目标状态**（无需切页或重启应用），筛选与摘录中的观看状态统计同步更新 | **保持无最近播放记录**：播放进度保持 `00:00`，继续留在 `Never Played` 分组，文件夹级与单集级菜单首项仍显示 `Play` |
| **已产生过最近播放记录**（位于 `Recent -> Videos` 的已播放时间分组，菜单首项为 `Resume`） | 手动标记为 `Finished`、`Watching` 或 `Unwatched`（含文件夹级批量标记与单集标记） | **立即原地更新为所选目标状态**，筛选与摘录中的观看状态统计同步更新 | **保留原有播放进度与最近播放时间**：封面进度条、时间戳、在已播放时间分组中的排位及 `Resume` 判定均保持不变 |
| **任意在库视频**（含此前从未播放但已被手动标记为 `Finished` 或 `Watching` 的视频） | 实际打开播放、唤起浮层或面板自动暂停保存进度、播放到达完播点或退出播放 | 未标为 `Finished` 的视频起播后进入 `Watching`（到达完播点进入 `Finished`）；已处于 `Finished` 的视频再次打开起播保持 `Finished` | 正常记录并更新播放进度与最近播放时间，进入 `Last 7 Days` 分组并切换为 `Resume` |

## 2. 防退步与不改动边界

1. 全入口的 `Play` / `Resume` 判定与起播规则、文件夹与单集排序规则、`Recent` 时间分组划分规则、视频移出媒体库后的 Tombstone 保留与恢复规则均保持不变。
2. 播放页唤起 `Command Panel` 或打开 `Playback Overlay` 自动暂停时的非阻塞响应表现保持不变。
3. 各页面卡片菜单项构成、分隔线位置、文案及快捷键键位绑定保持不变。

# 验收标准

1. **新添加未播放文件夹与单集的跨入口标记验证**：
   - 新添加一个从未播放过的多集视频文件夹后：
     1. 在 `Library` 一级右键该文件夹卡片点击 `Mark All as Finished`：点进该文件夹 `Library` 二级详情页并切到 `Recent -> Videos` 的 `Never Played` 分组，确认所有剧集及 `Never Played` 代表卡片的状态徽章均已显示为 `Finished`，顶部主按钮与卡片菜单首项仍为 `Play`，且该文件夹未进入 `Last 7 Days` 分组；
     2. 在 `Library` 二级详情页顶部 `Cover Summary` `...` 菜单依次点击 `Mark All as Unwatched`、`Mark All as Watching`，以及对单集卡片右键依次点击 `Mark as Finished`、`Mark as Unwatched`、`Mark as Watching`：确认每次点击后当前页所有目标卡片徽章均当场即时切换；
     3. 打开该文件夹第 `1` 集进入播放页，切到 `Playback Overlay -> Video Playlist` 选中尚未播放的第 `2` 集，通过底栏 `More` 菜单或快捷键 `1` / `2` / `3` 切换观看状态，再打开 `Command Panel -> Recent Videos` 对 `Never Played` 分组中的未播卡片执行同样操作：确认状态徽章均当场切换，未播剧集菜单与起播判定仍保持未播放表现。
2. **已播放视频防退步与筛选统计联动验证**：
   - 对已播放到中途（位于 `Last 7 Days` 分组、带进度条且显示 `Resume`）的视频执行 `Mark as Finished` 与 `Mark as Unwatched`：确认状态徽章即时更新，原有封面播放进度条、时间分组排位及 `Resume` 文案均保持不变；在 `Search` 或 `Excerpt` 打开 `Filter -> Watch Status` 查看计数与筛选结果，确认与最新标记状态一致。
