# 版本

main

# 关联设计

- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Text Selection Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- 底层状态机对标参考：`shadcn/ui`（`Base UI` `NumberField` 与 `Field` 原语）——① 数字输入框内部统一维护编辑草稿与受控数值状态机，用户直接键入当拍保护正在编辑的草稿，外部受控数值发生真实变化或输入框失焦提交时立即规整并同步显示文本；② 表单字段组件统一内聚校验状态与错误提示槽位，消除业务页面与弹窗外围重复维护的派生焦点状态。产品视觉与交互表现严格以本仓库设计文档为准。

# 需求描述

对标 `shadcn/ui`（`Base UI` `NumberField` 与 `Field` 原语），在保持已验收的双窗口只读文字选区（`S-01 ~ S-19`）与可编辑输入框保焦/失焦及输入法候选态隔离（`S-20 ~ S-21`、`F-01 ~ F-27`）全部 48 项规则零退步的前提下，收敛数字框草稿钳制逻辑、统一表单校验报错槽位并清扫设置页与全部模态对话框外围的派生焦点状态（禁止硬编码与私自特殊实现）：

1. **数字输入框（`C-01.4 Number Field`）整数草稿钳制与跨处同步内聚**：
   - 将 `Settings -> Play`（`Auto Switch Gap`：`0 ~ 10000 ms`）与 `Settings -> Subtitle`（`Size`、`Letter Spacing`、`Line Spacing`、`Margin X`、`Margin Y`、`Outline Width`、`Background Opacity`、`Blur`、`Shadow Opacity`、`Shadow Offset`）的数字范围约束与编辑草稿状态机统一收口至标准数字输入框组件内部，移除页面外置草稿与重复数字框包装。
   - **输入、钳制与失焦规整**：仅允许输入 `0-9` 阿拉伯数字，输入或粘贴遇到换行符或 `.` 时在首个位置截断（输入法未上屏候选文本期间保持隔离，不提前过滤或截断）；超出上限时立即钳制为上限值并实时生效；处于有效范围内时实时更新对应设置值，同时保留正在键入的前导零草稿不打断连续输入；输入框失焦或所在视图卸载时，若内容为空则恢复原值，若低于下限则钳制为下限值，并自动剥离多余前导零；按下 `Return` 回车键保持聚焦且不换行、不全选、不触发确认（`F-27 = 否`）。
   - **外部改值与恢复默认即时同步**：编辑态草稿隔离仅屏蔽键入当拍自身的回写回声；无论数字框处于未聚焦态还是保持聚焦期间，一旦外部真实修改了对应数值（如在播放页点击台词队列栏间隔步进按钮调整间隔毫秒数，或在默认数值项中输入低于下限的非法草稿如 `0` 后点击 `Settings -> Subtitle` 底部的 `Restore Defaults` 恢复默认值），框内显示文本均立即同步为最新数值（触发 `Restore Defaults` 仅解除 `Settings` 窗口内的输入框焦点，不影响主窗口输入焦点，`F-22 = 否`）。

2. **颜色预设面板十六进制输入框（`C-02.3 Color Well`）焦点状态收敛**：
   - 移除 `Settings -> Subtitle` 颜色预设面板内十六进制输入框外围重复的派生焦点状态同步，直接依托统一单行输入底座管理聚焦、点击预设色块生效并取消输入框焦点且保持面板展开（`F-06 = 是`）、点击面板内空白内边距取消输入框焦点收口草稿且保持面板展开（`F-07 = 是`）、以及收起面板时的色值提交（满 `6` 位即时生效，失焦或收起面板时 `3` 位保持生效、`4~5` 位取前 `3` 位生效、`0~2` 位恢复原值，回车保持聚焦无动作）。

