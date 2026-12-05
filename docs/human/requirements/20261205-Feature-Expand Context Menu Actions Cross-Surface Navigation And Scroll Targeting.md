# 版本

`main`

# 关联设计

- `docs/human/design/workbench/Library and File.md`
- `docs/human/design/playback/Command Panel.md`
- `docs/human/design/playback/Playback Core.md`
- `docs/human/design/playback/Playback Edge Cases.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/Icon Registry.md`
- `docs/human/design/ui/Toast Usage Registry.md`

# 需求描述

补齐工作台（`Recent`、`Library`、`File`）、播放浮层（`Playback Overlay -> Playlist`）与命令面板（`Command Panel -> Recent`）各卡片右键菜单、`...` 更多菜单及 `Library` 二级详情页顶部按钮栏的操作项，支持跨页面定位（跳转至目标单集并尽量置于滚动视口顶部）、详情查看（`Get Info`）、本地文件夹/文件定位（`Open Folder`）以及从 `File` 页面直接播放视频与指定字幕（`Play`）。本次变更全部复用现有视觉与尺寸 Token，不涉及数据库结构变更。

## 1. 各页面菜单项与按钮栏调整清单

各入口的按钮栏及弹出菜单自上而下完整顺序定义如下（粗体为本次新增或位置调整项）：

| 所属入口 | 触发控件 | 调整后完整操作顺序（自左向右 / 自上而下） | 边界说明 |
| --- | --- | --- | --- |
| 工作台 `Recent -> Videos` | 视频卡片右键菜单 | `Open Folder` → **`View in File`** → **`Get Info`** → `Edit Cover` | 仅工作台包含 `View in File` |
| `Command Panel -> Recent -> Videos` | 视频卡片右键菜单 | `Open Folder` → **`Get Info`** → `Edit Cover` | 不含 `View in File` |
| `Playback Overlay -> Playlist` | 视频卡片右键菜单 | `Open Folder` → **`Get Info`** → `Edit Cover` | 与命令面板 `Recent -> Videos` 菜单一致，不含 `View in File` |
| 工作台 `Recent -> Excerpt Lists` | 摘录集卡片右键菜单 | **`View in Excerpt`** → `Edit` → `Export to Anki` → `Delete` | `Command Panel -> Recent -> Excerpt Lists` 与工作台 `Excerpt` 一级保持原样不变 |
| 工作台 `Library` 一级 | 文件夹卡片右键菜单 | `Open Folder` → **`View in File`** → **`Get Info`** → `Edit Cover` | `View in File` 行为与 `Library` 二级一致 |
| 工作台 `Library` 二级顶部 `Cover Summary` | 主次按钮栏 | `Resume` / `Play` → **`Open Folder`** → `...` | 原 `View in File` 次按钮替换为 `Open Folder`，维持三按钮布局与最小宽度约束不变 |
| 工作台 `Library` 二级顶部 `Cover Summary` | `...` 菜单 | **`View in File`** → **`Get Info`** → `Edit Cover` | 移除原菜单内的 `Open Folder` |
| 工作台 `Library` 二级 | 单集视频卡片右键菜单 | `Open Folder` → **`View in File`** → **`Get Info`** → `Edit Cover` | 功能与工作台 `Recent -> Videos` 完全一致 |
| 工作台 `File` 一级（根目录含直属入库视频） | 根目录卡片右键 / 右侧 `...` 菜单 | `Index` → **`Open Folder`** → **`View in Library`** → `Get Info` → `Rename Folder` → `Remove` | 根目录自身直属包含已配对入库视频（即在 `Library` 存在对应二级页，无论是否同时含子文件夹）时显示 `View in Library` |
| 工作台 `File` 一级（根目录无直属入库视频） | 根目录卡片右键 / 右侧 `...` 菜单 | `Index` → **`Open Folder`** → `Get Info` → `Rename Folder` → `Remove` | 仅子文件夹入库或为空的根目录在 `Library` 无对应单层页面，不显示 `View in Library` |
| 工作台 `File` 二级（子文件夹卡片） | 子文件夹卡片右键 / 右侧 `...` 菜单 | **`Open Folder`** → **`View in Library`** → `Get Info` → `Rename Folder` | 子文件夹列表仅展示含入库视频的子文件夹，固定包含 `View in Library` |
| 工作台 `File` 二级直属单集 & 三级单集 | 视频行 / 字幕行右键与右侧 `...` 菜单 | **`Play`** → **`Open Folder`** → **`View in Library`** → `Get Info` → `Rename Files` | 二级直属单集与三级单集菜单完全一致 |

