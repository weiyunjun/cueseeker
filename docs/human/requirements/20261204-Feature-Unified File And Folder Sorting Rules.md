# 版本

main

# 关联设计

- `docs/human/design/data/Data.md`
- `docs/human/design/workbench/Library and File.md`
- `docs/human/design/workbench/Search and Filter.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`

# 需求描述

在不涉及数据库结构升级或降级（保持当前数据库版本不变）的前提下，统一全应用的文件与文件夹排序规则（所有名称比较均采用 macOS 原生自然排序）：

1. **同一视频配对的一组字幕排序（日常核心规则）**：
   - 第一顺位：去掉最后 1 级后缀名后，与“去掉最后 1 级后缀名的视频主名”完全一致的字幕排在最前；有多条时按 `ass > ssa > srt > vtt` 排列。
   - 其余字幕：**先去掉最后 1 级后缀名**，按剩余主文件名做自然排序（例如 `ep01.scjp.ass` 排在 `ep01.scjp copy.srt`、`ep01.scjp copy 2.srt`、`ep01.scjp copy 10.srt` 之前）；当剩余主文件名相同时（不区分大小写），同样按 `ass > ssa > srt > vtt` 排列，仍相同时沿用系统自然排序。

2. **主规则不变、仅规范特殊命名或平手边界的 3 类排序**：
   - **同一目录下的视频文件排序**：主规则为按视频名称做自然排序；比较前**先去掉最后 1 级后缀名**（使 `ep01.mkv` 排在 `ep01 copy.mp4` 之前；同目录下仅视频后缀不同的同名视频仍由既有视频与字幕匹配优先级筛选唯一视频）。
   - **扁平化文件夹默认排序（`Default Order`）**：主规则为直接按完整文件夹名称做自然排序（根目录自身直放视频时展示名称与 `File` 一级一致，子文件夹取自身名称）；**仅当文件夹名称相同时**依次按以下边界规则判定：
     1. 看在 `File` 一级界面（从上到下）最早被哪一行包含（含等于该根目录自身），越靠上排越前（先加父目录再加子目录仍按父目录位置算；先加子目录再加父目录，先加的子目录按自身靠前位置算，排在父目录下其余后带入的子目录之前）；
     2. 由 `File` 一级同一行带入时，看相对该行的层级高低，越浅排越前（如 `影视/Ave Mujica` 排在 `影视/Bang Dream!/Ave Mujica` 之前）；
     3. 同入口且同层级时，自底向上比较直接父文件夹排序（如 `A系列/Z合集/Season 1` 与 `B系列/A合集/Season 1` 先比 `Z合集` 与 `A合集`，后者在前），若直接父文件夹仍同名则继续逐层往上追溯，直至同层级祖先文件夹分出先后。
   - **`Library` 一级的 `Oldest Added` 与 `Latest Added`**：
     - 主规则：按文件夹首次入库时间排序（`Oldest Added` 从早到晚，`Latest Added` 从晚到早）。同一次添加或索引任务中新发现入库的所有文件夹记录完全一致的首次入库时间；事后向已添加目录新增子文件夹并执行索引时，新增子文件夹获得更晚的首次入库时间；仅修改已有文件夹内的文件重新索引或外层补加父目录均不改变原首次入库时间。
     - 同批平手边界规则：当首次入库时间完全一致时，`Oldest Added` 按上述扁平化文件夹默认排序确定从先到后的顺序；`Latest Added` 为 `Oldest Added` 整条序列的**严格整体倒序**（同批内部顺序同步反转，如 `Oldest Added` 同批内 `Ave Mujica` 在 `Bang Dream!` 之前，则 `Latest Added` 同批内 `Bang Dream!` 在 `Ave Mujica` 之前）。

3. **跨界面统一生效范围**：

