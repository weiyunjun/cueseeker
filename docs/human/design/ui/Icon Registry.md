# 说明
1. 本文档由人类维护，记录界面图标的视觉内容：制作规格、尺寸与线宽、图标名录。图标主体来自 Phosphor（MIT），第三方平台品牌图标采用对应开源单色剪影。
2. 图标在各位置的尺寸与颜色由 /docs/human/design/ui/UI Tokens.md 及对应组件文档 中对应组件的 token 决定；没有对应 token 的位置，在名录中直接注明尺寸。

# 1. 制作规格

- 画布：256×256
- 绘制：按中心线描边，保留描边，不做轮廓化
- 线宽：母版为 16，显示时的线宽见「尺寸与线宽」
- 线端与拐角：圆线端、圆拐角
- 实心圆点：半径 4 的圆，加同宽描边，随线宽变化
- Fill：实心状态变体，不含线条，不参与线宽表
- 自制图标遵循同一规格；本身即实心的自制图标以填充加同宽描边绘制，随线宽变化
- 第三方平台实心品牌图标（`github-logo`、`bilibili-logo`、`x-logo`）保持原版单色实心剪影并跟随模板色染色，不参与描边线宽表，按所在槽位预留画布内边距以对齐同排描边图标视觉体量
- 系统原色图标（`finder`）直接取用 macOS 系统原生图标原色渲染，不参与描边线宽表与单色着色

# 2. 尺寸与线宽

尺寸指图标方框，Phosphor 图形位于方框中部约四分之三。表中未列出的尺寸不得使用。需要偏离线宽表的图标在此单列，目前没有。

| 尺寸 | 线宽 |
| --- | --- |
| 12px | 1.15px |
| 14px | 1.15px |
| 16px | 1.20px |
| 18px | 1.30px |
| 20px | 1.30px |
| 21px | 1.35px |
| 23px | 1.40px |
| 31px | 1.50px |
| 42px | 1.90px |

# 3. 图标名录

字重：Regular 为描边图标，线宽按尺寸取值；Fill 为实心状态变体；实心为没有描边字重的实心图标；原色为系统原生多色图标。

## 3.1 结构与导航

| 图标 | 字重 | 含义 | 使用位置 |
| --- | --- | --- | --- |
| `caret-left` | Regular | 后退、返回、快退 | App Topbar / Back；Settings Topbar / Back，16px；Player Topbar、Playback Topbar / Return Action；Playback Feedback（快退） |
| `caret-right` | Regular | 前进、展开、快进 | App Topbar / Forward；Settings Topbar / Forward，16px；Submenu Trigger / Submenu Indicator；Library File Tree 折叠态；Playback Feedback（快进）；File Page / Breadcrumb 分隔符，12px；File Page / Folder Card 右侧指示箭头，16px |
| `caret-down` | Regular | 已展开、下拉 | Library File Tree 展开态；File Info / 文件切换触发器，16px |
| `sidebar-simple` | Regular | 折叠、展开 Sidebar | Sidebar Toggle |
| `arrow-left` | Regular | 返回上一级 | Command Panel Secondary / Back Action |
| `arrow-u-up-left` | Regular | 返回工作台 | Command Panel Root / Return to Workbench |
| `arrow-right` | Regular | 送往列表 | 表格行菜单 / Save to Excerpt List、Move to、Duplicate to；Search / Excerpt Toolbar / Save to Excerpt List、Move to、Duplicate to |
| `x` | Regular | 关闭、清除、移除 | Icon Button / Inline Clear；Icon Button / Dialog Close；Export to Anki Dialog / Card Item Remove，12px |
| `check` | Regular | 已选 | Radio Menu Item |
| `magnifying-glass` | Regular | 搜索 | Search Field；Sidebar Item / Search；Player Topbar、Playback Topbar / Command Panel Entry；Command Panel Root / Search Action；Playback Overlay 选中文字菜单 / Search Selected Text；Player Cue Queue Control Bar / Search Source，14px |
| `funnel` | Regular | 筛选 | Search / Excerpt Toolbar / Filter Trigger；Command Panel Secondary / Filter Trigger |
| `arrows-down-up` | Regular | 排序 | Library Overview / Sort Trigger；Excerpt List Overview / Sort Trigger；Search / Excerpt Toolbar / Sort Trigger；Command Panel Secondary / Sort Trigger |
| `arrow-elbow-down-left` | Regular | 回车键 | Keycap / `Return`，16px |

## 3.2 页面与入口

