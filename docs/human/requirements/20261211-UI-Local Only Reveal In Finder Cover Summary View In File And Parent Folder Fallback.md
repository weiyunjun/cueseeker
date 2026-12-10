# 版本

`main`

# 关联设计

- `docs/human/design/workbench/Library and File.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Text Selection Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/Icon Registry.md`
- `docs/human/design/ui/Toast Usage Registry.md`

# 需求描述

将全应用菜单中的 `Reveal in Finder` 收敛为仅在本地项目的菜单中显示，把 `Library` 二级详情页顶部 `Cover Summary` 的次按钮改回 `View in File` 并同步移除右侧 `...` 菜单中的 `View in File`，为本地项目在访达中定位补齐“目标缺失时打开父文件夹、父文件夹也失效时弹出右下角轻提示”的三级容错规则，并彻底移除原有的远程限制轻提示。

## 1. 各处菜单 `Reveal in Finder` 显隐与 `Library` 二级 `Cover Summary` 调整

| 界面位置 | 触发入口 | 本地项目（本地文件夹 / 视频 / 字幕） | 远程项目（WebDAV / SMB / FTP / NFS） |
| --- | --- | --- | --- |
| 工作台 `Library` 一级 | 文件夹卡片右键 / 右下角 `...` 菜单 | `Play` / `Resume`、`Reveal in Finder`、`View in File`、`Get Info` ── `Edit Cover`、`Mark All as Finished`、`Mark All as Unwatched`、`Mark All as Watching` | **隐藏 `Reveal in Finder`**，其余顺序与分隔线不变 |
| 工作台 `Library` 二级顶部 `Cover Summary`（`C-11.2`、`L-04.3`） | 底部按钮行 | `Resume` / `Play`、**`View in File`**（图标维持文件夹图标）、`...` | 与本地一致，显示 **`View in File`** |
| 工作台 `Library` 二级顶部 `Cover Summary`（`C-11.2`、`L-04.3`） | 右侧 `...` 菜单 | **去掉 `View in File`**，依次为：`Get Info` ── `Edit Cover`、`Mark All as Finished`、`Mark All as Unwatched`、`Mark All as Watching` | 与本地一致 |
| 工作台 `Recent -> Videos`、`Library` 二级剧集网格 | 视频卡片右键 / 右下角 `...` 菜单 | `Play` / `Resume`、`Reveal in Finder`、`View in File`、`Get Info` ── `Edit Cover`、`Mark as Finished`、`Mark as Unwatched`、`Mark as Watching` | **隐藏 `Reveal in Finder`**，其余顺序与分隔线不变 |
| `Playback Overlay -> Playlist`（视频列表）、`Command Panel -> Recent Videos` | 视频卡片右键 / 右下角 `...` 菜单 | `Play` / `Resume`、`Reveal in Finder`、`Get Info` ── `Edit Cover`、`Mark as Finished`、`Mark as Unwatched`、`Mark as Watching` | **隐藏 `Reveal in Finder`**，其余顺序与分隔线不变 |
| 工作台 `File` 一级 | 根文件夹卡片右键 / 右侧 `...` 菜单 | `Reveal in Finder`、`View in Library`（仅自身直属含已配对入库视频时显示）、`Get Info` ── `Index Folder`、`Rename Folder` ── `Remove Folder` | **隐藏 `Reveal in Finder`**（顶部直接从 `View in Library` 或 `Get Info` 开始，无前导分隔线） |
| 工作台 `File` 二级 | 子文件夹卡片右键 / 右侧 `...` 菜单 | `Reveal in Finder`、`View in Library`、`Get Info` ── `Rename Folder` | **隐藏 `Reveal in Finder`**（顶部从 `View in Library` 开始） |
| 工作台 `File` 二级直属与三级 | 单集卡片内视频行 / 字幕行右键 / 右侧 `...` 菜单 | `Play` / `Resume`、`Reveal in Finder`、`View in Library`、`Get Info` ── `Rename Files` | **隐藏 `Reveal in Finder`**，其余顺序与分隔线不变 |
| 工作台 `Search` | 表格行右键 / 行尾 `...` 菜单 | `Play`、`Reveal in Finder`、`Save to Excerpt List` ── 复制操作组 | **隐藏 `Reveal in Finder`**，其余顺序与分隔线不变 |
| 工作台 `Excerpt` 二级详情页 | 表格行右键 / 行尾 `...` 菜单 | `Play`、`Reveal in Finder` ── 复制操作组 ── 移动/复制组 ── `Remove Cue`；**所有本地行（含“文件夹不在媒体库中”与“字幕文件缺失”等失效行）均保留且允许点击 `Reveal in Finder`，不再置灰禁用** | **隐藏 `Reveal in Finder`**，其余顺序与分隔线不变 |

- 点击 `Library` 二级顶部 `Cover Summary` 底部按钮行的 `View in File` 时，与 `Library` 一级文件夹卡片菜单中的 `View in File` 行为完全一致：跳转至对应的 `File` 二级页（根目录）或 `File` 三级页（子文件夹）并计入顶栏导航历史栈；若该文件夹已不在媒体库中，拦截跳转并在右下角弹出既有的 `Folder Not in Library`（`文件夹不在媒体库中` / `資料夾不在媒體庫中`）轻提示。