## 2. 跨页面跳转与滚动视口置顶定位

1. **文件夹级跨页跳转**：
   - **`View in File`**（`Library` 一级卡片右键、`Library` 二级顶部 `...` 菜单）：若该文件夹本身为 `File` 一级已添加根目录，跳转至其 `File` 二级页；若为子文件夹，跳转至其所属根目录下的 `File` 三级页，并计入顶栏前进/后退历史栈。
   - **`View in Library`**（`File` 一级含直属入库视频的根目录、`File` 二级子文件夹）：跳转至对应的 `Library` 二级文件夹详情页（页面位于初始顶部），并计入顶栏历史栈。
2. **单集定位至 `File`（工作台 `Recent -> Videos`、`Library` 二级视频卡片 `View in File`）**：
   - 跳转至目标视频所在的 `File` 二级页（根目录直属单集）或 `File` 三级页（子文件夹单集），计入顶栏历史栈。
   - **视口置顶规则**：加载完成后自动滚动，使目标视频所属的单集文件分组卡片（`Episode File Group`）顶部对齐下方内容滚动视口顶部（若为无前置子文件夹的首个单集，停在滚动起点以保留顶部 `4px` 焦点光圈余量；若位于子文件夹列表下方或靠后位置，则滚动至该单集分组卡片上沿对齐视口上沿；若靠近列表末尾导致剩余高度不足一屏，则自动贴底展示）。单次定位完成后立即清除待定位状态，后续手动滚动、窗口缩放或历史前进/后退不再重复拉回。
3. **单集定位至 `Library`（`File` 二级直属与三级视频行 / 字幕行 `View in Library`）**：
   - 跳转至所属文件夹的 `Library` 二级详情页（从字幕行触发时定位其配对视频卡片），计入顶栏历史栈。
   - **视口置顶与封面预热**：切页展示前按目标视频所在网格行及其可视邻域预热封面，避免先显示首屏再跳动；进入页面时使目标视频卡片所在网格行置于下部单集滚动视口顶部（第 1 行停在滚动起点保留顶部 `4px` 焦点光圈余量；后续行对齐该行卡片上沿；靠近底部受最大滚动距离限制时自动贴底展示）。单次定位消费后不影响后续常规滚动与窗口列数过渡锚点。
4. **摘录集定位至 `Excerpt`（工作台 `Recent -> Excerpt Lists` 右键 `View in Excerpt`）**：
   - 跳转至对应的 `Excerpt` 二级摘录集详情页，并计入顶栏历史栈。

## 3. `Play`、`Get Info`、`Open Folder` 与失效 / 任务运行态规则

1. **从 `File` 触发 `Play`（视频行与字幕行）**：
   - **视频行 `Play`**：处理逻辑与从 `Library` 二级及 `Recent -> Videos` 点击播放完全一致——构建同文件夹完整剧集播放列表以支持上一集/下一集、恢复上次观看进度、加载默认音轨与默认字幕、同步更新 `Library` / `Recent` 观看记录，退出播放时返回发起播放的 `File` 页面。
   - **字幕行 `Play`**：除**当次播放会话直接载入所点击的该条字幕**外，其余逻辑（续播进度、同文件夹剧集播放列表、默认音轨、观看记录及返回路径）与视频行 `Play` 完全一致；**该选择不持久化为默认字幕**（切集后再切回或后续从 `Library` / `Recent` 重新打开该视频时，仍按原默认字幕规则加载）。
   - **失效兜底**：若 `File` 页面处于暂存快照态且所点击的视频或字幕已移出媒体库，进入与现有失效媒体播放一致的缺失提示态（黑屏并展示顶部错误横幅 `This item is no longer in the library`）。
2. **各入口 `Get Info` 数据口径与浮层层级**：
   - **视频与字幕**：视频卡片及 `File` 视频行点击 `Get Info` 弹出 `File Info` 详情弹窗并默认选中当前视频；`File` 字幕行保持默认选中当前字幕不变。
   - **文件夹（`Library` 一级卡片、`Library` 二级 `...` 菜单）**：弹出 `Folder Info` 详情弹窗。当该文件夹本身为 `File` 一级已添加根目录时，按 `File` 一级根目录口径汇总（`Subfolder Count` 统计其下含入库视频的全部子文件夹数量，`Video Count` 与 `Subtitle Count` 汇总该根目录下全部入库视频与字幕总数）；当该文件夹为子文件夹时，按子文件夹单层口径统计（`Subfolder Count` 为 `0`，统计直属视频与字幕数量），与从 `File` 对应层级触发的 `Folder Info` 数值完全一致。
   - **播放页浮层与命令面板之上弹出**：从 `Playback Overlay -> Playlist` 或 `Command Panel -> Recent -> Videos` 点击 `Get Info` 时，在当前浮层/面板上方直接弹出 `File Info` 详情弹窗，不关闭底下的播放浮层或命令面板，并收敛底下浮层的无障碍焦点光圈；按 `Esc` 或点击关闭按钮仅关闭 `File Info` 弹窗并将交互焦点恢复至下方的播放浮层或命令面板。
