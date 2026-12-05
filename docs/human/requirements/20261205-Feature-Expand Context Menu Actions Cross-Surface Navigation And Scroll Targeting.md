# 版本

`main`

# 关联设计

- `docs/human/design/workbench/Library and File.md`
- `docs/human/design/playback/Command Panel.md`
- `docs/human/design/playback/Playback Core.md`
- `docs/human/design/playback/Playback Edge Cases.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/Icon Registry.md`
- `docs/human/design/ui/Toast Usage Registry.md`

# 需求描述

统一并补齐工作台（`Recent`、`Library`、`File`、`Excerpt`）、播放浮层（`Playback Overlay -> Playlist`）与命令面板（`Command Panel -> Recent`）各卡片菜单、二级详情页顶部按钮栏及 `...` 菜单的操作项与分组横线：按「被动操作在上、主动操作在下、破坏性移除操作单独置底，分组间以菜单横线隔开」统一排布；打通全入口统一的 `Play` / `Resume` 展示与播放、跨页面视口置顶定位、详情查看（`Get Info`）与本地定位（`Open Folder`）；并将摘录集相关英文简写 `List` / `list` 统一规范为 `Excerpt List` / `excerpt list`。本次变更全部复用现有视觉与尺寸 Token 及既有图标，不涉及数据库结构变更。

## 1. 全页面菜单结构、分组横线与顶部按钮栏清单

菜单横线统一复用既有 `Menu Divider` 样式（表格右键菜单同款分隔线；键盘方向键导航自动跳过横线）；破坏性操作（`Remove Folder`、`Delete Excerpt List`）统一使用 `Destructive Menu Item` 红色警告样式。各入口调整后的完整顺序如下（`──` 表示一条菜单横线分隔）：

| 所属入口 | 触发控件 | 调整后完整操作顺序（自左向右 / 自上而下） | 边界说明 |
| --- | --- | --- | --- |
| 工作台 `Recent -> Videos` | 视频卡片右键 / `...` 菜单 | `Play` / `Resume` → `Open Folder` → `View in File` → `Get Info` **──** `Edit Cover` → `Mark as Finished` → `Mark as Unwatched` → `Mark as Watching` | 仅工作台包含 `View in File` |
| `Command Panel -> Recent -> Videos` | 视频卡片右键 / `...` 菜单 | `Play` / `Resume` → `Open Folder` → `Get Info` **──** `Edit Cover` → `Mark as Finished` → `Mark as Unwatched` → `Mark as Watching` | 不含 `View in File` |
| `Playback Overlay -> Playlist` | 视频卡片右键 / `...` 菜单 | `Play` / `Resume` → `Open Folder` → `Get Info` **──** `Edit Cover` → `Mark as Finished` → `Mark as Unwatched` → `Mark as Watching` | 与命令面板 `Recent -> Videos` 完全一致 |
| 工作台 `Library` 一级 | 文件夹卡片右键 / `...` 菜单 | `Play` / `Resume` → `Open Folder` → `View in File` → `Get Info` **──** `Edit Cover` → `Mark All as Finished` → `Mark All as Unwatched` → `Mark All as Watching` | `Play` / `Resume` 及 `View in File` 与 `Library` 二级保持一致 |
| 工作台 `Library` 二级顶部 `Cover Summary` | 主次按钮栏 | `Resume` / `Play` → `Open Folder` → `...` | 原 `View in File` 次按钮替换为 `Open Folder`，维持三按钮布局与最小宽度约束不变 |
| 工作台 `Library` 二级顶部 `Cover Summary` | `...` 菜单 | `View in File` → `Get Info` **──** `Edit Cover` → `Mark All as Finished` → `Mark All as Unwatched` → `Mark All as Watching` | 移除原菜单内的 `Open Folder`，在 `Get Info` 下方加横线 |
| 工作台 `Library` 二级 | 单集视频卡片右键 / `...` 菜单 | `Play` / `Resume` → `Open Folder` → `View in File` → `Get Info` **──** `Edit Cover` → `Mark as Finished` → `Mark as Unwatched` → `Mark as Watching` | 与工作台 `Recent -> Videos` 完全一致 |
| 工作台 `Recent -> Excerpt Lists` | 摘录集卡片右键 / `...` 菜单 | `Play` / `Resume` → `View in Excerpt` **──** `Edit Excerpt List` **──** `Delete Excerpt List`（红色） | 仅工作台 `Recent` 包含 `View in Excerpt`；无可用台词时首项置灰禁用显示 `Play` |
| `Command Panel -> Recent -> Excerpt Lists` & 工作台 `Excerpt` 一级 | 摘录集卡片右键 / `...` 菜单 | `Play` / `Resume` **──** `Edit Excerpt List` **──** `Delete Excerpt List`（红色） | 不含 `View in Excerpt`；无可用台词时首项置灰禁用显示 `Play` |
| 工作台 `Excerpt List` 二级顶部 `Cover Summary` | `...` 菜单 | `Edit Excerpt List` **──** `Delete Excerpt List`（红色） | 左侧主按钮已有 `Resume` / `Play`，菜单内两项之间以横线隔开 |
| 工作台 `File` 一级（根目录含直属入库视频） | 根目录卡片右键 / 右侧 `...` 菜单 | `Open Folder` → `View in Library` → `Get Info` **──** `Index Folder` → `Rename Folder` **──** `Remove Folder`（红色） | 根目录自身直属包含已配对入库视频（即在 `Library` 存在对应二级页，无论是否同时含子文件夹）时显示 `View in Library` |
| 工作台 `File` 一级（根目录无直属入库视频） | 根目录卡片右键 / 右侧 `...` 菜单 | `Open Folder` → `Get Info` **──** `Index Folder` → `Rename Folder` **──** `Remove Folder`（红色） | 仅子文件夹入库或为空的根目录不显示 `View in Library` |
| 工作台 `File` 二级（子文件夹卡片） | 子文件夹卡片右键 / 右侧 `...` 菜单 | `Open Folder` → `View in Library` → `Get Info` **──** `Rename Folder` | 被动查看项与主动改名项以横线隔开 |
| 工作台 `File` 二级直属单集 & 三级单集 | 视频行 / 字幕行右键与右侧 `...` 菜单 | `Play` / `Resume` → `Open Folder` → `View in Library` → `Get Info` **──** `Rename Files` | 二级直属单集与三级单集菜单完全一致 |

