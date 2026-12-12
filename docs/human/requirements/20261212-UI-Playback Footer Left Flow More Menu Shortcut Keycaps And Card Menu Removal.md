# 版本

`main`

# 关联设计

- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Text Selection Rules.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Playback.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/playback/Controller.md`
- `docs/human/design/workbench/Settings and Localization.md`

# 需求描述

重构并扩展 `Playback Overlay`（`Current`、台词 `Playlist`、视频 `Playlist`、`Collage`）与 `Command Panel`（一级界面、`Search Results`、`Recent Videos`、`Recent Excerpt Lists`）共 `8` 个界面的底栏排版、窄窗整行右对齐折行与二级界面左边距对齐；新增底栏 `More` 弹出菜单与菜单项右侧快捷键键帽样式，支持菜单打开期间切换 `Show Cue Group` 与切换应用语言的原地实时更新；移除播放侧 `3` 个媒体卡片网格界面卡片自身的 `...` 按钮与右键菜单；在 `Settings -> Shortcuts` 中补齐 `9` 项默认快捷键，支持底栏 `More` 与 `Save to Excerpt List` 快捷键互切、`More` 子项全态快捷键响应及文本选区 `⌘ + C` 复制优先级。本次变更不涉及数据库结构升级或降级。

## 1. `8` 个界面的底栏左右排版、窄窗折行、边距对齐、空状态与卡片联动

1. **左右分居排版、窄窗整行右对齐折行与外边距对齐（`L-08.3`、`L-09.2`）**：
   - **外层左右边距**：`Command Panel` 的 `3` 个二级界面（`Search Results`、`Recent Videos`、`Recent Excerpt Lists`）底栏**左边距设为 `--spacing-8`（`32px`），使左侧状态文字与上方内容区域最左侧文字严格左对齐，右边距维持 `--spacing-5`（`20px`）不变**；`Command Panel` 一级界面（左右均 `--spacing-5`）与 `Playback Overlay` 全部 `4` 个界面（左右维持现状，跟随各自上方内容区域边界对齐）的外层边距保持不变。
   - **完整宽度单行排版**：当单行可用宽度足以容纳「左侧状态文字 + 最小间距 `--spacing-3` + 全部键位提示按钮」时，**状态文字在左侧左对齐，键位提示按钮组在右侧右对齐**（`Command Panel` 一级界面无状态文字，键位提示按钮组直接靠右对齐）。
   - **宽度不足整行右对齐折行**：当单行可用宽度不足时，不拆分为左右双列，改为**按整行折行**：**第一排**左侧保留状态文字（左对齐），右侧在第一排剩余可用宽度内按从左到右顺序尽数放入可容纳的前几个键位提示按钮并**靠右对齐**（极端窄度下第一排连第 `1` 个按钮也无法容纳时，第一排仅保留左侧状态文字）；**第二排（及继续缩窄时的后续排）**占满底栏完整可用宽度，按顺序放置超出的右侧键位提示按钮且每排均**靠右对齐**。底栏高度随排数自动增高，所有文字与按钮均完整展示不省略。
2. **`4` 类 `8` 个界面的底栏内容、右侧按钮顺序、空状态及卡片菜单收敛规则**：

| 分类 | 所在界面 | 左侧状态文字 | 有可选中内容时的右侧按钮顺序（从左到右） | 空状态 / 无可选中条目时的底栏表现 | 界面专属联动规则 |
| --- | --- | --- | --- | --- | --- |
| **第 1 类** | `Playback Overlay -> Current`<br>`Playback Overlay -> Playlist`（台词播放列表）<br>`Command Panel -> Search Results` | `xx cues`（`Search Results` 维持 `xx results`） | `Play ↩` → `Save to Excerpt List` → `More` | `Playback Overlay` 两页展示整页空状态时**不显示底栏及底栏顶部分割线**；<br>`Search Results` 为 `0` 条结果（或搜索加载中尚无已加载结果）时，底栏**仅显示左侧状态文字（如 `0 results`；未产出计数时留空），隐藏全部键位提示按钮且不响应动作快捷键** | `Save to Excerpt List`（`保存到摘录集` / `儲存到摘錄集`）文案及选择目标摘录集功能与工作台表格菜单保持一致；`More` 三语文案为 `More` / `更多` / `更多` |
| **第 2 类** | `Playback Overlay -> Playlist`（视频播放列表）<br>`Command Panel -> Recent Videos`<br>`Command Panel -> Recent Excerpt Lists` | `xx videos`（或 `xx excerpt lists`） | `Play ↩` / `Resume ↩` → `More` | 视频 `Playlist` 在文件夹内视频全部移出媒体库后展示整页空状态时，**不显示底栏及底栏顶部分割线**；<br>`Command Panel` 两页为 `0` 条记录（含无文件夹引导空状态）时，底栏**仅显示左侧 `0 videos` / `0 excerpt lists`，隐藏全部键位提示按钮且不响应动作快捷键** | **移除这 `3` 个界面中封面卡片右下角的 `...` 按钮并禁用卡片右键菜单**（无障碍遍历卡片网格时每张卡片仅选中卡片整体，随后进入底栏按钮）；<br>底栏首按钮文案随当前选中卡片状态在 `Play`（`播放`）与 `Resume`（`继续播放` / `繼續播放`）间实时切换，判定规则与工作台右键菜单一致（选中 `0` 条有效台词的摘录集时显示 `Play ↩`，触发时维持弹出 `No Available Cues` 轻提示） |
| **第 3 类** | `Playback Overlay -> Collage` | `xx / 100 cues selected` | `Select ↩` → `Copy Collage` → `Export Collage` | 当前字幕不在媒体库中展示整页空状态时，维持**不显示底栏及底栏顶部分割线**（字幕有效但已选 `0` 条时属正常编辑态，照常完整展示底栏） | — |
| **第 4 类** | `Command Panel` 一级界面 | 无 | `Close Esc` → `Open ↩`（选中 `Paste Current Cue` 时为 `Paste ↩`） | 始终存在固定选项，底栏常驻显示 | 按钮顺序、靠右对齐与切换逻辑维持不变 |

## 2. 底栏 `More` 弹出菜单结构、打开态实时联动与菜单项快捷键样式

1. **各界面 `More` 弹出菜单项定义**（以底栏 `More` 按钮为挂靠锚点展开下拉菜单，打开期间 `More` 按钮呈 `Open` 态；各项左侧图标与三语文案均与工作台对应表格/卡片菜单同名项一致）：

| 所属界面 | `More` 菜单项从上到下顺序与分割线 | 动态显隐与执行边界 |
| --- | --- | --- |
| **第 1 类（台词 `3` 页）** | 1. `Reveal in Finder`<br>── 菜单分割横线 ──<br>2. `Copy Cue Text`<br>3. `Copy Cue Group Text`<br>4. `Copy Deep Link` | - **`Reveal in Finder`**：仅当前选中台词所属字幕为本地路径时显示（连同其下方的菜单分割横线一并显示）；远程路径隐藏该项及该条横线。触发时定位该本地字幕文件，遵循既有三级磁盘有效性容错规则。<br>- **`Copy Cue Group Text`**：`Playback Overlay -> Current` **固定不显示**；台词 `Playlist` 与 `Command Panel -> Search Results` 仅在设置开启 `Show Cue Group` 时显示，关闭时隐藏。触发时按源顺序复制当前选中条目的完整台词组文本并弹出既有的复制台词组轻提示。 |
| **第 2 类视频（视频 `Playlist`、`Recent Videos`）** | 1. `Reveal in Finder`<br>2. `Get Info`<br>── 菜单分割横线 ──<br>3. `Edit Cover`<br>4. `Mark as Finished`<br>5. `Mark as Unwatched`<br>6. `Mark as Watching` | 在原视频封面卡片菜单基础上去掉顶部的 `Play / Resume`，针对当前选中视频卡片执行对应操作；远程视频隐藏 `Reveal in Finder`，其余与原卡片菜单完全一致。 |
| **第 2 类摘录集（`Recent Excerpt Lists`）** | 1. `Edit Excerpt List`<br>── 菜单分割横线 ──<br>2. `Delete Excerpt List`（危险操作红色样式） | 在原命令面板摘录集卡片菜单基础上去掉顶部的 `Play / Resume` 及首条横线，针对当前选中摘录集卡片执行编辑或弹出删除二次确认弹窗；**`Delete Excerpt List` 不设快捷键**。 |

2. **底栏菜单打开期间切换 `Show Cue Group` 与切换应用语言的原地实时更新**：
   - **切换 `Show Cue Group` 开关**：在台词 `Playlist` 或 `Command Panel -> Search Results` 打开底栏 `More` 菜单期间，当用户在独立 `Settings -> Search` 窗口开启或关闭 `Show Cue Group` 时，**已打开的 `More` 菜单保持打开不关闭，原地插入或移除 `Copy Cue Group Text`，并同步更新菜单高度与底边挂靠位置**；若切换前菜单内选中（高亮或无障碍聚焦）的是 `Copy Cue Group Text`，关闭开关移除该项后**取消选中（无任何项高亮）**；若切换前选中的是其它菜单项（如 `Reveal in Finder`、`Copy Cue Text`、`Copy Deep Link`），增删行后**继续保持该项选中**；若切换前未选中任何项，仍保持无选中。已打开的 `Save to Excerpt List` 菜单同样保持打开不关闭。
   - **切换应用语言**：在 `Playback Overlay` 或 `Command Panel` 打开底栏 `More` 菜单或 `Save to Excerpt List` 菜单期间，当用户在独立 `Settings -> Language` 窗口切换应用语言时，**已打开的菜单保持打开，菜单内全部文案、菜单宽高以及挂靠在对应底栏按钮上的弹出位置均实时跟随对应按钮新语言排版后的最新位置同步更新**（菜单内已选中的项保持选中）。
3. **弹出菜单项右侧快捷键键帽样式（`C-04.3`、`C-08.9`）**：
   - 带有快捷键的动作菜单项在右侧尾部槽位使用浮层表面键帽样式（`Keycap / Popover Surface`）展示当前生效键位（修饰键按 `⌃ → ⌥ → ⇧ → ⌘` 顺序与主键各占一个独立键帽；当快捷键在设置中已清空、处于同界面冲突失效或该菜单项本身不设快捷键时，右侧不显示键帽）。
   - 当菜单项处于鼠标悬停或键盘/手柄高亮态时，其右侧键帽同步切换为对应的悬停态背景色。

## 3. 快捷键分配、冲突作用域、底栏双菜单互通与选区复制优先级

1. **`Settings -> Shortcuts -> Playback Overlay & Command Panel` 完整快捷键定义**（共 `14` 项，均遵循单次触发不连发规则；`Open Command Panel` 在全部 `3` 个 `Command Panel` 二级界面同样参与同界面冲突判定）：

| 设置项名称（英 / 简 / 繁） | 默认键位 | 精确生效界面（同界面重叠才判冲突，互斥界面允许同键） |
| --- | --- | --- |
| `Save to Excerpt List` / `保存到摘录集` / `儲存到摘錄集` | `S`（维持现状） | `Playback Overlay -> Current`、台词 `Playlist`、`Command Panel -> Search Results` |
| `Open More Menu` / `打开更多菜单` / `開啟更多選單` | `M` | 第 1 类全部 `3` 页 + 第 2 类全部 `3` 页（共 `6` 页） |
| `Reveal in Finder` / `在访达中显示` / `在 Finder 中顯示` | `F` | 第 1 类全部 `3` 页 + 第 2 类视频 `2` 页（共 `5` 页，仅当前选中本地项目时触发） |
| `Copy Cue Text` / `复制台词文本` / `拷貝台詞文字` | `C`（维持现状） | `Playback Overlay -> Current`、台词 `Playlist`、`Command Panel -> Search Results` |
| `Copy Cue Group Text` / `复制台词组文本` / `拷貝台詞組文字` | `G` | 台词 `Playlist`、`Command Panel -> Search Results`（仅开启 `Show Cue Group` 时触发） |
| `Copy Deep Link` / `复制 Deep Link` / `拷貝 Deep Link` | `X`（维持现状） | `Playback Overlay -> Current`、台词 `Playlist`、`Command Panel -> Search Results` |
| `Get Info` / `显示简介` / `取得資訊` | `I` | 视频 `Playlist`、`Command Panel -> Recent Videos` |
| `Edit Cover` / `编辑封面` / `編輯封面` | `C` | 视频 `Playlist`、`Command Panel -> Recent Videos` |
| `Mark as Finished` / `标记为已看完` / `標記為已看完` | `1` | 视频 `Playlist`、`Command Panel -> Recent Videos` |
| `Mark as Unwatched` / `标记为未观看` / `標記為未觀看` | `2` | 视频 `Playlist`、`Command Panel -> Recent Videos` |
| `Mark as Watching` / `标记为在看` / `標記為觀看中` | `3` | 视频 `Playlist`、`Command Panel -> Recent Videos` |
| `Edit Excerpt List` / `编辑摘录集` / `編輯摘錄集` | `E` | `Command Panel -> Recent Excerpt Lists` |
| `Copy Collage` / `复制长截图` / `拷貝長截圖` | `P`（维持现状） | `Playback Overlay -> Collage` |
| `Export Collage` / `导出长截图` / `匯出長截圖` | `S`（维持现状） | `Playback Overlay -> Collage` |

2. **底栏双菜单互切与 `More` 子项快捷键全态响应规则**：

| 当前界面底栏菜单状态 | 按 `Open More Menu` 快捷键 | 按 `Save to Excerpt List` 快捷键（仅第 1 类） | 按当前界面 `More` 菜单内**当前可见**子项的快捷键 | 按当前界面不包含或当前已隐藏子项的快捷键 |
| --- | --- | --- | --- | --- |
| **未打开任何菜单** | 打开 `More` 菜单 | 打开 `Save to Excerpt List` 菜单（目标不在库中时弹 `Cue Not in Library` 轻提示） | 直接执行该子项动作 | 不执行动作（按未绑定按键处理） |
| **`More` 菜单已打开** | 关闭 `More` 菜单 | **关闭 `More` 菜单并立即打开 `Save to Excerpt List` 菜单**（目标不在库中时关闭 `More` 并弹 `Cue Not in Library` 轻提示） | **关闭 `More` 菜单并立即执行该子项动作** | 不执行动作，`More` 菜单保持打开 |
| **`Save to Excerpt List` 菜单已打开** | **关闭 `Save to Excerpt List` 菜单并立即打开 `More` 菜单** | 关闭 `Save to Excerpt List` 菜单 | **关闭 `Save to Excerpt List` 菜单并立即执行该子项动作** | 不执行动作，`Save to Excerpt List` 菜单保持打开 |
| **非底栏菜单已打开**（如 `Search Results` 顶栏排序菜单、台词流选中文字菜单） | 按菜单模态屏蔽不响应 | 按菜单模态屏蔽不响应 | 按菜单模态屏蔽不响应 | 按菜单模态屏蔽不响应 |

3. **文本选区 `⌘ + C` 复制优先级**：
   - 当窗口内存在可复制的文本选区（如选中台词片段或底栏状态文字）或焦点位于可编辑输入框时，即使底栏 `More` 或 `Save to Excerpt List` 菜单处于打开态且某个动作快捷键被改绑为 `⌘ + C`，按 `⌘ + C` 仍优先静默复制当前选中文本，已打开的底栏菜单保持原状不触发改绑动作。

## 4. 防退步边界

1. 工作台（`Recent`、`Library`、`Excerpt`、`File`、`Search`）各界面封面卡片与表格行的 `...` 按钮、右键菜单及菜单项顺序保持不变。
2. 各界面左下角计数文案格式、多语言单复数及对已移出媒体库条目的操作拦截轻提示规则保持不变。
3. DS5 手柄固定默认键位映射保持不变；在第 1 类界面打开 `More` 或 `Save to Excerpt List` 菜单期间，手柄 `☐`（对应默认 `C`）与 `△`（对应默认 `S`）与键盘默认键位保持一致的菜单关闭/互切与执行表现；无障碍 `Tab / ⇧ + Tab`（及手柄 `L1 / R1`）在底栏按从左到右按钮顺序遍历。

# 验收标准

1. **左右排版、窄窗整行右对齐折行、二级界面左边距与空状态显隐验证**：
   - 依次进入 `Playback Overlay` 的 `4` 个界面（`Current`、台词 `Playlist`、视频 `Playlist`、`Collage`）与 `Command Panel` 的 `4` 个界面（一级界面、`Search Results`、`Recent Videos`、`Recent Excerpt Lists`）：完整宽度下确认计数文字在左侧左对齐、键位提示按钮组在右侧右对齐（`Command Panel` 一级界面仅右侧按钮靠右对齐），按钮从左到右顺序与第 1 节表格一致；在 `Command Panel` 的 `Search Results`、`Recent Videos`、`Recent Excerpt Lists` `3` 个二级界面中，确认左下角计数文字左边缘与上方内容区最左侧文字（台词正文或时间分组标题/卡片封面左边缘）严格垂直对齐；逐步拉窄主窗口宽度，确认第一排保留左侧计数文字与右侧能容纳的前几个键位提示按钮（靠右对齐），超出的右侧键位提示按钮折入第二排（占满底栏完整宽度且靠右对齐）。
   - 在 `Command Panel` 搜索无匹配关键词（`0 results`），以及在无最近记录时进入 `Recent Videos`（`0 videos`）与 `Recent Excerpt Lists`（`0 excerpt lists`）：确认底栏仅显示左侧对齐的 `0` 计数文字，不显示任何键位提示按钮，按 `M`、`S`、`C`、`F`、`Return` 均不响应；将视频文件夹移出媒体库后打开视频 `Playlist` 处于整页空状态时，确认不显示底栏及底栏顶部分割线。
2. **第 1 类与第 2 类 `More` 菜单、卡片去菜单及菜单打开态实时联动验证**：
   - 在视频 `Playlist`、`Command Panel -> Recent Videos` 与 `Command Panel -> Recent Excerpt Lists` 中悬停或右键点击封面卡片：确认卡片右下角不再出现 `...` 按钮、右键不弹出菜单（回到工作台 `Recent`、`Library`、`Excerpt` 验证卡片 `...` 按钮与右键菜单仍完好）；在卡片间切换有观看记录与未观看项，确认底栏 `Resume ↩` 与 `Play ↩` 实时切换。
   - 分别选中本地与远程项目点开第 1 类及第 2 类的底栏 `More` 菜单：确认菜单项顺序、分割线、左侧图标及右侧快捷键键帽显示正确（悬停菜单项时键帽底色同步高亮；`Delete Excerpt List` 右侧无键帽），远程项目的 `More` 菜单不出现 `Reveal in Finder` 及多余顶部横线；`Playback Overlay -> Current` 的 `More` 菜单始终不含 `Copy Cue Group Text`。
   - 同时打开独立 `Settings` 窗口与主窗口台词 `Playlist`（或 `Command Panel -> Search Results`）：① 打开底栏 `More` 菜单并用方向键高亮 `Copy Cue Group Text`，在 `Settings -> Search` 关闭 `Show Cue Group`，确认 `More` 菜单保持打开、原地移除 `Copy Cue Group Text` 且菜单变为无选中态；再高亮 `Copy Deep Link` 并重新开启 `Show Cue Group`，确认原地插入 `Copy Cue Group Text` 且 `Copy Deep Link` 仍保持高亮；② 分别在打开底栏 `More` 菜单和打开 `Save to Excerpt List` 菜单（可先高亮任一菜单项）状态下，在 `Settings -> Language` 切换英 / 简 / 繁语言，确认菜单保持打开，菜单文案、宽高及挂靠位置均实时跟随底栏对应按钮的最新位置同步更新且原高亮项保持不变。
3. **快捷键全态响应、双菜单互切、`⌘ + C` 选区复制优先级与 `Settings -> Shortcuts` 配置验证**：
   - 在第 1 类界面（本地字幕且开启 `Show Cue Group`）：① 未开菜单时直接按 `F`、`C`、`G`、`X` 均正常执行对应操作；② 按 `M` 打开 `More` 菜单，再按 `S` 确认直接关闭 `More` 并打开 `Save to Excerpt List` 菜单，再按 `M` 确认直接切回 `More` 菜单；③ 分别在 `More` 打开态与 `Save to Excerpt List` 打开态下按 `C`（或 `G`、`X`、`F`），确认均自动关闭当前底栏菜单并立即执行对应复制或访达定位动作；④ 将 `Copy Cue Text` 临时改绑为 `⌘ + C`，选中台词局部文字或底栏计数局部数字后点开底栏 `More` 菜单再按 `⌘ + C`，确认仅静默复制所选局部文字且 `More` 菜单保持打开。
   - 在第 2 类视频界面按 `M`、`F`、`I`、`C`、`1`、`2`、`3` 以及在 `Command Panel -> Recent Excerpt Lists` 按 `M`、`E`：确认无论 `More` 菜单是否打开均可直接触发对应功能（标记观看状态后卡片徽章与底栏 `Play / Resume` 实时更新）。
   - 打开 `Settings -> Shortcuts` 切换英 / 简 / 繁三语检查 `Playback Overlay & Command Panel` 分组：确认 `14` 项名称与默认键位正确，无 `Delete Excerpt List` 项；将 `Edit Cover` 改为 `I` 时与 `Get Info` 双向报冲突且对应菜单项键帽隐藏，将 `Edit Excerpt List` 改为 `K` 时与 `Open Command Panel` 双向报冲突，恢复默认后冲突消除且菜单项键帽实时同步。
