# 版本

main

# 关联设计

- `docs/human/design/ui/UI Design Rules.md`
- `docs/human/design/ui/UI Interaction Rules.md`
- `docs/human/design/ui/UI Text Selection Rules.md`
- `docs/human/design/ui/UI Accessibility Rules.md`
- `docs/human/design/ui/UI Tokens.md`
- `docs/human/design/ui/UI Components - Controls.md`
- `docs/human/design/ui/UI Layouts - Workbench.md`
- `docs/human/design/ui/Icon Registry.md`
- `docs/human/design/ui/Tooltip Usage Registry.md`
- `docs/human/design/workbench/Settings and Localization.md`

# 需求描述

调整 `Settings -> About`（`L-02.6`）页面排版，将软件版本移入设置卡片首行，并将版本信息、手动更新检查、项目主页、问题反馈、联系作者与两项开源协议外链统一收纳进单张无标题 6 行卡片（确保默认设置窗口高度下简、繁、英三语均不产生纵向滚动条），同时在仓库根目录新增独立的第三方开源许可文件。本需求不涉及数据库结构变更。

## 1. 顶部品牌与简介区调整

- 保留水平居中的应用图标（`--size-about-app-icon`）与应用名称（`--font-size-page-title`、`--font-weight-page-title`、`--color-text-primary`，与图标间距 `--spacing-3`），**移除应用名称下方原有的小号版本号行**。
- 应用名称与下方项目简介垂直间距为 `--spacing-4`；项目简介保持现有简、繁、英三语文案（含「深度链接 / 深度連結 / deep links」）、左右 `--spacing-4` 内边距及排版样式不变。

## 2. 单张无标题 6 行卡片结构与交互

项目简介下方（间距 `--spacing-6`）仅放置 **1 张无标题设置分组卡片**，行间使用左右内缩 `--spacing-4` 的 `1px` 分隔线，自上而下固定包含以下 6 行：

| 行序 | 左侧行标题（简 / 繁 / 英） | 右侧展示形式 | 右侧文案（简 / 繁 / 英）与图标 | 点击与悬停行为 |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `软件版本` / `軟體版本` / `Version` | 只读正文文本（`--font-size-body`、`--color-text-secondary`，连续等宽数字） | 当前应用版本号纯数字（如 `0.1.0`，不带前缀词） | 只读展示，支持与页面静态文字一起划选复制（`I-beam` 指针） |
| 2 | `版本更新` / `版本更新` / `Software Update` | 状态提示 + 操作按钮 | 保持现有三语文案、图标与状态流转不变 | 维持现有手动检查最新正式版与默认浏览器打开版本页行为不变 |
| 3 | `项目主页` / `專案主頁` / `Project Homepage` | `C-03.1 Button / Neutral` | 前置 `18px` 实心圆章猫头 `github` 图标 + `GitHub`（三语不翻译） | 在默认浏览器打开 `https://github.com/weiyunjun/cueseeker`（移除原 `开源仓库 / Repository` 行） |
| 4 | `问题反馈` / `問題回報` / `Report an Issue` | `C-03.1 Button / Neutral`（无前置图标纯文字按钮） | `GitHub Issues`（三语不翻译） | 在默认浏览器打开 `https://github.com/weiyunjun/cueseeker/issues` |
| 5 | `联系作者` / `聯絡作者` / `Contact` | 横向并排 3 个 `C-03.2 Icon Button / Default`（`32×32px`，间距 `--spacing-1`） | 从左到右依次为：`envelope-simple`、`bilibili`（实心小电视）、`x`（实心 X 标志） | 悬停满 `1s` 分别展示 Tooltip：`电子邮箱 / 電子郵件 / Email`、`哔哩哔哩 / 嗶哩嗶哩 / Bilibili`、`X`（无快捷键）；点击依次打开 `mailto:shanmoweiyunjun@gmail.com`、`https://space.bilibili.com/3546707295996650`、`https://x.com/weiyunjun` |
| 6 | `开源协议` / `開源授權` / `Licenses` | 横向并排 2 个独立外链文字与图标组合热区（两项间距 `--spacing-4`；单项内文字与图标间距 `--spacing-2`，`--font-size-control`、`--font-weight-control`、`--color-text-secondary`） | 左项：`MIT License`（三语不翻译）+ `18px` `arrow-square-out`；右项：`第三方许可` / `第三方授權` / `Third-Party Notices` + `18px` `arrow-square-out` | 两项各自独立拥有文字与图标共享热区：悬停显示 `Grab` 指针且**仅在当前悬停项文字下方**显示 `1px`（偏移 `2px`）同色下划线；点击左项在默认浏览器打开 `https://github.com/weiyunjun/cueseeker/blob/main/LICENSE`，点击右项打开 `https://github.com/weiyunjun/cueseeker/blob/main/THIRD_PARTY_LICENSES.md` |

