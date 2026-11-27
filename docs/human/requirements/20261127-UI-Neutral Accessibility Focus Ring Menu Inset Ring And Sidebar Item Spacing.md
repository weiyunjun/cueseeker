# 版本

`main`

# 关联设计

- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`

# 需求描述

统一收敛全应用键盘与手柄无障碍光圈的颜色可读性、内外圈位置形态以及双窗口左侧边栏的导航项间距，消除低对比度隐身、边栏相邻选中项覆盖与菜单悬停高亮越界重合问题。

## 1. 设计变量（Tokens）变更

1. **修改既有变量**：
   - `--color-focus-ring`：由跟随系统强调色的低透明度色值改为无彩色柔和中性色——Light `rgba(24,24,27,0.58)`，Dark `rgba(244,244,245,0.70)`。
   - `--focus-ring-offset`：由 `2px` 改为 `1px`（`--focus-ring-width` 保持 `2px` 不变，常规外圈单侧向外占 `3px`）。
2. **新增变量**：
   - `--color-player-focus-ring`：Light `rgba(255,255,255,0.78)`，Dark `rgba(255,255,255,0.78)`。
   - `--color-library-cover-action-focus-ring`：Light `rgba(255,255,255,0.86)`，Dark `rgba(255,255,255,0.86)`。
   - `--color-library-cover-action-focus-ring-backing`：Light `rgba(0,0,0,0.46)`，Dark `rgba(0,0,0,0.46)`。

## 2. 分场景无障碍光圈形态与配色规则

| 适用范围 | 光圈位置与几何尺寸 | 光圈配色与层级规则 |
| --- | --- | --- |
| **常规界面非菜单控件**（Workbench、Settings、全部模态弹窗、`Playback Overlay`、`Command Panel` 内的按钮、输入框、选择控件、分段开关、标签页、面包屑、表格子槽位、卡片整体、`Command Panel` 首页选项等） | **外圈光环**：距控件外边缘 `--focus-ring-offset`（`1px`）空白间隙，线宽 `--focus-ring-width`（`2px`），圆角同心外扩 | 使用 `--color-focus-ring`（随 Light / Dark 自动切换）；分段开关（`C-02.4`）当前无障碍选中分段层级置顶，不被相邻已选中分段背景遮挡 |
| **固定深色表面非菜单控件**（播放页顶栏、台词队列控制栏、底栏播控控件，以及 `Library` / `Excerpt` 二级详情页窄窗口下 `C-11.2 Cover Summary` `Backdrop Form` 的操作按钮） | **外圈光环**：距控件外边缘 `--focus-ring-offset`（`1px`）空白间隙，线宽 `--focus-ring-width`（`2px`），圆角同心外扩 | 固定使用 `--color-player-focus-ring`，不随系统 Light / Dark 模式变化（`Cover Summary` `Split Form` 按钮仍归属常规界面使用 `--color-focus-ring`） |
| **所有弹出菜单与二级菜单项**（`C-04.1` ~ `C-04.3`：含 Workbench 各页面菜单、Settings 下拉菜单、弹窗内菜单、`File Detail` 配对文件下拉菜单、播放页字幕/倍速/更多菜单与音轨二级菜单） | **内边距光圈**：紧贴菜单项圆角（`--radius-action-menu-item` / `--radius-select-menu-item`）内沿向内绘制 `--focus-ring-width`（`2px`），向外零扩张 | 常规菜单使用 `--color-focus-ring`，播放页菜单使用 `--color-player-focus-ring`；可用项被无障碍选中时保持同步呈现菜单原有的单一 `Select / Hover` 高亮底色并叠加内框，禁用项不亮底色仅显示内框 |
| **封面卡片右下角更多按钮**（`C-11.1` / `C-11.5`：含 `Recent`、`Library` 一/二级、`Excerpt` 一级、`Playback Video Playlist`、`Command Panel` 二级卡片右下角 `dots-three` 按钮） | **贴边双层防融边外圈**：紧贴按钮外沿（`0px` 间隙）绘制 `2px` 主光圈，紧贴主光圈外侧再附 `1px` 反差暗衬圈（总外扩 `3px`，内外两层不重叠） | 内层 `2px` 主光圈使用 `--color-library-cover-action-focus-ring`，外侧 `1px` 暗衬圈使用 `--color-library-cover-action-focus-ring-backing`，不随系统 Light / Dark 模式变化 |

## 3. 双窗口边栏间距调整

- `L-01.1 App Sidebar Layout`（主窗口左侧导航栏 5 个入口）与 `L-02.2 Settings Sidebar Layout`（独立设置窗口左侧分类栏 5 个分类）的导航项垂直间距，统一由 `0px` 调整为 `--spacing-1`（`4px`）。

## 4. 防退步与非改动边界

- **控件自身外观不变**：所有控件自身的边框、背景、圆角与尺寸保持既有规范不变（输入框聚焦自身内边框继续使用 `--color-border-focus` 系统强调色，危险按钮保持原有红色边框与文字，主按钮与边栏/分段已选项保持原有系统强调色填充）。
- **无障碍状态机与布局容器不变**：不改变任何界面的无障碍白名单、遍历顺序、视口自动滚动逻辑、菜单 `Select / Hover` 合并与指针分离规则；菜单项之间维持 `0px` 间距不变；不对任何页面或弹窗滚动容器额外添加防裁切内边距。

# 验收标准

1. **常规界面与系统强调色解耦（Light / Dark）**：切换系统外观（Light / Dark）与不同系统强调色（含蓝色、橙色、石墨灰），在 Workbench、Settings、模态弹窗、`Playback Overlay` 与 `Command Panel` 按 `Tab` 遍历控件——所有外圈光圈均呈现柔和无彩色中性色且清晰可辨；搜索框与普通输入框被无障碍选中时，内部保留系统强调色 `1px` 边框，外隔 `1px` 干净空白围绕 `2px` 中性外圈，直边与圆弧处无粘连或半遮挡现象；移至搜索框右侧 `×` 按钮时搜索框自动失焦去蓝边、`×` 按钮呈现 `1px` 间隙圆形外圈。
2. **双窗口边栏与紧凑控件组无重合**：展开主窗口左侧边栏与打开 `Settings` 窗口，相邻边栏项之间呈现 `4px` 间距；当无障碍光圈位于已选中项的紧邻上一项或下一项时，外圈光环与已选中标签背景完全分离不重合；在 `Settings` 分段开关、`Command Panel` 首页选项列表及顶栏/底栏 `4px` 按钮组中移动无障碍光圈，聚焦项光圈完整显示不被相邻项遮挡。
3. **全场景弹出菜单内边距光圈**：在 Workbench 卡片/表格菜单、`Settings` 下拉菜单、`File Detail` 配对文件菜单及播放页字幕/倍速/更多菜单中开启无障碍——可用项（含红色危险项）同步亮起菜单 `Select` 底色并在条目内沿显示 `2px` 中性内框，禁用菜单项无底色仅显示 `2px` 内框；保持无障碍开启并将鼠标移至紧邻的上一行或下一行悬停时，悬停底色跟随鼠标且与原焦点项的 `2px` 内框零越界重合。
4. **固定深色表面与封面卡片 `...` 按钮**：在系统 Light Mode 与 Dark Mode 下分别进入播放页及拉窄窗口查看 `Library` / `Excerpt` 二级详情页顶部大图模式 `Cover Summary`——播放页顶底栏、台词队列控制栏、播放页菜单及窄窗 `Cover Summary` 操作按钮的光圈均保持一致的固定亮白色不变；将无障碍移至纯黑夜景封面与纯白高光封面卡片右下角的 `...` 按钮上，两类极端封面上光圈轮廓均清晰醒目、不融边。