## 2. 全入口统一的 `Play` / `Resume` 判定与播放规则

1. **文件夹级 `Play` / `Resume`（`Library` 一级卡片菜单、`Library` 二级顶部主按钮）**：
   - **判定规则**：当该文件夹下当前仍在媒体库中的视频有任意一集产生过最近播放记录（即出现在 `Recent -> Videos` 的已播放时间分组中）时显示 **`Resume`**，点击打开该文件夹最近播放的那一集；否则（从未点开播放过，或唯一播放过的视频从磁盘删除并重新 `Index` 移出媒体库，含后续放回原路径恢复单集进度但不恢复最近播放顺位的情形；仅右键手动标记观看状态不产生最近播放记录）显示 **`Play`**，点击打开该文件夹第 1 集。
   - 在 `Library` 一级尚未进入过该文件夹二级详情页时直接点击菜单中的 `Play` / `Resume`，同样正常加载该文件夹完整剧集播放列表并开始播放。
2. **视频单集级 `Play` / `Resume`（工作台/命令面板 `Recent -> Videos`、`Library` 二级单集卡片、`Playback Overlay -> Playlist`、`File` 二级直属与三级视频行/字幕行）**：
   - **统一判定规则**：与文件夹级同源——当该单集视频仍在媒体库中且产生过最近播放记录时显示 **`Resume`**（含同一单集在 `File` 页面下的视频行与全部配对字幕行）；从未点开播放过（如 `Recent -> Videos` 底部的 `Never Played` 分组，或删除后重新 `Index`）时显示 **`Play`**。
   - **播放行为**：
     - 视频卡片与 `File` 视频行点击 `Play` / `Resume`：构建同文件夹剧集播放列表以支持上一集/下一集、按现行续播规则恢复播放位置（片尾播满时从 `00:00` 重播）、加载默认音轨与默认字幕、更新 `Library` / `Recent` 观看记录（在 `File` 播放后返回 `File` 页面，该单集菜单首项实时切换为 `Resume`；在命令面板或播放浮层触发时收起当前面板/浮层并切入播放）。
     - `File` 字幕行点击 `Play` / `Resume`：除**当次播放会话直接载入所点击的该条字幕（不持久化修改默认字幕）**外，其余续播位置、同文件夹剧集播放列表、默认音轨、观看记录与返回路径均与同单集视频行完全一致。
     - 暂存快照态下所点击的视频或字幕已移出媒体库时，进入与现有失效媒体播放一致的缺失提示态（黑屏并展示顶部错误横幅 `This item is no longer in the library`）。