## 2. 本地项目在访达中定位的三级磁盘有效性判断

适用于全应用所有触发访达定位的本地入口（第 1 节全部本地项目的 `Reveal in Finder` 菜单项，以及 `Library` 二级顶部 `Cover Summary` 第 2 行的本地文件夹路径文字左键点击）：

| 点击瞬间的本地磁盘状态 | 系统访达与应用界面表现 |
| --- | --- |
| **1. 目标文件夹或文件本身存在** | 在访达中打开其上一级父文件夹，并高亮选中该目标文件夹或文件（维持现有正常表现） |
| **2. 目标文件夹或文件本身已不存在，但其上一级父文件夹仍存在且为有效目录**（不含整个外接移动存储卷顶层根目录已断开拔出后残留的系统挂载根） | 直接在访达中打开该上一级父文件夹本身（不选中任何子项），不弹轻提示 |
| **3. 上一级父文件夹也已不存在或不可访问**（含目标本身即为已断开拔出的外接移动存储卷顶层根目录） | 拦截操作、不调起访达，在主窗口右下角弹出下节规定的文件夹未找到警告轻提示 |

## 3. 轻提示三语文案增删规范（`C-09.1 Toast`）

1. **新增父文件夹失效拦截轻提示**：
   - 出现位置：主窗口右下角（`Bottom Right`）
   - 图标：`warning`
   - 持续时间：`3 秒`
   - 三语文案（末尾无句号）：

| English | 简体中文 | 繁體中文 |
| --- | --- | --- |
| `Folder Not Found` | `找不到文件夹` | `找不到資料夾` |

2. **移除旧远程限制轻提示**：
   - 彻底删除 `Only local items can be revealed in Finder` / `仅本地项目支持在访达中显示` / `僅本機項目支援在 Finder 中顯示` 轻提示文案及其触发分支。

## 4. 防退步边界

- `Library` 二级顶部 `Cover Summary` 第 2 行的路径文字表现保持不变：本地文件夹路径在指针悬停时显示同色下划线与手型指针、支持无障碍遍历触发，远程文件夹路径维持不可点击的纯静态可选文本；底部按钮行无障碍遍历顺序更新为 `Resume` / `Play` → `View in File` → `More`；
- 后台索引、移除或添加任务运行期间，各处 `Reveal in Finder`、`View in File`、`View in Library`、`Get Info` 等查看与定位操作继续保持可用；
- 弹出菜单在增减 `Reveal in Finder` 或 `View in File` 后，上下方向键与手柄导航、菜单边界避让及分组分隔线跳过规则保持不变。

# 验收标准

1. **本地与远程项目的 `Reveal in Finder` 菜单显隐核对**：
   - 分别准备已入库的本地文件夹与远程文件夹（如 WebDAV 或 SMB），依次在 `Library` 一级文件夹卡片、`Library` 二级视频卡片、工作台 `Recent -> Videos`、播放页 `Playback Overlay -> Playlist`（视频列表）与 `Command Panel -> Recent Videos`、`File` 一至三级卡片与视频/字幕行、`Search` 表格行、`Excerpt` 二级表格行上右键（或点 `...`）：确认本地项目均显示 `Reveal in Finder`（简：`在访达中显示` / 繁：`在 Finder 中顯示`），远程项目菜单中均不出现该项且无多余顶部分隔线；在 `Excerpt` 二级表格中，对标记为 `?` 的本地失效摘录行打开菜单，确认 `Reveal in Finder` 正常可点而非置灰。
2. **`Library` 二级 `Cover Summary` 的 `View in File` 按钮与 `...` 菜单核对**：
   - 分别进入本地文件夹与远程文件夹的 `Library` 二级详情页：确认顶部 `Cover Summary` 底部按钮行第 2 个按钮均为 `View in File` / `在文件中查看` / `在檔案中檢視`，点击后准确跳转至对应的 `File` 二级或三级目录页并支持顶栏后退返回；点开右侧 `...` 按钮，确认菜单首项为 `Get Info`（不再重复出现 `View in File`），下方分隔线与其余操作项正常。
3. **访达定位三级判断与三语轻提示核对**：
   - **目标存在**：对磁盘上正常的本地文件夹、视频或字幕点击 `Reveal in Finder`，或在 `Library` 二级顶部左键点击本地文件夹路径文字，确认访达正常打开父目录并选中对应目标；
   - **仅目标失效、父文件夹仍在**：在访达中临时移走或重命名某个已入库的本地单集文件（或子文件夹）但保留其上一级父文件夹，回到应用对该项点击 `Reveal in Finder`（或在 `Library` 二级点击该子文件夹顶部路径文字），确认访达直接打开其上一级父文件夹窗口且不报错；
   - **父文件夹一并失效**：将该上一级外层父文件夹一并移走/重命名（或推出已入库的外接移动磁盘），再点击上述项目的 `Reveal in Finder` 或 `Library` 二级顶部本地路径文字，切换英 / 简 / 繁三种语言逐一验证：确认不调起访达，且右下角均弹出持续 `3 秒`、带警告图标的 `Folder Not Found` / `找不到文件夹` / `找不到資料夾` 轻提示；全应用不再出现旧的 `Only local items can be revealed in Finder` 提示。
