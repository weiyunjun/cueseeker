# 说明
1. 本文档由人类维护，定义设置项语义、持久化边界与多语言本地化规范（待逐步补充）。

# 1. General 设置规则
1. `Language -> Application Language`：切换应用语言后立即全局生效（切回 `Follow System` 时直接按当前 macOS 系统全局语言偏好实时解析），主窗口当前停留的页面、卡片与状态徽章、独立 `Settings` 窗口、系统菜单栏右侧各菜单与全部下拉项、已打开的弹窗（含已显示的表单校验提示、远程连接弹窗连接/目录浏览失败报错与未完成任务报错文案）以及播放页与播放浮层均实时刷新为新语言，无需重进页面、重开弹窗或重启应用；正式打包应用在访达与程序坞中的显示名跟随 macOS 系统语言（简/繁中文系统为 `字幕求索`，英文系统为 `CueSeeker`，磁盘物理包文件名保持 `CueSeeker.app` 不变），系统顶部菜单栏最左侧紧挨 `` 的应用名在启动时按生效语言显示原生加粗的 `字幕求索` 或 `CueSeeker`（运行中途切换语言期间保持本次启动时的原生加粗名称不降级为细体，下次重启应用后切换为新语言的原生加粗名称）；切换应用语言或系统语言绝不改变任何文件夹、文件、配对字幕或字体列表排序。
2. `Search -> Show Cue Group`（简体中文：`显示台词组`；繁体中文：`顯示台詞組`）：默认开启，跨应用重启持久化（升级时保留用户已手动保存的开关状态；附加台词展示与菜单联动规则详见 [`Search and Filter.md` §3](Search%20and%20Filter.md)）。
# 2. Playback 设置规则
`Playback` 分类（简体中文 / 繁体中文：`播放`）从上到下分为 `General Playback`（简 `通用播放` / 繁 `一般播放`）与 `Cue Queue Playback`（简 `台词队列播放` / 繁 `台詞佇列播放`）两个分组：
1. `General Playback -> Seek Forward Interval` / `Seek Backward Interval`（简体中文：`快进间隔` / `快退间隔`；繁体中文：`快轉間隔` / `倒轉間隔`）：默认均为 `5 s`，可设范围 `1 ~ 60 s`，步进 `1 s`，跨应用重启持久化；修改后立即作用于播放页快进/快退快捷键（含自定义键位与长按连发）及手柄左右方向/摇杆的单次跳转秒数与左上角双行跳转 HUD 步长累加（步长累加与落点触达首尾边界展示规则详见 [`../playback/Playback Core.md` §1.1](../playback/Playback%20Core.md)）。
2. `General Playback -> Playback Speed Interval`（简体中文：`播放速度调节间隔`；繁体中文：`播放速度調整間隔`）：位于 `Seek Backward Interval` 正下方、`Default Current Cue` 正上方，默认 `0.1 ×`，可设范围 `0.05 ~ 1 ×`，`−` / `+` 步进 `0.05 ×`（手动输入允许最多两位小数且仅按 `0.05 ~ 1` 上下限钳制、不做 `0.05` 步长倍数对齐），跨应用重启持久化；修改后立即作用于播放页 `Increase Playback Speed` / `Decrease Playback Speed` 快捷键（含自定义键位与长按连发）。
3. `General Playback -> Default Current Cue`（简体中文：`默认当前台词选择`；繁体中文：`預設目前台詞選擇`）：提供 `First Matching Cue`（`符合要求的第一句`）与 `Last Matching Cue`（简 `符合要求的最后一句` / 繁 `符合要求的最後一句`）两项，默认选中 `Last Matching Cue`，跨应用重启持久化；当命中的目标时间段（含激活台词、空白间隙回退前一组及片头首句之前，涵盖 ASS 与非 ASS 同时间戳多句）存在多句台词时按所选项取第一句或最后一句，修改后立即生效于后续打开 `Playback Overlay` 的初始焦点台词（含 `Collage` 初始默认勾选）以及从播放页或 `Playback Overlay -> Video Playlist` 打开 `Command Panel` 时的 `Paste Current Cue`。
4. `General Playback -> Auto Play Next Video`（简体中文：`自动播放下一个视频`；繁体中文：`自動播放下一部影片`）：位于 `Default Current Cue` 正下方，默认开启，跨应用重启持久化；修改后立即生效，控制视频播放列表模式的片尾自动连播与片尾暂停态触发播放行为（详见 [`Library and File.md` §1.1](Library%20and%20File.md)），不影响台词队列播放（运行期间将开关由关闭改为开启时，已停在片尾暂停的视频保持当前暂停态不变，待主动触发播放时按开启态规则响应）。
5. `General Playback -> Decoder`（简体中文 / 繁体中文：`解码器` / `解碼器`）：位于 `Auto Play Next Video` 正下方，提供 `Hardware` 与 `Software` 两项，默认 `Hardware`（历史保存为 `Auto` 的配置自动归为 `Hardware`）。`Hardware` 优先使用硬件解码，当设备芯片不支持该编码硬解（如 M1 / M2 播放 AV1）、视频色深或色彩采样超出硬件支持规格（如 12-bit 视频、VP9 / AV1 的非 4:2:0 视频、H.264 的非 8-bit 4:2:0 视频）或硬解失败时，自动回退为软件解码；`Software` 强制使用软件解码。
6. `Cue Queue Playback -> Auto Pause After Current Cue Finishes`（默认开启） / `Auto Switch to Next Cue in Playlist`（默认关闭） / `Auto Switch Gap`（默认 `1000 ms`，可设范围 `0 ~ 10000 ms`，步进 `100 ms`，已有个人保存值在升级时保留）：依次排列在第二分组，与播放页台词队列控制栏实时双向同步并跨应用重启持久化，联动禁用与即时生效规则详见 [`../playback/Playback Core.md` §2](../playback/Playback%20Core.md)。
# 3. Shortcuts 与 Subtitles 样式设置规则
1. `Subtitles -> Text -> Size`：全新默认字号及底部 `Restore Defaults` 恢复默认值为 `70 px`（仅作用于非 ASS 字幕，已有自定义保存值在升级时保留）。
# 4. About 与版本更新规则
1. 入口与历史：系统菜单栏应用菜单顶部 `About CueSeeker`（简体中文：`关于字幕求索`；繁体中文：`關於字幕求索`）打开或前置 `Settings` 窗口并定位至 `About` 分类（本次运行首次经该入口打开时以 `About` 为分类历史起点，已打开过则纳入前进/后退历史）；常规入口首次打开默认选中 `General`，运行期间再次打开保持上次停留分类。
2. 手动检查更新与外部链接：启动应用或进入 `About` 页时不自动联网，仅在手动点击按钮时拉取最新正式版静态更新清单 `latest.json`。发现更高版本时行内按钮切换为 `View Update` 并立即弹出应用内 `Software Update` 对话框（`L-06.12`）：弹窗按当前应用语言展示纯文本更新日志（仅差 1 个相邻版本时直接展示正文，跨多个未安装版本时按从新到旧以 `vX.Y.Z` 分段汇总展示，切语言实时刷新），打开时前置检测当前 `.app` 是否具备原地替换权限（只读或隔离位置在下载前直接红字拦截并禁用下载）；下载文件缓存于当前构建环境的系统缓存 `updates` 子目录（未下载完成关闭弹窗或设置窗口立即取消并清理临时文件，下载完成后本次运行保留、应用退出及下次启动兜底清理）；点击 `Update` 后锁定关闭与主动退出入口，校验文件字节数、`SHA-256` 及严格一致的 `CFBundleIdentifier` 与 Apple 开发者 `TeamIdentifier` 代码签名，退出主进程保存播放历史后原地原子替换当前运行 `.app`（保留用户自定义文件名）并自动重启新版应用。检查状态与结果仅在 App 本次运行期间保留，不持久化，重启后恢复初始态。`Project Homepage`、`Report an Issue`、`Contact`（电子邮箱、哔哩哔哩、X）及 `Licenses`（`MIT License` 与根目录独立 `THIRD_PARTY_LICENSES.md`）分别调用系统默认浏览器或默认邮件客户端打开对应外部地址。
# 5. 多语言（简/繁/英）词条与回退规范
