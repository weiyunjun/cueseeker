# 版本

main

# 关联设计

- docs/human/design/workbench/Settings and Localization.md

# 需求描述

规范后续正式版本的发布命名与产物输出：统一 GitHub Release 标题格式为 `CueSeeker vX.Y.Z`，将正式分发 DMG 安装包文件名升级为带版本号与架构标识的 `CueSeeker-X.Y.Z-arm64.dmg`，同步更新静态更新清单 `latest.json` 的默认下载地址与发布结束汇总提示，并在生成新包前清理输出目录残留的旧 DMG 文件，同时将整套发版命名约定沉淀进正式发布规范。本需求不涉及数据库结构变更。

## 1. 统一正式发布命名规范

| 发布项 | 规范格式 | 说明 |
| :--- | :--- | :--- |
| 版本标签（Git Tag） | `vX.Y.Z` | 与应用对外版本号 `X.Y.Z` 严格对应 |
| 发布标题（GitHub Release Title） | `CueSeeker vX.Y.Z` | 所有正式版本统一使用该标题格式 |
| 分发安装包（DMG 附件） | `CueSeeker-X.Y.Z-arm64.dmg` | 从应用包版本号自动推导，明确区分版本与 Apple Silicon 架构 |
| 静态更新清单附件 | `latest.json` | 文件名保持固定不变，其中 `url` 默认指向 `https://github.com/weiyunjun/cueseeker/releases/download/vX.Y.Z/CueSeeker-X.Y.Z-arm64.dmg`（仍支持通过环境变量覆盖供本地测试） |
| 挂载卷名与包内应用名 | 卷名 `CueSeeker`、应用 `CueSeeker.app` | 保持不带版本号的标准 macOS 安装盘结构 |

## 2. 正式发布流程同步调整与旧产物清理

- 在应用包编译签名完成后、制作 DMG 前即读取并校验应用包对外版本号 `X.Y.Z`（去除可选前导 `v` / `V` 并校验为合法数字点分版本号），用于统一拼装本次 DMG 文件名、标签与发布标题。
- 组装 DMG 前自动清理发布输出目录中残留的旧版 `CueSeeker*.dmg` 文件（不误删其他非 DMG 文件），确保最终输出目录中仅保留本次生成的目标 DMG，避免手动上传 Release 时误传旧包。
- 发布流程完成后的最终汇总输出新增展示本次对应的标准 `Tag`（`vX.Y.Z`）与 `Title`（`CueSeeker vX.Y.Z`），与 `DMG`、`Manifest`、`Notes` 路径一并列出，降低人工发版填错风险。
- 将上述发布标题、版本标签、DMG 文件名与固定 `latest.json` 命名规则同步写入项目发布规范文档。

## 3. 防退步与不改动边界

1. **不动已发布历史版本**：不修改、不重打 `v0.1.0`、`v0.1.1` 及现有本地分发输出目录中的历史产物（线上历史 Release 标题由维护者按需在网页端单独微调，不改历史附件文件名以免破坏旧清单链接）。
2. **兼容已安装旧版应用内在线更新**：已发布的 `v0.1.0` / `v0.1.1` 客户端通过读取 `latest.json` 中的 `url` 动态下载更新包，新命名规则不得影响旧版应用内检查更新、下载、哈希与签名校验、原地替换及自动重启流程。
3. **不改动其余逻辑**：保持两步法零空洞最高等级 DMG 压缩、签名、公证装订、`RELEASE_NOTES.md` 合成逻辑以及应用界面、业务逻辑、媒体运行时与数据库结构不变。

# 验收标准

1. **命名与清单地址校验**：基于应用包版本号模拟运行 DMG 命名、旧 DMG 清理与清单生成流程，确认输出目录中旧版 `CueSeeker*.dmg` 被清除且仅产出 `CueSeeker-X.Y.Z-arm64.dmg`；生成的 `latest.json` 中 `version` 为 `X.Y.Z`、`url` 默认指向 `https://github.com/weiyunjun/cueseeker/releases/download/vX.Y.Z/CueSeeker-X.Y.Z-arm64.dmg`、`size` 与 `sha256` 与新 DMG 完全一致（环境变量覆盖下载地址仍生效）。
2. **发布汇总与文档规范校验**：确认发布流程汇总输出同时打印 `Tag: vX.Y.Z`、`Title: CueSeeker vX.Y.Z` 及带版本号的 DMG 路径，发布流程语法检查通过；项目发布规范文档已准确记录上述命名规范且符合英文工程文档规范检查。
3. **防退步与历史隔离校验**：确认新生成 DMG 的挂载卷名仍为 `CueSeeker`、卷内仍为 `CueSeeker.app` 与应用程序目录替身、两步法零空洞压缩与临时文件自动清理保持生效，且已发布的 `v0.1.0`、`v0.1.1` 标签与本地历史分发产物保持原样未改动。