3. **摘录集级 `Play` / `Resume`（工作台/命令面板 `Recent -> Excerpt Lists`、工作台 `Excerpt` 一级卡片）**：
   - 与 `Excerpt List` 二级顶部主按钮完全一致：当摘录集内无可用台词（`0` 条台词或关联字幕均已离开媒体库）时，首项显示置灰禁用态的 **`Play`**；当存在可用台词且命中有效最近播放记录时显示 **`Resume`**（续播最近台词），否则显示可点击的 **`Play`**（从首条可用台词起播）。

## 3. 跨页面跳转、视口置顶定位、`Get Info`、`Open Folder` 与失效拦截

1. **跨页面跳转与滚动视口置顶定位**：
   - **文件夹级**：`Library` 一级卡片与二级 `...` 菜单点击 `View in File` 跳转至对应的 `File` 二级页（根目录）或 `File` 三级页（子文件夹）；`File` 一级（含直属入库视频的根目录）与二级子文件夹点击 `View in Library` 跳转至对应的 `Library` 二级文件夹详情页顶部，均计入顶栏历史栈。
   - **单集定位至 `File`**（工作台 `Recent -> Videos`、`Library` 二级视频卡片 `View in File`）：进入所属 `File` 二级或三级页并计入历史栈，自动滚动使目标单集文件分组卡片（`Episode File Group`）顶部对齐下方滚动视口顶部（无前置子文件夹的首项停在滚动起点以保留顶部 `4px` 焦点光圈余量；位于子文件夹列表下方或中后段时对齐卡片上沿；靠近末尾不足一屏时自动贴底夹紧）。单次定位完成后立即清除待定位状态。
   - **单集定位至 `Library`**（`File` 二级直属与三级视频行/字幕行 `View in Library`）：按目标视频所在网格行及其邻域预热封面后进入所属 `Library` 二级页并计入历史栈，使目标视频（字幕行取其配对视频）所在网格行置于下部单集滚动视口顶部（第 1 行停在滚动起点保留顶部 `4px` 焦点光圈余量，后续行对齐该行卡片上沿，靠近末尾自动贴底夹紧），落位后立即清除单次目标状态。
   - **摘录集定位至 `Excerpt`**（工作台 `Recent -> Excerpt Lists` 点击 `View in Excerpt`）：跳转至对应的 `Excerpt` 二级摘录集详情页并计入历史栈。
2. **`Get Info` 数据口径与浮层叠加**：
   - 视频卡片及 `File` 视频行点击 `Get Info` 弹出 `File Info` 并默认选中该视频；`File` 字幕行默认选中该字幕。
   - `Library` 一级卡片与二级 `...` 菜单点击 `Get Info` 弹出 `Folder Info`：若该文件夹本身为 `File` 一级已添加根目录，按根目录汇总口径统计（汇总其下含入库视频的全部子文件夹数 `Subfolder Count` 及全部入库视频与字幕总数）；若为子文件夹，按单层口径统计（`Subfolder Count` 为 `0`，统计直属视频与字幕数）。
   - 从 `Playback Overlay -> Playlist` 或 `Command Panel -> Recent -> Videos` 点击 `Get Info` 时，在当前浮层/面板上方直接弹出 `File Info`（不关闭底层浮层/面板，同步收敛底层无障碍焦点光圈；关闭 `File Info` 后恢复至原浮层/面板）。
3. **`Open Folder` 本地定位与远程拦截**：
   - 文件夹级在 `Finder` 中打开该本地文件夹，文件级在 `Finder` 中打开父文件夹并选中该视频或字幕文件；远程协议路径（`WebDAV` / `SMB` / `FTP` / `NFS`）统一拦截并在右下角弹出 `3s` 警告 Toast（`Only local folders can be opened`）。
