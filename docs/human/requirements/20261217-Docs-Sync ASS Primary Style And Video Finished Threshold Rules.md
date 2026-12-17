# 版本

main

# 关联设计

- docs/human/design/data/Cue Parsing.md
- docs/human/design/data/Data.md
- docs/human/design/workbench/Library and File.md
- docs/human/design/Design Index.md

# 需求描述

将已落地但此前仅留存于历史需求单的「ASS 主样式（Primary Style）与字幕播放结束数据提取」及「视频已看完（`Finished`）判定点」现行规则补录进设计文档正册，统一单点真值与交叉引用：

1. 在 `docs/human/design/data/Cue Parsing.md` 补充索引阶段的 `Primary Style` 判定与字幕播放结束数据提取规则。
2. 在 `docs/human/design/data/Data.md` 为索引流程中的「播放结束数据」补齐指向 `Cue Parsing.md` 的交叉引用。
3. 在 `docs/human/design/workbench/Library and File.md` 观看状态章节补充基于播放结束数据与视频时长的 `Finished` 完播判定点规则。
4. 在 `docs/human/design/Design Index.md` 的 `Cue Parsing.md` 职责摘要中补充对应索引词条。

## 防退步与不改动边界

1. 本需求为纯设计文档补齐，不改动任何应用逻辑、界面表现与数据库结构。
2. 不改动既有历史需求单与其他无关设计章节。

# 验收标准

1. 上述 4 份设计文档均按获批正文完成更新，索引阶段数据提取与播放端 `Finished` 判定分别归位至单一权威文档，无跨文件重复抄录。
2. 补录规则与现行实现完全一致，且仓库内未改动任何业务代码或非目标文档。