| 图标 | 字重 | 含义 | 使用位置 |
| --- | --- | --- | --- |
| `squares-four` | Regular | Library | Sidebar Item / Library；File Page 卡片菜单 / View in Library |
| `folder` | Regular | 文件夹 | Sidebar Item / Files；Empty State / Go to Files；File Page / Add Folder 菜单 / Local Folder；媒体卡片菜单与 Library Cover Summary 按钮 / View in Files；Library File Tree / Root Path、Object Folder |
| `finder` | 原色 | 在访达中显示（macOS 系统原生访达图标） | 表格行菜单与媒体/File 卡片菜单 / Reveal in Finder |
| `bookmark-simple` | Regular | Excerpt（圆角顶边与圆润燕尾书签，对齐默认封面造型） | Sidebar Item / Excerpts；Recent Excerpt Lists 卡片菜单 / Go to Excerpt List；Command Panel Root / Recent Excerpt Lists |
| `bookmark-simple` | Fill | 已存入 Excerpt、摘录来源 | Toast 与 Playback Feedback（Save to Excerpt List / Move / Duplicate / Add Cues）；Player Cue Queue Control Bar / Excerpt Source，14px |
| `bookmark-simple-slash` | Regular | 从摘录集移除台词（完整圆角 `bookmark-simple` 底图直接叠加左上至右下斜杠） | Excerpt 表格行菜单 / Remove Cue；Search / Excerpt Toolbar / Remove Cue |
| `clock` | Regular | 最近、时长 | Sidebar Item / Recent；Filter Menu / Duration |
| `gear` | Regular | 设置 | Settings Entry |
| `task-list` | Regular | 任务（圆角正方形外框 + 3 根左对齐圆头横线，上长、中长、下短） | Task Entry |

## 3.3 文件与索引

| 图标 | 字重 | 含义 | 使用位置 |
| --- | --- | --- | --- |
| `folder-open` | Regular | 选择/打开文件夹 | Export to Anki Dialog / Location |
| `folder-plus` | Regular | 添加文件夹 | File Page / Add Folder；Task Card / Add Folder |
| `folder-minus` | Regular | 移除文件夹 | File Page / Root Folder Card 菜单 / Remove Folder；Task Card / Remove Folder |
| `folder-webdav` | Regular | WebDAV 文件夹 | File Page / Add Folder 菜单 / WebDAV Folder；File Page / WebDAV 文件夹卡片 |
| `folder-smb` | Regular | SMB 文件夹 | File Page / Add Folder 菜单 / SMB Folder；File Page / SMB 文件夹卡片 |
| `folder-ftp` | Regular | FTP 文件夹 | File Page / Add Folder 菜单 / FTP Folder；File Page / FTP 文件夹卡片 |
| `folder-nfs` | Regular | NFS 文件夹 | File Page / Add Folder 菜单 / NFS Folder；File Page / NFS 文件夹卡片 |
| `arrow-clockwise` | Regular | 重新索引、检查更新 | File Page / Index All、Root Folder Card 菜单 / Index Folder；Settings / About / Check for Updates |
| `minus-circle` | Regular | 移除 | Task Card 菜单 / Remove Task |
| `minus-circle` | Fill | 半选 | Checkbox / Indeterminate |
| `stack` | Regular | 剧集 | Library File Tree / Display Title |
| `video` | Regular | 视频（无底横线圆角矩形外框 + 居中播放三角，外框与 `subtitles` 等大对齐） | Library File Tree / Video；Command Panel Root / Recent Videos；File Info / 配对文件菜单 |
| `subtitles` | Regular | 字幕（圆角矩形外框 + 两排四段字幕横线） | Library File Tree / Subtitle；播放控制条 / 字幕（开启态）；Playback Feedback（字幕开启、切换）；Settings / Subtitles；File Info / 配对文件菜单 |
| `subtitles-slash` | Regular | 关闭字幕（完整圆角 `subtitles` 底图直接叠加左上至右下斜杠） | 播放控制条 / 字幕（关闭态）；Playback Feedback（字幕关闭） |

## 3.4 状态与提示

| 图标 | 字重 | 含义 | 使用位置 |
| --- | --- | --- | --- |
| `warning` | Regular | 警告、失败 | File Page / Index Status（失败）；Settings / About / Update Status（失败）；Software Update Dialog（只读位置拦截、下载/安装失败，16px）；Player Error Banner（视频加载失败、字幕加载失败、播放器其它错误、播放或打开不在数据库中的项）；Playback Feedback（播放列表无可用项）；Toast（报错、无字幕、不在媒体库中、Deep Link 校验与拦截提示） |
| `check-circle` | Regular | 成功、已看完 | File Page / Index Status（成功）；Settings / About / Update Status（已是最新）；Library 卡片菜单 / Mark as Finished |
| `check-circle` | Fill | 已选 | Checkbox / Checked；Player Cue Queue Control Bar / Toggle Button，16px |
| `circle` | Regular | 未看、未选 | Library 卡片菜单 / Mark as Unwatched；Checkbox / Unchecked；Player Cue Queue Control Bar / Toggle Button，16px |
| `play-circle` | Regular | 在看 | Library 卡片菜单 / Mark as Watching |
| `clock-counter-clockwise` | Regular | 字幕内容已变更 | Cue State Indicator / Content Changed，18px |
| `question` | Regular | 条目不可用 | Cue State Indicator / Unavailable，18px |

## 3.5 编辑与操作