4. **后台任务运行态与暂存快照失效拦截**：
   - 后台索引、移除或重命名任务运行期间，`Play` / `Resume`（摘录集无可用台词除外）、`Open Folder`、`Get Info`、`View in File`、`View in Library`、`View in Excerpt` 均保持正常可用。
   - 暂存旧快照下目标对象已被移出媒体库或删除时，点击跨页跳转不切页，在右下角弹出 `3s` 警告 Toast（图标 `warning`，无句末句号）：

| 触发动作与失效条件 | English | 简体中文 | 繁體中文 |
| --- | --- | --- | --- |
| 文件夹 `View in File` / `View in Library`（目标文件夹已不在媒体库） | `Folder Not in Library` | `文件夹不在媒体库中` | `資料夾不在媒體庫中` |
| 视频 `View in File` / `View in Library`（目标视频已不在媒体库） | `Video Not in Library` | `视频不在媒体库中` | `影片不在媒體庫中` |
| 字幕行 `View in Library`（目标字幕已不在媒体库） | `Subtitle Not in Library` | `字幕不在媒体库中` | `字幕不在媒體庫中` |
| 摘录集 `View in Excerpt`（目标摘录集已被删除） | `Excerpt List Not in Library` | `摘录集不在媒体库中` | `摘錄集不在媒體庫中` |

## 4. 图标复用与多语言文案更新

1. **严格复用既有图标（禁止新增未注册图标）**：
   - `Play` 与 `Resume`：统一使用既有 `play`（`Fill` 实心三角形字重）
   - `Open Folder`（按钮与菜单项）与 `View in File`：统一使用既有 `folder`（`Regular`，与左侧边栏 `File` 图标一致）
   - `View in Library`：使用既有 `squares-four`（`Regular`，与左侧边栏 `Library` 图标一致）
   - `View in Excerpt`：使用既有 `bookmark-simple`（`Regular`，与左侧边栏 `Excerpt` 图标一致）
   - `Get Info`：使用既有 `info`（`Regular`）
2. **新增跨页菜单项三语文案**：

| 菜单项 | English | 简体中文 | 繁體中文 |
| --- | --- | --- | --- |
| `View in Library` | `View in Library` | `在媒体库中查看` | `在媒體庫中檢視` |
| `View in Excerpt` | `View in Excerpt` | `在摘录中查看` | `在摘錄中檢視` |

3. **摘录集英文文案统一规范为 `Excerpt List` / `excerpt list`**（简繁中文对应词条原本已为 `摘录集` / `摘錄集`，保持不变）：

| 使用位置 | 修改前（English） | 修改后（English） |
| --- | --- | --- |
| 新建按钮、二级菜单末尾新建项、新建弹窗标题 | `New List` | `New Excerpt List` |
| 编辑菜单项、编辑弹窗标题 | `Edit List` | `Edit Excerpt List` |
| 删除菜单项（红色）、删除确认弹窗标题 | `Delete List` | `Delete Excerpt List` |
| 删除摘录集确认弹窗正文 | `The list “%@” and its excerpts will be deleted. The original cues will not be deleted.` | `The excerpt list “%@” and its excerpts will be deleted. The original cues will not be deleted.` |
| `Excerpt` 一级状态栏数量统计（单数 / 复数） | `1 list` / `%d lists` | `1 excerpt list` / `%d excerpt lists` |
| 摘录集缺失空状态提示 | `This list is no longer in the library.` | `This excerpt list is no longer in the library.` |
| 从摘录集移除单条台词确认弹窗正文 | `This cue will be removed from this list. The original cue will not be deleted.` | `This cue will be removed from this excerpt list. The original cue will not be deleted.` |
| 新建 / 编辑摘录集弹窗字段标题 | `List Name` | `Excerpt List Name` |
| 新建 / 编辑摘录集弹窗输入框占位提示 | `Enter a list name` | `Enter an excerpt list name` |
| 新建 / 编辑摘录集弹窗空名称校验报错 | `Enter a list name.` | `Enter an excerpt list name.` |
| 新建 / 编辑摘录集弹窗名称超长校验报错 | `List name must be 30 characters or fewer.` | `Excerpt list name must be 30 characters or fewer.` |
| 新建 / 编辑摘录集弹窗名称重复校验报错 | `A list with this name already exists.` | `An excerpt list with this name already exists.` |