3. **`Open Folder` 本地定位与远程拦截**：
   - **文件夹级**（`Library` 一级菜单、`Library` 二级顶部 `Open Folder` 按钮、`File` 一级与二级菜单）：本地路径在 `Finder` 中打开该文件夹；远程协议路径（`WebDAV` / `SMB` / `FTP` / `NFS`）拦截并在右下角弹出 `3s` 警告 Toast（`Only local folders can be opened`）。
   - **文件级**（`File` 二级直属与三级视频行/字幕行菜单，同现有视频卡片 `Open Folder`）：本地路径在 `Finder` 中打开父文件夹并选中对应视频或字幕文件；远程协议路径同样拦截并弹出上述警告 Toast。
4. **后台任务运行态与暂存快照失效拦截**：
   - 后台索引、移除或重命名任务运行期间，`Play`、`Open Folder`、`Get Info`、`View in File`、`View in Library`、`View in Excerpt` 均保持正常可点击（仅 `Index`、`Rename`、`Remove`、`Edit Cover` 等写操作沿用既有禁用/拦截规则）。
   - 当页面因打开菜单或弹窗暂存旧快照，而目标对象已被后台任务移出媒体库或删除时，点击跨页跳转不切换页面，统一在右下角弹出 `3s` 警告 Toast（图标 `warning`，无句末句号）：

| 触发动作与失效条件 | English | 简体中文 | 繁體中文 |
| --- | --- | --- | --- |
| 文件夹 `View in File` / `View in Library`（目标文件夹已不在媒体库） | `Folder Not in Library` | `文件夹不在媒体库中` | `資料夾不在媒體庫中` |
| 视频 `View in File` / `View in Library`（目标视频已不在媒体库） | `Video Not in Library` | `视频不在媒体库中` | `影片不在媒體庫中` |
| 字幕行 `View in Library`（目标字幕已不在媒体库） | `Subtitle Not in Library` | `字幕不在媒体库中` | `字幕不在媒體庫中` |
| 摘录集 `View in Excerpt`（目标摘录集已被删除） | `Excerpt List Not in Library` | `摘录集不在媒体库中` | `摘錄集不在媒體庫中` |

## 4. 菜单图标与新增多语言文案

1. **图标规格**（菜单行左侧图标 `16px`，`Library` 二级顶部 `Open Folder` 次按钮图标同现有次按钮规范）：
   - `Play`：`play`（`Fill` 实心字重，与其余列表播放菜单项统一）
   - `Open Folder`：`folder-open`（`Regular`）
   - `View in File`：`folders`（`Regular`）
   - `View in Library`：`squares-four`（`Regular`）
   - `View in Excerpt`：`bookmark-simple`（`Regular`）
   - `Get Info`：`info`（`Regular`）
2. **新增菜单项三语文案**（`Play`、`Open Folder`、`View in File`、`Get Info`、`Folder Not in Library`、`Only local folders can be opened` 均复用现有三语词条）：

| 菜单项 | English | 简体中文 | 繁體中文 |
| --- | --- | --- | --- |
| `View in Library` | `View in Library` | `在媒体库中查看` | `在媒體庫中檢視` |
| `View in Excerpt` | `View in Excerpt` | `在摘录中查看` | `在摘錄中檢視` |

## 5. 防退步边界

1. 工作台 `Excerpt` 一级卡片右键菜单、`Command Panel -> Recent -> Excerpt Lists` 右键菜单、`Search` 结果行菜单及播放页字幕表菜单保持不变。
2. `Library` 二级顶部 `Cover Summary` 的宽窄双形态切换阈值（`Split Form` / `Backdrop Form`）、间距与卡片高度保持不变。
3. 无障碍键盘焦点在各网格卡片、`File` 列表行、`Cover Summary` 按钮及弹出菜单间的遍历、展开与关闭回焦行为保持不变。

# 验收标准