| 排序维度 | 统一复用的界面与功能位置 |
| :--- | :--- |
| **扁平化文件夹排序** | `Library` 一级（`Default Order`、`Oldest Added`、`Latest Added`）；`Search` 与播放页 `Command Panel -> Search`（`Default Order` 第 1 层及按字数排序同字数兜底）；`Filter` 筛选弹窗 `Folder` 选项列表（`Search` 与 `Excerpt` 共用，名称口径同步统一）；工作台 `Recent -> Videos` 与播放页 `Command Panel -> Recent Videos` 的 `Never Played` 分组（及已播放分组播放时间完全相同时的兜底）；`File` 二级子文件夹列表；远程添加目录弹窗第二步文件夹列表。 |
| **同目录视频排序** | 单集 `Display Title` 序号生成；`Library` 二级剧集卡片墙与文件夹无自定义封面时的第 1 集封面来源；播放页连续播放下一集与视频来源 `Playback Overlay -> Playlist`；`File` 二级直属剧集与三级子文件夹剧集列表；`Search` 与 `Command Panel -> Search`（`Default Order` 第 2 层及字数排序兜底）；远程添加目录弹窗第二步文件列表。 |
| **同视频配对字幕排序** | 播放页字幕菜单（末尾固定 `Off`）与未指定默认字幕时的第 1 条回退（含视频代表字幕选取）；`File` 二/三级单集卡片内配对字幕列表；`File Info` 顶部配对文件下拉菜单（视频固定在最上，配对字幕在下）；`Search` 与 `Command Panel -> Search`（`Default Order` 第 3 层及字数排序兜底）。 |

4. **明确不改动边界（防退步）**：
   - 不升级或降级数据库版本，不改变现有数据表结构。
   - 不改动 `File` 一级 `All Folders` 按添加先后排列的规则，不改动 `Recent` 已播放分组按最近播放时间倒序的规则，不改动 `Excerpt` 一级/二级与目标摘录集菜单、字幕内部台词时间轴、`Collage`、`Task` 面板、`Export to Anki`、`Settings` 字体列表及视频音轨按文件物理轨道排列的既有行为。

# 验收标准

1. **配对字幕与同目录视频去后缀排序正确**：在同一文件夹放入视频 `ep01.mkv`、`ep01 copy.mp4` 及字幕 `ep01.scjp.ass`、`ep01.scjp.ssa`、`ep01.scjp.srt`、`ep01.scjp copy.srt`、`ep01.scjp copy 2.srt` 并完成索引后，`ep01.mkv` 排在第 1 集（`01`）、`ep01 copy.mp4` 为第 2 集（`02`）；在 `File` 单集卡片、`File Info` 配对下拉菜单、播放页字幕菜单与 `Search` 默认排序中，字幕顺序均为 `.scjp.ass -> .scjp.ssa -> .scjp.srt -> .scjp copy.srt -> .scjp copy 2.srt`。
2. **同名文件夹边界排序生效**：分别添加包含同名子文件夹的多个根目录（覆盖不同连接方式、先加父再加子、先加子再加父、同一根下不同深度同名目录及同深度不同父目录），在 `Library`（`Default Order`）、`Search`（`Default Order`）、`Filter` 弹窗 `Folder` 列表与 `Recent -> Videos` 的 `Never Played` 分组中，同名文件夹均严格按「`File` 一级首次包含顺位 -> 层级从浅到深 -> 自底向上比较父文件夹」一致排列。
3. **`Latest Added` 与 `Oldest Added` 无犬牙交错且严格互逆**：先后添加两个包含多个子文件夹的目录（如本地目录与远程目录），在 `Library` 切换 `Oldest Added` 与 `Latest Added` 时，两批目录边界分明、互不穿插，且 `Latest Added` 与 `Oldest Added` 的完整卡片顺序严格互为倒序；修改已入库老文件夹内某条字幕后重新索引，该文件夹在 `Latest Added / Oldest Added` 中的位置保持不变；在已添加根目录下新建子文件夹并索引后，新子文件夹在 `Latest Added` 中排在最前。
4. **跨界面一致性与防退步**：播放任一视频退出后刷新 `Recent -> Videos`，`Never Played` 分组内带数字与中文名称的文件夹仍与 `Library` 默认排序完全一致；远程主机顶层目录直放视频时在 `Library`、`Search` 与 `Filter` 中名称和顺序一致；既有已播放历史排序、`Excerpt` 排序与数据库版本保持不变。