| 图标 | 字重 | 含义 | 使用位置 |
| --- | --- | --- | --- |
| `pencil-simple` | Regular | 重命名、编辑 | File Page 菜单 / Rename Folder、Rename Files；媒体封面卡片与 Cover Summary 菜单 / Edit Cover；Excerpt List 卡片与 Cover Summary 菜单 / Edit Excerpt List；Cover / Editor Action |
| `plus` | Regular | 新建、添加、增加 | Excerpt List Overview / New Excerpt List；Excerpt Cover Summary / Add Cues；Export to Anki Dialog / Add Card Item，16px；Player Cue Queue Control Bar / Increase Gap，14px |
| `minus` | Regular | 减少 | Player Cue Queue Control Bar / Decrease Gap，14px |
| `list-checks` | Regular | 选择模式 | 预留，暂无使用位置 |
| `dots-six-vertical` | Regular | 拖拽手柄 | Export to Anki Dialog / Card Item Handle，12px |
| `sign-out` | Regular | 退出选择 | Search / Excerpt Toolbar / Exit Selection |
| `power` | Regular | 退出应用 | Command Panel Root / Quit CueSeeker |
| `images-square` | Regular | 截图组 | 预留，暂无使用位置 |
| `trash` | Regular | 删除 | Excerpt List 卡片与 Cover Summary 菜单 / Delete Excerpt List；Task Card / Delete Action |
| `copy` | Regular | 复制 | Search / Excerpt Toolbar / Copy Table；表格行菜单 / Copy Cue Text、Copy Cue Group Text；Playback Overlay 选中文字菜单 / Copy Selected Text；Toast（复制） |
| `clipboard` | Regular | 粘贴 | Command Panel Root / Paste Current Cue |
| `export` | Regular | 导出 | Search / Excerpt Toolbar / Export to Anki；Toast（导出长截图） |
| `link-simple` | Regular | 链接 | Search / Excerpt Toolbar / Copy Deep Links；表格行菜单与 Playback Footer 台词界面 More 菜单 / Copy Cue Deep Link、Copy Cue Group Deep Link；Anki 卡片 / Deep Link，20px；Player Cue Queue Control Bar / Deep Link Source，14px |
| `arrow-square-out` | Regular | 外部打开 | Settings / About / MIT License、Third-Party Notices，18px |
| `info` | Regular | 简介、详情、关于 | 媒体卡片、Library Cover Summary 与 File Page 卡片菜单 / Get Info；Task Card 菜单 / Get Info；Settings / About |
| `dots-three` | Regular | 更多 | 表格行 / More；File Page 卡片 / More；Task Card / More；Cover Summary / More |
| `dots-three` | Fill | 更多 | Cover / More（21px 下圆点直径 3px） |
| `anki-star` | 实心 | Anki | Task Card / Export to Anki |

## 3.6 播放控制

| 图标 | 字重 | 含义 | 使用位置 |
| --- | --- | --- | --- |
| `play` | Fill | 播放 | 播放控制条 / 播放暂停；Cover Summary / Resume or Play；媒体卡片与 File 单集行菜单 / Play、Resume；表格行菜单 / Play；Settings / Playback；Playback Feedback |
| `pause` | Fill | 暂停 | 播放控制条 / 播放暂停；Playback Feedback |
| `skip-back` | Fill | 上一个 | 播放控制条 / 上一个 |
| `skip-forward` | Fill | 下一个 | 播放控制条 / 下一个 |
| `list` | Regular | 播放浮层 | 播放控制条 / 播放浮层 |
| `repeat` | Regular | 重播当前台词 | 播放控制条 / 重播当前台词 |
| `camera` | Regular | 截图 | 播放控制条 / 截图；Toast（截图已复制） |
| `speedometer` | Regular | 倍速 | Playback Feedback（倍速） |
| `corners-out` | Regular | 进入全屏 | 播放控制条 / 全屏 |
| `corners-in` | Regular | 退出全屏 | 播放控制条 / 全屏 |
| `dots-three-vertical` | Regular | 更多 | 播放控制条 / More |
| `speaker-x` | Regular | 静音 | Player Volume Control；Playback Feedback |
| `speaker-low` | Regular | 音量降低 | Playback Feedback |
| `speaker-high` | Regular | 有声、音量升高 | Player Volume Control；Playback Feedback |

## 3.7 筛选与设置

| 图标 | 字重 | 含义 | 使用位置 |
| --- | --- | --- | --- |
| `text-aa` | Regular | 字符数 | Filter Menu / Character |
| `globe` | Regular | 语言 | Filter Menu / Language |
| `eye` | Regular | 观看状态 | Filter Menu / Watch Status |
| `gear-fine` | Regular | 通用 | Settings / General |
| `keyboard` | Regular | 快捷键 | Settings / Shortcuts |
| `arrow-counter-clockwise` | Regular | 恢复默认 | Settings / Shortcuts / Restore Default；Settings / Subtitles / Restore Defaults |
| `envelope-simple` | Regular | 电子邮箱 | Settings / About / Email |
| `github-logo` | 实心 | GitHub | Settings / About / GitHub，18px |
| `bilibili-logo` | 实心 | 哔哩哔哩 | Settings / About / Bilibili |
| `x-logo` | 实心 | X | Settings / About / X |