## 5. 防退步边界

1. `Search` 结果行菜单、`Excerpt` 二级表格行菜单及播放页字幕表菜单本身结构保持不变（仅保存到/移动到/复制到摘录集二级菜单底部的新建项英文文案随上表更新为 `New Excerpt List`）。
2. `Library` 二级顶部 `Cover Summary` 的宽窄双形态切换阈值（`Split Form` / `Backdrop Form`）、间距与卡片高度保持不变。
3. 无障碍键盘焦点在各卡片、`File` 列表行、`Cover Summary` 按钮及弹出菜单（自动跳过菜单横线与禁用项）间的遍历、展开与关闭回焦行为保持不变。

# 验收标准

1. **全页面菜单顺序、分组横线、图标与红色警告项核对**：
   - 在英 / 简 / 繁三语及 Light / Dark 模式下逐一核对第 1 节表格中的全部 14 处入口：
     - 所有 `Open Folder`（按钮及菜单项）与 `View in File` 图标均与左侧边栏 `File` 图标（`folder`）一致；所有 `Play` 与 `Resume` 菜单项均为实心三角形播放图标；各处菜单分组横线位置与第 1 节表格完全一致，上下方向键遍历菜单时自动跳过横线。
     - `Delete Excerpt List`（在工作台 `Recent -> Excerpt Lists`、命令面板 `Recent -> Excerpt Lists`、工作台 `Excerpt` 一级及 `Excerpt List` 二级 `...` 菜单中）与 `File` 一级的 `Remove Folder` 均呈红色警告样式，且上方均有独立横线分隔。
2. **`Play` / `Resume` 判定联动与 `File` 临时字幕播放**：
   - 新入库从未播放的文件夹及视频：在 `Library` 一级菜单、`Library` 二级顶部主按钮与单集菜单、`Recent -> Videos`（`Never Played` 分组）、`File` 二级/三级视频行与字幕行菜单中均显示 `Play`；从任意入口（含直接在 `Library` 一级未打开过二级页的文件夹菜单点击 `Play`，或从 `File` 点击）播放其中 1 集后，该文件夹与该单集（含 `File` 中该单集的视频行与全部配对字幕行、`Playback Overlay -> Playlist` 对应卡片）均变为 `Resume`，同文件夹其余未播单集仍为 `Play`；将该唯一播放过的视频从磁盘移除并重新 `Index` 后，文件夹恢复显示 `Play`。
   - 在 `File` 页面点击非默认字幕行的 `Play` / `Resume`，当次播放载入该条字幕且不持久化为默认字幕。
   - 对空摘录集（`0` 条台词）或无可用台词的摘录集打开菜单（`Excerpt` 一级、工作台及命令面板 `Recent -> Excerpt Lists`），确认首项 `Play` 置灰不可点；添加可用台词后首项变为可点击的 `Play`，播放任意一条摘录后在三处摘录集菜单及二级顶部均变为 `Resume`。
3. **摘录集英文文案全量核对**：
   - 切换为英文，检查 `Excerpt` 一级状态栏（`1 excerpt list` / `N excerpt lists`）、右上角与空状态按钮及添加到摘录集二级菜单末尾项（`New Excerpt List`）、新建与编辑弹窗标题（`New Excerpt List` / `Edit Excerpt List`）及内部名称字段与占位/三条名称校验报错、删除菜单项与删除确认弹窗标题及正文（`Delete Excerpt List` / `The excerpt list “%@”...`）、移除单条摘录确认正文及摘录集缺失空状态文案均已更新到位；简繁中文保持原有文案不变。
4. **跨页视口置顶定位、`Get Info` 与远程/失效拦截防退步**：
   - 验证 `View in File`、`View in Library`、`View in Excerpt` 跨页跳转及首项/中段/末尾置顶（或贴底）滚动、根文件夹与子文件夹 `Get Info` 统计口径、播放浮层/命令面板上方叠开 `File Info` 按 `Esc` 仅关弹窗、远程路径 `Open Folder` 拦截 Toast 与失效跨页跳转 Toast 均正常无退步。