1. **各页面菜单顺序、三语文案与顶部按钮栏核对**：
   - 在英 / 简 / 繁三语及 Light / Dark 模式下，依次检查：
     - 工作台 `Recent -> Videos` 与 `Library` 二级单集卡片右键菜单均为 `Open Folder`、`View in File`、`Get Info`、`Edit Cover`；`Command Panel -> Recent -> Videos` 与 `Playback Overlay -> Playlist` 视频卡片右键菜单均为 `Open Folder`、`Get Info`、`Edit Cover`（不含 `View in File`）。
     - 工作台 `Recent -> Excerpt Lists` 右键菜单最上方新增 `View in Excerpt` / `在摘录中查看` / `在摘錄中檢視`；`Command Panel -> Recent -> Excerpt Lists` 与 `Excerpt` 一级右键菜单无此项。
     - `Library` 一级卡片右键菜单为 `Open Folder`、`View in File`、`Get Info`、`Edit Cover`；`Library` 二级顶部按钮栏为 `Resume`/`Play` + `Open Folder` + `...`，展开 `...` 菜单为 `View in File`、`Get Info`、`Edit Cover`，缩窄窗口至最小宽度确认按钮栏无溢出或裁切。
     - `File` 一级：对「含根目录直属视频（无论是否同时含子文件夹）」的根目录展开菜单确认含 `Open Folder` 与 `View in Library`；对「仅子文件夹含视频或为空」的根目录展开菜单确认含 `Open Folder` 但不含 `View in Library`。`File` 二级子文件夹菜单为 `Open Folder`、`View in Library`、`Get Info`、`Rename Folder`；`File` 二级直属单集与三级单集（视频行、字幕行）菜单均为 `Play`（实心播放图标）、`Open Folder`、`View in Library`、`Get Info`、`Rename Files`。
2. **跨页跳转与滚动视口置顶定位**：
   - 从工作台 `Recent -> Videos` 及 `Library` 二级分别对列表首项、中段（含 `File` 二级上方存在多个子文件夹的场景）与末尾单集点击 `View in File`：确认准确进入对应 `File` 二级或三级页，目标单集分组卡片置于滚动视口顶部（末尾单集自然贴底），手动上下滚动或点击顶栏后退/前进表现正常。
   - 从 `File` 二级直属单集与三级单集分别对第 1 行、中后段行与末尾行的视频行及配对字幕行点击 `View in Library`：确认准确进入对应 `Library` 二级页且无首屏闪烁跳动，目标视频所在行置于下部单集视口顶部（末尾行自然贴底）。
   - 从 `Library` 一级卡片点击 `View in File`、从 `File` 一级（含直属视频根目录）/ 二级子文件夹点击 `View in Library`、从工作台 `Recent -> Excerpt Lists` 点击 `View in Excerpt`：确认分别准确跳转至对应目标页并支持顶栏后退返回。
3. **`File` 直接播放（含字幕不持久化）、`Get Info` 口径与远程 / 失效拦截**：
   - 在 `File` 页面对含多条配对字幕的单集：先点击非默认字幕行的 `Play`，确认进入播放页并载入所点击的该条字幕，续播进度、默认音轨、上下集播放列表及 `Recent` 记录更新均与从 `Library` 播放一致；退出播放确认回到原 `File` 页面，再从 `Library`（或点击该单集视频行 `Play`）重新打开同一视频，确认仍加载原默认字幕（上次手动点播的字幕未持久化）。
   - 在 `Library` 一级与二级分别对「本身是 `File` 一级根目录（且含子文件夹）」与「子文件夹」触发 `Get Info`，确认前者 `Subfolder Count` 及视频/字幕总数按根目录汇总口径统计（与 `File` 一级该根目录 `Get Info` 一致），后者 `Subfolder Count` 为 `0`（与 `File` 二级该子文件夹 `Get Info` 一致）。
   - 在播放页分别打开 `Command Panel -> Recent -> Videos` 与 `Playback Overlay -> Playlist`，右键视频卡片点击 `Get Info`，确认 `File Info` 弹窗叠在当前面板/浮层上方打开、底层无残留焦点光圈，切换顶部配对文件下拉正常，按 `Esc` 仅关闭 `File Info` 且原面板/浮层保持打开。
   - 对本地与远程文件夹/单集分别点击新增的 `Open Folder`，确认本地在 `Finder` 打开文件夹或选中对应视频/字幕文件，远程拦截并弹出 `Only local folders can be opened` 警告 Toast；模拟暂存菜单下目标文件夹/视频/字幕/摘录集已移出媒体库或删除后点击跨页跳转，确认不切页并弹出对应三语警告 Toast。
