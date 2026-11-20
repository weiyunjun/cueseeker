# 版本

main

# 关联设计

- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Components - Domain.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/Icon Registry.md`
- `docs/human/design/ui/Empty State Icon Registry.md`

# 需求描述

1. **三类默认封面（Fallback）统一改用同源中性双色调面状图标（占位底色不变）**：
   - 默认封面占位底色保持现有 `--color-library-cover-placeholder-bg`（Light `#E5E7EB`；Dark `#2E2E33`）不变。
   - 新增设计 Token 以消除硬编码，替代原先的 `57px` 细线描边占位图标：
     - 尺寸：`--size-library-cover-placeholder-icon`: `56px`
     - 颜色分层（与空状态双色调图标的 `base / mid / foreground` 层次对应，Dark Mode 遵循半透明白色叠加法则）：
       - `--color-library-cover-placeholder-icon-base`: Light `rgba(107,114,128,0.16)`; Dark `rgba(255,255,255,0.09)`
       - `--color-library-cover-placeholder-icon-mid`: Light `rgba(107,114,128,0.24)`; Dark `rgba(255,255,255,0.14)`
       - `--color-library-cover-placeholder-icon-foreground`: Light `rgba(107,114,128,0.36)`; Dark `rgba(255,255,255,0.24)`
   - 三类默认封面分别居中渲染与空状态同源的 256×256 双色调面状造型：
     - **视频默认封面（Fallback）**：中性双色调视频图标（圆角视频框底板用 `base`，居中实心圆角播放三角用 `foreground`），覆盖所有视频卡片（`Recent`、`Library` 二级剧集网格、`Playback Overlay` 视频播放列表、`Command Panel` 最近视频）及编辑视频封面弹窗（`L-06.1`）。
     - **文件夹默认封面（Fallback）**：中性双色调文件夹图标（左上后盖顶签用 `mid`，圆角矩形前盖主体用 `base`），覆盖 `Library` 一级文件夹卡片（`L-04.2`）、`Library` 二级详情页宽窗分栏封面（`L-04.3`）及编辑文件夹封面弹窗（`L-06.1`）。
     - **Excerpt List 默认封面**：中性实心圆角燕尾书签图标（单层书签底板用 `mid`），覆盖 `Excerpt` 一级总览、`Recent`、`Command Panel` 摘录集卡片、`Excerpt` 二级详情页宽窗分栏封面（`L-05.3`）及新建/编辑摘录集弹窗（`L-06.2`）。

2. **`Cover Summary` 窄窗铺底形态（Backdrop Form）隐藏默认封面图标**：
   - 在 `Library` 二级详情页与 `Excerpt` 二级详情页顶部 `C-11.2 Cover Summary` 处于窄窗铺底形态（`Backdrop Form`）时，若当前呈现的是默认封面（无自定义封面或封面加载失败），仅保留既有占位底色 `--color-library-cover-placeholder-bg` 与既有从左向右黑色渐变遮罩（`Cover Summary Scrim`），**不渲染占位图标**，避免干扰左侧文字与操作按钮的可读性。
   - 宽窗左右分栏形态（`Split Form`）以及所有卡片与弹窗中的默认封面照常居中渲染对应占位图标；窗口跨过 `664px` 阈值在两种形态间切换时，已有真实封面不得重新解码或闪烁。

3. **不变范围与设计文档同步安排**：
   - 保持既有 `--color-library-cover-placeholder-bg` 底色、`Cover Summary Scrim` 渐变参数、全部空状态图标（`C-09.2 Empty State`）及真实封面渲染表现不变。
   - 关联 UI 设计文档（`UI Tokens.md`、`UI Components - Domain.md`、`UI Design Rules.md`、`Icon Registry.md`、`Empty State Icon Registry.md`）的同步更新待本次改动验收完成后再统一提交。

# 验收标准

1. **三类默认封面图案与视觉一致性验收（Light / Dark 双模式）**：
   - 无自定义封面或封面加载失败时，所有视频卡片与视频编辑封面弹窗显示柔和低对比的中性双色调视频图标；所有 `Library` 文件夹卡片、`Library` 二级宽窗封面与文件夹编辑封面弹窗显示中性双色调文件夹图标；所有 `Excerpt List` 卡片、`Excerpt` 二级宽窗封面与新建/编辑摘录集弹窗显示中性实心圆角燕尾书签图标。
   - 全界面不再出现旧版 `57px` 细线描边默认封面图标；`Excerpt` 二级宽窗空列表页中，顶部默认封面书签与下方空状态书签视觉语言统一、主次协调，明暗模式下对比度均柔和不刺眼。
2. **窄窗 `Cover Summary` 铺底形态验收（Light / Dark 双模式）**：
   - 将窗口缩窄使 `Excerpt` 二级详情页与 `Library` 二级详情页顶部 `Cover Summary` 切换为 `Backdrop Form` 时，默认封面仅显示纯平底色与既有左→右黑色渐变遮罩，不显示任何占位图标，左侧标题、元信息、进度条与按钮清晰无视觉干扰。
   - 拉宽窗口切回 `Split Form` 时，左侧默认封面正常显示居中占位图标；对已有真实封面的摘录集或文件夹反复拖宽/拖窄跨过切换阈值时，真实封面平滑过渡且无闪烁。
3. **不变项零退步验收**：
   - 默认封面底色、黑色渐变遮罩效果、所有卡片左下角徽章与底部进度条、以及全界面所有空状态图标均保持原有表现不变。