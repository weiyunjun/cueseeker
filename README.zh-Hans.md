<p align="center">
  <img src="assets/brand/logo.png" alt="字幕求索" width="120">
</p>

<h1 align="center">字幕求索</h1>

<p align="center">
  <a href="https://github.com/weiyunjun/cueseeker/releases"><img src="https://img.shields.io/github/v/release/weiyunjun/cueseeker?logo=github" alt="Release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple&logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-555555" alt="Apple Silicon">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/weiyunjun/cueseeker" alt="License"></a>
</p>

<p align="center">
  <a href="README.md">English</a> | 简体中文 | <a href="README.zh-Hant.md">繁體中文</a>
</p>

<p align="center">
  <a href="https://github.com/weiyunjun/cueseeker/releases">下载最新版</a> | <a href="https://github.com/weiyunjun/cueseeker/issues">问题反馈</a>
</p>

## 项目简介
字幕求索是一个以搜索字幕、队列播放字幕为核心的、全功能离线可用的效率工具，为复杂格式字幕（ASS/SSA）深度优化，支持多种便捷交互操作，支持深度链接，适合语言学习、知识管理等场景。

## 目录

- [系统要求](#系统要求)
- [核心功能与交互](#核心功能与交互)
- [支持特性](#支持特性)
- [快速上手](#快速上手)
- [从源码构建](#从源码构建)
- [致谢](#致谢)
- [第三方依赖](#第三方依赖)
- [开源协议](#开源协议)

## 系统要求
macOS 13+，仅支持 Apple Silicon。

## 核心功能与交互

**高速搜索**：全库搜索字幕内容。实测返回 78000 条结果约 650 ms（完全加载搜索结果时间，测试环境：`M4 MacBook Air + macOS 15.5`）。

<img src="assets/screenshots/search.png" alt="高速搜索" width="720">

**队列播放**：点击搜索结果或摘录集中的台词，自动进入包含完整列表的队列播放。提供自动暂停与自动切换的选项，可全自动播放台词内容，也可以查看台词前后内容。

<img src="assets/screenshots/queue-playback.png" alt="队列播放" width="460">

**表格批量操作**：批量导出台词为 Anki 卡片、批量复制表格内容、批量复制台词深度链接。

<img src="assets/screenshots/batch-actions.png" alt="表格批量操作" width="720">

**台词卷轴**：观看视频时，查看和操作当前台词或队列台词。

<img src="assets/screenshots/playback-overlay.png" alt="台词卷轴" width="720">

**长截图**：播放页内所见即所得，快速拼接包含台词的长图。

<img src="assets/screenshots/collage.png" alt="长截图" width="720">

**命令面板**：观看视频时也可以轻松搜索、回到最近视频或最近摘录集进度。

<img src="assets/screenshots/command-panel.png" alt="命令面板" width="480">

**摘录集**：摘录台词，方便回顾。

**深度链接**：支持台词与搜索词的深度链接，点击链接即可查看结果。

**快捷键**：覆盖大部分操作，全部支持键盘改键。

**任务管理**：独立任务面板，查看索引进度、Anki 导出进度与历史日志。

<p>
  <img src="assets/screenshots/task-panel-1.png" alt="任务管理1" width="400">&nbsp;&nbsp;<img src="assets/screenshots/task-panel-2.png" alt="任务管理2" width="400">
</p>

## 支持特性

| 类别 | 详情 |
| :--- | :--- |
| 运行方式 | 全功能离线可用，不发送任何数据 |
| 支持目录 | 本地文件夹、WebDAV、SMB、FTP、NFS |
| 外挂字幕 | ASS、SSA、SRT、VTT（仅支持外挂字幕，不支持内封字幕） |
| 字幕深度适配 | 1. 自动聚合同一时间轴的多条台词，方便对照原文和翻译<br>2. 索引时分组判断不同 Style 的语言，准确率高并提供语言筛选台词功能<br>3. 索引阶段根据时间轴和出现在屏幕的位置关系，重排 ASS / SSA 字幕顺序，方便阅读<br>4. 索引过滤纯特效内容<br>5. 分段加载字幕保证高速切换时流畅显示<br>6. SRT、VTT 字幕样式设置 |
| 视频格式 | MKV, MP4, WebM, MOV, AVI, FLV, TS, M2TS, MTS, M4V<br>RMVB, RM, WMV, MPG, MPEG, VOB, ASF, F4V, OGV, 3GP |
| HDR 支持 | HDR10、HDR10+、HLG、杜比视界 |
| 筛选 | 1. 根据时长、字符数、台词语言、观看状态、文件夹筛选台词<br>2. 实时查看每个选项的数量 |
| 排序 | 1. 搜索支持默认、时长、字符数排序<br>2. 媒体库支持默认、入库时间、视频数量、字幕数量排序<br>3. 摘录集支持编辑时间、创建时间排序<br>4. 摘录集台词支持添加时间、时长、字符数量排序 |
| 媒体库 | 1. 以文件夹为单位，索引阶段自动生成视频封面<br>2. 支持搜索文件夹<br>3. 支持查看文件夹、视频和字幕详情 |
| 播放 | 1. 从媒体库、最近视频、文件入口观看视频，才会记录播放进度<br>2. 支持手动修改播放状态，灵活管理 |
| 无障碍与手柄支持 | 1. 完整支持键盘无障碍功能<br>2. 完整支持手柄无障碍功能（目前仅支持 DS5 手柄，后续更新支持更多手柄） |

## 快速上手

### 1. 添加并索引文件夹
- 将本地或远程文件夹加入媒体库后会自动索引；目录文件变动或修改字幕后，再次索引即可更新。
- 每个文件夹仅统计并匹配本层内的视频与外挂字幕（不统计子文件夹）；所有包含有效内容的文件夹会在 `Library` 中以同一层级平铺呈现。
- 命名匹配与排序：去掉最多 2 级后缀后名称完全相同即可配对（例如 `It's MyGO!!!!![01].mp4` 可匹配 `It's MyGO!!!!![01].scjp.ass` 或 `It's MyGO!!!!![01].srt`）。随后根据已配对的文件名自动进行分组排序（按数字和字母从小到大排序）。

### 2. 常用入口
- 播放中按 `Enter` 打开播放浮层。
- 播放中按 `K` 打开命令面板。

### 3. 深度链接
- 搜索关键词：`cueseeker://search?q=${keyword}`。
- 播放字幕：`cueseeker://cue?id=${CueID}`。可以通过菜单项的复制台词深度链接、菜单项的复制台词组深度链接、批量模式下复制深度链接获得。

## 从源码构建

前置要求：macOS 13+（Apple Silicon）、Xcode 16+ / Command Line Tools、系统自带 `python3`。

```bash
# 1. 构建媒体运行时（仅首次需要）
./scripts/build_macos_media_runtime.sh

# 2. 本地运行
cd apps/macos-native && swift run CueSeeker

# 3. 打包独立应用（产物位于 .build/distribution/CueSeeker.app）
./scripts/package_macos_app.sh
```

## 致谢

- **字幕组和汉化组**：因为有大家的努力，这个项目才有了构建的可能和维护的意义。
- **哔哩哔哩 It's MyGO!!!!! & Ave Mujica 二创社区**：我喜欢 MyGO，还有大家！
- **暗喻幻想**：谢谢你带给我的美好回忆，我仍然被困在 2024 年的那个秋天。
- **我的家人**：感谢开发旅程中的鼓励与支持。
- **[shadcn/ui](https://ui.shadcn.com/)**：简洁、优雅的开源UI组件库。

## 第三方依赖

- **音视频与字幕**：[FFmpeg](https://ffmpeg.org/)、[libass](https://github.com/libass/libass)、[libplacebo](https://code.videolan.org/videolan/libplacebo)、[dav1d](https://code.videolan.org/videolan/dav1d)、[LAME](https://lame.sourceforge.io/)
- **网络协议**：[libsmb2](https://github.com/sahlberg/libsmb2)、[libnfs](https://github.com/sahlberg/libnfs)
- **图标**：[Phosphor Icons](https://phosphoricons.com/)

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