3. **表单校验报错槽位统一与设置页/全弹窗派生焦点状态清扫**：
   - **校验报错预留行高统一**：模态对话框内的校验输入框下方（间距 `4px`，左边缘与框内文本对齐）恒定预留 `1` 行红色报错文本高度，确保报错出现或消失时对话框高度零跳动（`Excerpt List Editor` 的 `Name` 与 `Description`、`Rename` 的 `New Name`、`Export to Anki` 的 `File Name` 与带右侧选文件夹按钮的 `Location` 均各自恒定预留 `1` 行；`WebDAV Folder`、`SMB Folder`、`FTP Folder` 仅在最下方 `Password` 下预留 `1` 行，`NFS Folder` 在 `Address` 下预留 `1` 行）；`Settings -> Shortcuts` 中的快捷键框平时预留 `0` 行报错高度，仅在存在冲突提示时动态展开行高，冲突解除后收回。
   - **外围派生焦点清扫与校验报错自动聚焦统一**：清扫 `Settings` 各分类页及 `Rename`、`Excerpt List Editor`、`WebDAV Folder`、`SMB Folder`、`FTP Folder`、`NFS Folder`、`Export to Anki` 全部模态对话框外围手写的派生焦点同步状态；统一在点击模态对话框确认按钮且校验未通过时，按表单顺序自动聚焦至首个出错的可编辑输入框（`Rename` 聚焦 `New Name`，`Excerpt List Editor` 依次聚焦 `Name` 或 `Description`，远程文件夹连接第一步本地地址或端口格式校验未通过时对应聚焦 `Address` 或 `Port`，`Export to Anki` 依次聚焦 `File Name` 或 `Location`；已开始实时重算校验期间用户正常打字不再重复跨框抢夺焦点），自动聚焦时同步清除同窗口已有的只读文字选区（`S-02 = 是`）。

# 验收标准

1. **数字输入框钳制、规整与跨处实时同步验证（`C-01.4`、`L-02`）**：在 `Settings -> Play` 与 `Settings -> Subtitle` 各数字输入框中：① 输入字母、符号或粘贴带小数点/换行文本（如 `12.5`、`30\n40`）能按规则过滤并在首个 `.` 或换行处截断，中文输入法未上屏拼音期间不吞字、不乱跳光标；② 输入超过上限的数字立即钳制为上限并实时更新设置；输入前导零（如 `007`）编辑期间不打断输入，点击框外失焦后自动规整为 `7`；删空内容或输入低于下限的数字（如在 `Size` 框输入 `0`）后失焦或切换分类，自动恢复原值或钳制为下限值（`1`），按回车键保持聚焦且无动作；③ 在 `Settings -> Play` 点击聚焦 `Auto Switch Gap` 数字框后，切去主窗口播放页点击台词队列栏间隔 `-` / `+` 步进按钮，设置窗口数字框内的数值实时跟随更新；在 `Settings -> Subtitle` 修改任意其他项（如勾选 `Bold`）后，于保持默认值的 `Size`（`48`）框内输入 `0` 或删空，再点击底部 `Restore Defaults`，`Size` 框立即恢复显示 `48` 且主窗口已聚焦输入框不受影响。
2. **颜色面板十六进制输入框交互验证（`C-02.3`）**：在 `Settings -> Subtitle` 打开任一颜色预设面板并聚焦 `#` 十六进制输入框，输入 `6` 位色值即时生效；输入 `3` 位、`4~5` 位或 `1~2` 位草稿后，分别测试点击面板内预设色块、点击面板内空白内边距、按 `Esc` 收起面板及点击面板外收起面板，输入框失焦与色值提交/恢复表现均符合规范。
3. **表单校验报错槽位与报错自动聚焦验证（`UI Design Rules.md` §1.3、`L-02.4`、`L-06.2 ~ L-06.5`）**：① 分别打开 `Rename`、`Excerpt List Editor`、`WebDAV / SMB / FTP / NFS Folder`、`Export to Anki` 对话框触发校验报错与消除报错，弹窗整体高度全程零跳动，`Export to Anki` 底部 `Location` 行右侧文件夹图标对齐与交互正常；② 点击各弹窗主确认按钮触发本地校验失败时，输入焦点准确落入首个出错输入框（含 `SMB` / `FTP` 地址合法但端口填 `70000` 时点击 `Connect` 自动聚焦 `Port` 框，地址非法时自动聚焦 `Address` 框；`Excerpt List Editor` 中 `Name` 为空时用户在 `Description` 框内打字不再被中途抢回 `Name` 框）；③ 在 `Settings -> Shortcuts` 录入冲突快捷键时动态展开红色冲突提示行，恢复默认或改为无冲突键后行高收回。
4. **48 项文字选区与输入框焦点规则防退步验证**：复查双窗口只读文字选区（含弹窗校验报错自动聚焦清除同窗只读选区 `S-02`）、双窗口可编辑输入框切窗保焦保选（含远程文件夹 `Password` 框 `S-20 / F-20`）、同窗口保焦/失焦边界及键盘/手柄无障碍 `Tab` 遍历焦点联动，确认全部既有行为零退步。