# 版本

main

# 关联设计

- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/workbench/Settings and Localization.md`

# 需求描述

统一应用在英文（`English`）界面下一级导航、设置分类及关联跳转入口的可数名词复数命名，使其与现有的 `Tasks`、`Settings`、`Shortcuts` 等集合入口保持一致。简体中文与繁体中文所有文案保持不变。本需求不涉及数据库结构变更。

## 1. 英文词条变更明细

将以下 5 处英文界面文案由单数统一调整为复数，并在切换应用语言时实时全局刷新：

| 界面区域与控件 | 调整前（English） | 调整后（English） | 简体中文 / 繁体中文（保持不变） |
| :--- | :--- | :--- | :--- |
| 主窗口左侧导航栏第四项（`L-01.1`），以及处于该模块一、二、三级页面时的主窗口顶栏标题（`L-01.2`、`L-04.5`） | `File` | `Files` | `文件` / `檔案` |
| `Library` 二级详情页 `Cover Summary` 操作栏跳转按钮（`L-04.3`），以及 `Library` 一级文件夹卡片、`Library` 二级视频卡片、`Recent -> Videos` 视频卡片、`Playback Overlay -> Playlist`（视频播放列表）视频卡片的右键菜单项（`C-04.1`） | `View in File` | `View in Files` | `在文件中查看` / `在檔案中檢視` |
| 未添加任何文件夹时，`Search`、`Recent`（`Videos` 与 `Excerpt Lists`）、`Library`、摘录一级总览页及 `Command Panel` 二级 `Recent Videos` / `Recent Excerpt Lists` 空状态引导按钮 | `Go to File` | `Go to Files` | `前往文件` / `前往檔案` |
| 主窗口左侧导航栏第五项（`L-01.1`），以及处于摘录一级总览页、二级摘录集详情页（含失效页）时的主窗口顶栏标题（`L-01.2`、`L-05.1`、`L-05.3`） | `Excerpt` | `Excerpts` | `摘录` / `摘錄` |
| 独立 `Settings` 窗口左侧分类导航栏第四项（`L-02.2`）及选中该分类时的设置窗口顶栏分类标题（`L-02.1`） | `Subtitle` | `Subtitles` | `字幕` / `字幕` |

## 2. 防退步与不改动边界

- **其余导航与分类名称保持现有正常表现**：主窗口左侧边栏的 `Search`、`Recent`、`Library`，顶栏右上角及面板标题 `Tasks`、`Settings`，以及 `Settings` 窗口左侧的 `General`、`Playback`、`Shortcuts`、`About` 均保持不变。
- **定语修饰词、单条对象文案与简介正文保持现有正常表现**：作定语或指代单条对象的英文文案（如 `File Info`、`File Name`、`File Size`、`Excerpt Lists`、`Recent Excerpt Lists`、`New Excerpt List`、`Edit Excerpt List`、`Delete Excerpt List`、`Save to Excerpt List`、`Go to Excerpt List`、`Subtitle Count`、`Subtitle Specifications`、`No Subtitle`、`All subtitle settings are already at default values.`）以及 `Settings -> About` 项目简介均保持不变。
- **交互、路由与存储零改动**：各导航项图标、键盘/手柄无障碍焦点遍历、前进后退历史、跨页跳转定位以及本地配置与封面存储目录均保持现有正常表现不变。

# 验收标准

1. 将应用语言切换为 `English`，观察主窗口左侧导航栏并依次点击进入各模块：确认左侧导航栏第四、五项分别显示 `Files` 与 `Excerpts`；在 `Files` 一、二、三级目录间下钻与返回时主窗口顶栏标题恒为 `Files`，在 `Excerpts` 一级总览与二级摘录集详情页间切换时主窗口顶栏标题恒为 `Excerpts`。
2. 在 `English` 语言下检查跨页跳转入口：
   - 在已入库文件夹的情况下，打开 `Library` 一级页右键文件夹卡片、进入二级详情页查看顶部操作栏与下方剧集卡片右键菜单，并在 `Recent -> Videos` 右键视频卡片，确认跳转项均显示 `View in Files` 且点击正常定位至 `Files` 对应层级；
   - 在清空或尚未添加任何根文件夹的状态下，查看 `Search`、`Recent`、`Library`、`Excerpts` 页的空状态引导按钮，确认按钮文案显示 `Go to Files` 且点击正常切至 `Files` 一级页。
3. 在 `English` 语言下打开 `Settings` 窗口并点击左侧第四个分类：确认左侧分类项与顶栏分类标题均显示复数 `Subtitles`（与上方紧邻的 `Shortcuts` 一致），且在设置窗口与主窗口同时打开时将语言切换为简体中文、繁体中文再切回 `English`，两处窗口文案均实时准确刷新、简繁中文保持不变。
