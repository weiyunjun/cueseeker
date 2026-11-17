# 版本

main

# 关联设计

- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/Tooltip Usage Registry.md`

# 需求描述

1. **弹层、菜单与对话框关闭解除遮挡后立即恢复当前层控件的 `Tooltip` 响应（禁止硬编码与私自特殊实现）**：
   - 全应用各界面层（`Workbench`、视频播放页、`Playback Overlay`、`Command Panel`、主窗口对话框及独立 `Settings` 窗口）在打开弹出菜单、上层浮层或对话框期间屏蔽下层 `Tooltip`；当菜单、上层浮层或对话框关闭使所在界面层恢复为最上层可交互界面后，该层内所有带 `Tooltip` 的控件（含顶栏与导航图标按钮、播放控制按钮、输入框清空按钮、批量选择操作按钮、对话框内图标按钮、禁用态原因提示及截断文本提示）均须立即恢复正常的悬停计时与免等待时间窗切换能力，不得残留遮挡期间的屏蔽状态。
   - 保持既有静止指针 `Hover` 抑制、点击/滚轮/按键打断隐藏、鼠标按住与选词期间屏蔽、以及失焦暴露窗口响应规则不变。

# 验收标准

1. **`Workbench` 开关菜单或对话框后**：在 `Workbench` 打开并关闭任意右键菜单、下拉菜单或对话框（如 `Filter`、`Task Panel`、`Export to Anki`）后，悬停顶栏边栏切换、后退、前进、任务、设置按钮，以及搜索框清空按钮、批量选择栏操作按钮与禁用态按钮满 `1s` 均正常显示对应 `Tooltip`。
2. **播放页、`Playback Overlay` 与 `Command Panel` 开关弹层或菜单后**：在视频播放页打开并关闭字幕/倍速/更多菜单、`Playback Overlay`、`Command Panel` 或 `Task Panel` 后（控制栏自动隐藏前），悬停播放页顶栏与底栏各按钮均正常显示 `Tooltip`；在 `Playback Overlay` 开关 `Command Panel`、右键菜单或 `Task Panel` 后悬停顶栏按钮，以及在 `Command Panel` 二级页开关右键菜单后悬停左上角返回按钮，满 `1s` 均正常显示 `Tooltip`。
3. **对话框内部与独立 `Settings` 窗口开关菜单或确认弹窗后**：在 `Export to Anki`、`Task Panel`、`File Info` 等对话框内开关下拉菜单、右键菜单或二级弹窗后悬停对话框内各图标按钮，以及在 `Settings` 窗口开关语言/字体下拉菜单或恢复默认确认弹窗后悬停设置顶栏后退/前进及页内按钮，满 `1s` 均正常显示 `Tooltip`。