## 3. 内置纯矢量图标与光学比例

- 新增 5 个应用内置本地单色矢量图标，自动跟随浅色与深色模式下的控件文字/图标颜色染色：
  1. 描边图标：`envelope-simple`（`21px`）、`arrow-square-out`（`18px`），严格遵循 `Icon Registry.md` 的 `256×256` 圆头圆角描边与按尺寸换算线宽规则；
  2. 实心品牌图标：`github`（`18px` 槽位）、`bilibili`（`21px` 槽位）、`x`（`21px` 槽位），采用原版实心品牌剪影且不参与描边线宽换算；其中 `bilibili` 与 `x` 在 `32×32px` 图标按钮内须预留画布内边距以收敛视觉墨迹（分别对齐约 `16px` 与 `15px` 视觉墨迹框），确保与同排 `21px` `envelope-simple` 视觉大小均衡一致。

## 4. 独立第三方开源许可文件

- 在仓库根目录新增独立的英文开源许可汇总文件 `THIRD_PARTY_LICENSES.md`（与根目录 `LICENSE` 并列），完整收录应用打包分发所包含的全部第三方音视频/网络协议运行时组件与界面矢量图标资产的名称、版本或来源、许可证名称及许可证全文。

## 5. 文本选择、无障碍与防退步边界

- **文本选择**：应用名称、项目简介、6 行左侧行标题、第 1 行右侧版本号及第 2 行状态提示文字归属分类页连续只读可选文本流；第 6 行左右两项外链文字均支持划选且单击打开各自网页，右侧 `arrow-square-out` 图标及全部按钮、图标按钮均不可起选文字。
- **键盘与手柄无障碍遍历**：`About` 右侧内容区按自上而下、同行自左向右顺序依次遍历：第 2 行更新操作按钮（`Checking…` 禁用态跳过）→ 第 3 行 `GitHub` 按钮 → 第 4 行 `GitHub Issues` 按钮 → 第 5 行 `电子邮箱` → `哔哩哔哩` → `X` 图标按钮 → 第 6 行左侧 `MIT License` 外链热区 → 右侧 `第三方许可` 外链热区。
- **防退步边界**：系统菜单栏 `About CueSeeker` 唤起与分类导航历史规则、切换应用语言实时刷新、第 2 行 `版本更新` 现有检查与跳转行为（应用内更新弹窗留待下一独立需求单处理），以及其余设置分类页均保持现有正常表现不变。

# 验收标准

1. 在默认设置窗口尺寸（`880×640`）下打开 `Settings -> About` 并依次切换简体中文、繁体中文与 English，确认三种语言下右侧页面均**不出现纵向滚动条**；顶部仅居中显示应用图标与应用名称、下方左对齐显示包含「深度链接 / 深度連結 / deep links」的项目简介，简介下方为单张无标题 6 行卡片，第 1 行右侧以 `14px` 正文字号显示纯数字版本号。
2. 观察三语切换下的文案：确认 6 行左侧标题（第 6 行英文为复数 `Licenses`）、第 6 行右侧第二项外链（`第三方许可` / `第三方授權` / `Third-Party Notices`）及第 5 行 3 个联系图标的悬停 Tooltip 均准确切换对应语言，且 `GitHub`、`GitHub Issues`、`MIT License` 在三种语言下保持英文专有名词不变。
3. 依次悬停并点击第 3 至第 6 行右侧控件：
   - 点击 `GitHub`（带实心猫头图标）与 `GitHub Issues`（无图标纯文字按钮）分别在默认浏览器打开仓库主页与 Issues 页面；
   - 悬停第 5 行三个图标按钮满 `1s` 分别显示对应语言 Tooltip，且信封、小电视与 X 三个矢量图标在浅色/深色模式下染色清晰、视觉大小一致；点击依次拉起默认邮箱客户端（收件人为 `shanmoweiyunjun@gmail.com`）、打开指定哔哩哔哩主页与 X 主页；
   - 第 6 行右侧左 `MIT License`、右 `第三方许可` 两项并排且各自独立响应：悬停任一项的文字或 `arrow-square-out` 图标时呈现手型指针且仅该项文字下方出现 `1px` 同色下划线，点击分别打开仓库 `LICENSE` 与根目录 `THIRD_PARTY_LICENSES.md` 页面。
4. 在 `About` 页测试鼠标划选文字与按 `Tab` / `Shift + Tab` 无障碍遍历：确认只读文本与两项外链文字可正常划选复制、按钮与外链右侧图标起手拖动不起选文字，且无障碍外圈光圈按第 2 行至第 6 行可交互控件（第 5、6 行均自左向右）顺序完整遍历并可通过回车/空格触发。
