import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
@MainActor
struct FileDetailDialogTests {
    @Test
    func fileDetailDialogSessionProperties() {
        let videoInfo = FileDetailVideoInfo(
            path: "/path/to/video.mkv",
            name: "video.mkv",
            fileSize: 1024 * 1024 * 100,
            duration: 120.0,
            videoWidth: 1920,
            videoHeight: 1080,
            frameRate: 23.976,
            videoCodec: "hevc",
            audioTracks: [],
            subtitles: [],
            createdAt: nil,
            modifiedAt: nil
        )

        let session = FileDetailDialogSession(kind: .video(videoInfo))
        #expect(session.fileName == "video.mkv")
        #expect(session.icon == .video)

        let subtitleInfo = FileDetailSubtitleInfo(
            path: "/path/to/sub.ass",
            name: "sub.ass",
            fileSize: 5000,
            format: .ass,
            encoding: "UTF-8",
            cueCount: 42,
            associatedVideoPath: "/path/to/video.mkv",
            createdAt: nil,
            modifiedAt: nil
        )

        let subSession = FileDetailDialogSession(kind: .subtitle(subtitleInfo))
        #expect(subSession.dialogTitle == L("file_detail.title"))
        #expect(subSession.fileName == "sub.ass")
        #expect(subSession.icon == .subtitles)

        let localFolderInfo = FileDetailFolderInfo(
            path: "/Media/Anime",
            name: "Anime",
            isRootFolder: true,
            folderCount: 3,
            videoCount: 24,
            subtitleCount: 48,
            addedAt: nil,
            updatedAt: nil
        )
        let localFolderSession = FileDetailDialogSession(kind: .folder(localFolderInfo))
        #expect(localFolderSession.dialogTitle == L("file_detail.folder_title"))
        #expect(localFolderSession.fileName == "Anime")
        #expect(localFolderSession.icon == .folder)

        let networkFolderInfo = FileDetailFolderInfo(
            path: "smb://nas.local/Media/Anime",
            name: "Anime",
            isRootFolder: true,
            folderCount: 1,
            videoCount: 12,
            subtitleCount: 12,
            addedAt: nil,
            updatedAt: nil
        )
        let networkFolderSession = FileDetailDialogSession(kind: .folder(networkFolderInfo))
        #expect(networkFolderSession.dialogTitle == L("file_detail.folder_title"))
        #expect(networkFolderSession.fileName == "Anime")
        #expect(networkFolderSession.icon == .folderSmb)
    }

    @Test
    func folderDetailDialogSessionAndLocalization() {
        defer {
            AppLocalization.apply(.english)
        }

        AppLocalization.apply(.english)
        #expect(L("file_detail.folder_title") == "Folder Info")
        #expect(L("file_detail.section.folder_info") == "Folder Info")
        #expect(L("file_detail.section.index_info") == "Index Info")
        #expect(L("file_detail.folder_count") == "Subfolder Count")
        #expect(L("task_detail.folder_count") == "Folder Count")
        #expect(L("file_detail.video_count") == "Video Count")
        #expect(L("file_detail.subtitle_count") == "Subtitle Count")
        #expect(L("file_detail.added") == "Added")
        #expect(L("file_detail.updated") == "Updated")
        #expect(L("file_detail.subtitles") == "Associated Subtitles")
        #expect(L("file_detail.associated_video") == "Associated Video")
        #expect(L("file_detail.raw_lines") == "Raw Cues")
        #expect(L("file_detail.valid_lines") == "Valid Cues")
        #expect(L("task_detail.indexed_subtitles") == "Subtitle Count")

        AppLocalization.apply(.simplifiedChinese)
        #expect(L("file_detail.get_info") == "查看详情")
        #expect(L("file_detail.folder_title") == "文件夹详情")
        #expect(L("file_detail.section.folder_info") == "文件夹信息")
        #expect(L("file_detail.section.index_info") == "索引信息")
        #expect(L("file_detail.folder_count") == "子文件夹数量")
        #expect(L("task_detail.folder_count") == "文件夹数量")
        #expect(L("file_detail.video_count") == "视频数量")
        #expect(L("file_detail.subtitle_count") == "字幕数量")
        #expect(L("file_detail.path") == "位置")
        #expect(L("file_detail.added") == "添加时间")
        #expect(L("file_detail.updated") == "更新时间")
        #expect(L("file_detail.subtitles") == "关联字幕")
        #expect(L("file_detail.associated_video") == "关联视频")
        #expect(L("file_detail.raw_lines") == "原始台词数")
        #expect(L("file_detail.valid_lines") == "有效台词数")
        #expect(L("task_detail.indexed_subtitles") == "字幕数量")

        AppLocalization.apply(.traditionalChinese)
        #expect(L("file_detail.get_info") == "查看詳情")
        #expect(L("file_detail.folder_title") == "資料夾詳情")
        #expect(L("file_detail.section.folder_info") == "資料夾資訊")
        #expect(L("file_detail.section.index_info") == "索引資訊")
        #expect(L("file_detail.folder_count") == "子資料夾數量")
        #expect(L("task_detail.folder_count") == "資料夾數量")
        #expect(L("file_detail.video_count") == "影片數量")
        #expect(L("file_detail.subtitle_count") == "字幕數量")
        #expect(L("file_detail.path") == "位置")
        #expect(L("file_detail.added") == "加入時間")
        #expect(L("file_detail.updated") == "更新時間")
        #expect(L("file_detail.subtitles") == "關聯字幕")
        #expect(L("file_detail.associated_video") == "關聯影片")
        #expect(L("file_detail.raw_lines") == "原始台詞數")
        #expect(L("file_detail.valid_lines") == "有效台詞數")
        #expect(L("task_detail.indexed_subtitles") == "字幕數量")
    }

    @Test
    func formattingHelpers() {
        #expect(MediaDetailFormatter.resolutionText(width: 1920, height: 1080) == "1920 × 1080")
        #expect(MediaDetailFormatter.resolutionText(width: nil, height: 1080) == "-")

        #expect(MediaDetailFormatter.bitDepthText(8) == "8 bit")
        #expect(MediaDetailFormatter.bitDepthText(10) == "10 bit")
        #expect(MediaDetailFormatter.bitDepthText(nil) == "-")

        defer {
            AppLocalization.apply(.english)
        }
        AppLocalization.apply(.english)
        #expect(MediaDetailFormatter.pixelFormatText("yuv420p") == "YUV 4:2:0")
        #expect(MediaDetailFormatter.pixelFormatText("yuv420p10le") == "YUV 4:2:0")
        #expect(MediaDetailFormatter.pixelFormatText("yuv422p10le") == "YUV 4:2:2")
        #expect(MediaDetailFormatter.pixelFormatText("yuv444p") == "YUV 4:4:4")
        #expect(MediaDetailFormatter.pixelFormatText("rgb24") == "RGB")
        #expect(MediaDetailFormatter.pixelFormatText(nil) == "-")

        #expect(MediaDetailFormatter.channelsText(1, locale: AppLocalization.locale) == "Mono (1.0)")
        #expect(MediaDetailFormatter.channelsText(2, locale: AppLocalization.locale) == "Stereo (2.0)")
        #expect(MediaDetailFormatter.channelsText(6, locale: AppLocalization.locale) == "Surround (5.1)")
        #expect(MediaDetailFormatter.channelsText(8, locale: AppLocalization.locale) == "Surround (7.1)")
        #expect(MediaDetailFormatter.channelsText(nil, locale: AppLocalization.locale) == nil)

        #expect(MediaDetailFormatter.sampleRateText(48_000) == "48 kHz")
        #expect(MediaDetailFormatter.sampleRateText(44_100) == "44.1 kHz")
        #expect(MediaDetailFormatter.sampleRateText(22_050) == "22.05 kHz")
        #expect(MediaDetailFormatter.sampleRateText(nil) == nil)

        #expect(MediaDetailFormatter.frameRateText(23.9760239) == "23.976 fps")
        #expect(MediaDetailFormatter.frameRateText(29.97) == "29.97 fps")
        #expect(MediaDetailFormatter.frameRateText(24.0) == "24 fps")

        #expect(MediaDetailFormatter.durationText(1422) == "23:42")
        #expect(MediaDetailFormatter.durationText(3661) == "01:01:01")

        #expect(MediaDetailFormatter.bitrateText(fileSize: 831_660_000, duration: 1422) == "4.68 Mbps")
        #expect(MediaDetailFormatter.bitrateText(fileSize: 500_000, duration: 5.0) == "800 kbps")

        #expect(MediaDetailFormatter.audioBitDepthText(24) == "24 bit")
        #expect(MediaDetailFormatter.audioBitDepthText(nil) == nil)
        #expect(MediaDetailFormatter.audioBitDepthText(0) == nil)

        #expect(MediaDetailFormatter.languageText("eng", locale: AppLocalization.locale) == "English")
        #expect(MediaDetailFormatter.languageText("jpn", locale: AppLocalization.locale) == "Japanese")

        AppLocalization.apply(.simplifiedChinese)
        #expect(MediaDetailFormatter.languageText("eng", locale: AppLocalization.locale) == "英语")
        #expect(MediaDetailFormatter.languageText("jpn", locale: AppLocalization.locale) == "日语")
        #expect(MediaDetailFormatter.channelsText(1, locale: AppLocalization.locale) == "单声道 (1.0)")
        #expect(MediaDetailFormatter.channelsText(2, locale: AppLocalization.locale) == "立体声 (2.0)")
        #expect(MediaDetailFormatter.channelsText(6, locale: AppLocalization.locale) == "环绕声 (5.1)")
        #expect(MediaDetailFormatter.channelsText(8, locale: AppLocalization.locale) == "环绕声 (7.1)")

        AppLocalization.apply(.traditionalChinese)
        #expect(MediaDetailFormatter.channelsText(1, locale: AppLocalization.locale) == "單聲道 (1.0)")
        #expect(MediaDetailFormatter.channelsText(2, locale: AppLocalization.locale) == "立體聲 (2.0)")
        #expect(MediaDetailFormatter.channelsText(6, locale: AppLocalization.locale) == "環繞聲 (5.1)")
        #expect(MediaDetailFormatter.channelsText(8, locale: AppLocalization.locale) == "環繞聲 (7.1)")
        AppLocalization.apply(.english)

        // 1000-based decimal file size formatting aligned with File cards
        #expect(MediaDetailFormatter.fileSizeText(100_000_000) == "100.00 MB")
        #expect(MediaDetailFormatter.fileSizeText(1_500_000_000) == "1.50 GB")
        #expect(MediaDetailFormatter.fileSizeText(0) == "0 B")

        // Centralized dictionary mappings in MediaDetailFormatter
        #expect(MediaDetailFormatter.codecText("hevc") == "HEVC / H.265")
        #expect(MediaDetailFormatter.codecText("h264") == "H.264 / AVC")
        #expect(MediaDetailFormatter.codecText("flac") == "FLAC")
        #expect(MediaDetailFormatter.codecText(nil) == "-")
        #expect(MediaDetailFormatter.audioCodecText("pcm_s16le") == "PCM")
        #expect(MediaDetailFormatter.audioCodecText("pcm_s24le") == "PCM")
        #expect(MediaDetailFormatter.audioCodecText("eac3") == "E-AC-3")
        #expect(MediaDetailFormatter.audioCodecText("ac3") == "AC-3")
        #expect(MediaDetailFormatter.audioCodecText("truehd") == "TrueHD")
        #expect(MediaDetailFormatter.audioCodecText("opus") == "Opus")
        #expect(MediaDetailFormatter.audioCodecText("vorbis") == "Vorbis")

        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.mkv") == "Matroska Video (.mkv)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.mp4") == "MPEG-4 Video (.mp4)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.webm") == "WebM Video (.webm)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.flv") == "Flash Video (.flv)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.avi") == "AVI Video (.avi)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.mov") == "QuickTime Movie (.mov)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.ts") == "MPEG Transport Stream (.ts)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.m2ts") == "BDAV MPEG-2 Transport Stream (.m2ts)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.MTS") == "AVCHD MPEG-2 Transport Stream (.mts)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.m4v") == "MPEG-4 Video (.m4v)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.rmvb") == "RealMedia Variable Bitrate (.rmvb)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.rm") == "RealMedia (.rm)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.wmv") == "Windows Media Video (.wmv)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.mpg") == "MPEG Program Stream (.mpg)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.mpeg") == "MPEG Program Stream (.mpeg)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.vob") == "DVD Video Object (.vob)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.asf") == "Advanced Systems Format (.asf)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.f4v") == "Flash MP4 Video (.f4v)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.ogv") == "Ogg Video (.ogv)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.3gp") == "3GPP Multimedia (.3gp)")
        #expect(MediaDetailFormatter.fileFormatText(path: "/Videos/ep01.ass") == "Advanced SubStation Alpha (.ass)")

        // Probed container format overrides disguised extension in File Detail Format row
        #expect(
            MediaDetailFormatter.fileFormatText(
                path: "/Videos/disguised.f4v",
                containerFormat: "flv"
            ) == "Flash Video (.flv)"
        )
        #expect(
            MediaDetailFormatter.fileFormatText(
                path: "/Videos/disguised.mp4",
                containerFormat: "mkv"
            ) == "Matroska Video (.mkv)"
        )
        #expect(
            MediaDetailFormatter.fileFormatText(
                path: "/Videos/disguised.mp4",
                containerFormat: "webm"
            ) == "WebM Video (.webm)"
        )

        // Container family resolution from FFmpeg demuxer format_name + major_brand + videoCodec
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "flv",
                majorBrand: nil,
                fallbackExtension: "f4v"
            ) == "flv"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "matroska",
                majorBrand: nil,
                fallbackExtension: "mp4"
            ) == "mkv"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "webm",
                majorBrand: nil,
                fallbackExtension: "mp4"
            ) == "webm"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "matroska,webm",
                majorBrand: nil,
                videoCodec: "vp9",
                fallbackExtension: "mp4"
            ) == "webm"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "matroska,webm",
                majorBrand: nil,
                videoCodec: "av1",
                fallbackExtension: "flv"
            ) == "webm"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "matroska,webm",
                majorBrand: nil,
                videoCodec: "hevc",
                fallbackExtension: "mp4"
            ) == "mkv"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "matroska,webm",
                majorBrand: nil,
                fallbackExtension: "webm"
            ) == "webm"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "mov,mp4,m4a,3gp,3g2,mj2",
                majorBrand: "isom",
                fallbackExtension: "mkv"
            ) == "mp4"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "mov,mp4,m4a,3gp,3g2,mj2",
                majorBrand: "qt  ",
                fallbackExtension: "mp4"
            ) == "mov"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "mov,mp4,m4a,3gp,3g2,mj2",
                majorBrand: "3gp4",
                fallbackExtension: "mp4"
            ) == "3gp"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "mov,mp4,m4a,3gp,3g2,mj2",
                majorBrand: "M4V ",
                fallbackExtension: "mp4"
            ) == "m4v"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "mpeg",
                majorBrand: nil,
                fallbackExtension: "vob"
            ) == "vob"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "mpegts",
                majorBrand: nil,
                fallbackExtension: "m2ts"
            ) == "m2ts"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "asf",
                majorBrand: nil,
                fallbackExtension: "wmv"
            ) == "wmv"
        )
        #expect(
            MediaDetailFormatter.resolvedVideoContainerExtension(
                formatName: "rm",
                majorBrand: nil,
                fallbackExtension: "rmvb"
            ) == "rmvb"
        )
        #expect(MediaDetailFormatter.codecText("h263") == "H.263")
        #expect(MediaDetailFormatter.codecText("h263p") == "H.263")
        #expect(MediaDetailFormatter.codecText("h263i") == "H.263")
        #expect(MediaDetailFormatter.codecText("flv1") == "Sorenson Spark (FLV1)")
        #expect(MediaDetailFormatter.audioCodecText("cook") == "RealAudio Cook")
        #expect(MediaDetailFormatter.audioCodecText("speex") == "Speex")

        let ghostZeroTrack = VideoAudioTrack(
            language: "jpn",
            title: nil,
            codec: "mp3",
            channels: 0,
            sampleRate: 0,
            bitDepth: nil
        )
        #expect(!ghostZeroTrack.isValidPlaybackTrack)
        let ghostUnprobedTrack = VideoAudioTrack(
            language: "jpn",
            title: nil,
            codec: "mp3",
            channels: nil,
            sampleRate: nil,
            bitDepth: nil
        )
        #expect(!ghostUnprobedTrack.isValidPlaybackTrack)

        // Empty audio tracks produce no displayable properties (so Audio #1 card is omitted)
        let emptyTrack = VideoAudioTrack(
            language: nil,
            title: nil,
            codec: "",
            channels: nil,
            sampleRate: nil,
            bitDepth: nil
        )
        #expect(MediaDetailFormatter.audioTrackProperties(for: emptyTrack, locale: Locale(identifier: "en_US")).isEmpty)

        let validTrack = VideoAudioTrack(
            language: "jpn",
            title: "Main",
            codec: "flac",
            channels: 2,
            sampleRate: 48_000,
            bitDepth: 24
        )
        #expect(MediaDetailFormatter.audioTrackProperties(for: validTrack, locale: Locale(identifier: "en_US")).count == 6)
    }

    @Test
    func pairedFilesSwitcherSessionSelection() {
        let videoInfo = FileDetailVideoInfo(
            path: "/Videos/Show/[SubGroup] Long Episode Title - 01 [1080p].mkv",
            name: "[SubGroup] Long Episode Title - 01 [1080p].mkv",
            fileSize: 1024 * 1024 * 800,
            duration: 1450.0,
            videoWidth: 1920,
            videoHeight: 1080,
            frameRate: 23.976,
            videoCodec: "hevc",
            videoBitDepth: 10,
            videoPixelFormat: "yuv420p10le",
            containerFormat: "mkv",
            audioTracks: [],
            subtitles: [
                VideoSubtitle(subtitleFileID: 1, subtitlePath: "/Videos/Show/Ep01.chs.ass", format: .ass),
                VideoSubtitle(subtitleFileID: 2, subtitlePath: "/Videos/Show/Ep01.jpn.srt", format: .srt)
            ],
            createdAt: nil,
            modifiedAt: nil
        )
        let sub1 = FileDetailSubtitleInfo(
            path: "/Videos/Show/Ep01.chs.ass",
            name: "Ep01.chs.ass",
            fileSize: 64_000,
            format: .ass,
            encoding: "UTF-8",
            cueCount: 320,
            rawCueCount: 360,
            associatedVideoPath: videoInfo.path,
            createdAt: nil,
            modifiedAt: nil
        )
        let sub2 = FileDetailSubtitleInfo(
            path: "/Videos/Show/Ep01.jpn.srt",
            name: "Ep01.jpn.srt",
            fileSize: 28_000,
            format: .srt,
            encoding: "UTF-8",
            cueCount: 310,
            rawCueCount: 310,
            associatedVideoPath: videoInfo.path,
            createdAt: nil,
            modifiedAt: nil
        )

        let pairedItems: [FileDetailPairedItem] = [
            .video(videoInfo),
            .subtitle(sub1),
            .subtitle(sub2)
        ]

        let session = FileDetailDialogSession(pairedItems: pairedItems, initialSelectedIndex: 1)
        #expect(session.isFileDetail)
        #expect(session.selectedIndex == 1)
        #expect(session.fileName == "Ep01.chs.ass")
        #expect(session.icon == .subtitles)
        #expect(session.kind == .subtitle(sub1))

        session.selectItem(at: 0)
        #expect(session.selectedIndex == 0)
        #expect(session.fileName == videoInfo.name)
        #expect(session.icon == .video)
        #expect(session.kind == .video(videoInfo))

        session.selectItem(at: 2)
        #expect(session.selectedIndex == 2)
        #expect(session.fileName == "Ep01.jpn.srt")
        #expect(session.icon == .subtitles)
        #expect(session.kind == .subtitle(sub2))

        // Out-of-bounds index is ignored and keeps the frozen snapshot selection
        session.selectItem(at: 99)
        #expect(session.selectedIndex == 2)
    }

    @Test
    func hdrPropertyItemsAndLocalizationBundlesSwitchCleanly() {
        let hdr = VideoHDRMetadata(
            standards: [.dolbyVision, .hlg],
            dolbyVisionProfile: 8,
            dolbyVisionCompatibilityID: 4,
            colorPrimaries: "bt2020",
            transferFunction: "arib-std-b67",
            masteringDisplayPrimaries: nil,
            masteringDisplayMinLuminance: nil,
            masteringDisplayMaxLuminance: nil,
            maxCLL: 0,
            maxFALL: 185
        )
        let enItems = MediaDetailFormatter.hdrProperties(for: hdr, locale: Locale(identifier: "en"))
        #expect(enItems.map(\.labelKey) == [
            "file_detail.hdr",
            "file_detail.color_primaries",
            "file_detail.transfer_function",
            "file_detail.max_fall"
        ])
        #expect(enItems.first?.value == "Dolby Vision (Profile 8.4) / HLG")

        let zhHansItems = MediaDetailFormatter.hdrProperties(for: hdr, locale: Locale(identifier: "zh-Hans"))
        #expect(zhHansItems.first?.value == "杜比视界 (Profile 8.4) / HLG")

        let zhHantItems = MediaDetailFormatter.hdrProperties(for: hdr, locale: Locale(identifier: "zh-Hant"))
        #expect(zhHantItems.first?.value == "杜比視界 (Profile 8.4) / HLG")

        #expect(MediaDetailFormatter.hdrProperties(for: nil, locale: AppLocalization.locale).isEmpty)

        let enBundle = AppLocalization.bundle(for: .english)
        let hansBundle = AppLocalization.bundle(for: .simplifiedChinese)
        let hantBundle = AppLocalization.bundle(for: .traditionalChinese)

        let expectedTranslations: [(String, String, String, String)] = [
            ("file_detail.hdr", "HDR", "HDR", "HDR"),
            ("file_detail.color_primaries", "Color Primaries", "色域", "色域"),
            ("file_detail.transfer_function", "Transfer Function", "传递曲线", "傳遞曲線"),
            ("file_detail.mastering_display", "Mastering Display", "母带显示", "母帶顯示"),
            ("file_detail.max_cll", "MaxCLL", "MaxCLL", "MaxCLL"),
            ("file_detail.max_fall", "MaxFALL", "MaxFALL", "MaxFALL")
        ]
        for (key, en, hans, hant) in expectedTranslations {
            #expect(enBundle.localizedString(forKey: key, value: key, table: nil) == en)
            #expect(hansBundle.localizedString(forKey: key, value: key, table: nil) == hans)
            #expect(hantBundle.localizedString(forKey: key, value: key, table: nil) == hant)
        }
    }

    @Test
    func renameDialogInfoCardLocalizationAndSessionState() throws {
        defer {
            AppLocalization.apply(.english)
        }

        let enBundle = AppLocalization.bundle(for: .english)
        let hansBundle = AppLocalization.bundle(for: .simplifiedChinese)
        let hantBundle = AppLocalization.bundle(for: .traditionalChinese)

        let expectedCopy: [(String, String, String, String)] = [
            ("file_detail.folder_count", "Subfolder Count", "子文件夹数量", "子資料夾數量"),
            ("task_detail.folder_count", "Folder Count", "文件夹数量", "資料夾數量"),
            ("rename.section.file_info", "File Info", "文件信息", "檔案資訊"),
            ("rename.extensions", "Extensions", "后缀名", "副檔名"),
            ("rename.folder_path", "Folder Path", "文件夹路径", "資料夾路徑"),
            (
                "rename.hint.folder",
                "This modifies the actual folder name in its source location.",
                "此操作会直接修改源位置中的真实文件夹名称",
                "此操作會直接修改來源位置中的真實資料夾名稱"
            ),
            (
                "rename.hint.files",
                "This modifies the actual file names of the video and paired subtitles.",
                "此操作会同步修改源位置中视频与配对字幕的真实文件名",
                "此操作會同步修改來源位置中影片與配對字幕的真實檔案名稱"
            )
        ]
        for (key, en, hans, hant) in expectedCopy {
            #expect(enBundle.localizedString(forKey: key, value: key, table: nil) == en)
            #expect(hansBundle.localizedString(forKey: key, value: key, table: nil) == hans)
            #expect(hantBundle.localizedString(forKey: key, value: key, table: nil) == hant)
        }

        // Rename Files info card: Current Name, Extensions (video + subtitles order), decoded Folder Path, counts.
        let remoteObject = IndexedContentObject(
            id: 1,
            displayTitle: "Show - 01",
            videoPath: "http://nas.local:8080/Media/%E5%8A%A8%E7%94%BB/Episode%2001.5.mp4",
            videoName: "Episode 01.5.mp4",
            subtitles: [
                IndexedContentSubtitle(
                    id: 10,
                    path: "http://nas.local:8080/Media/%E5%8A%A8%E7%94%BB/Episode%2001.5.ass",
                    name: "Episode 01.5.ass"
                ),
                IndexedContentSubtitle(
                    id: 11,
                    path: "http://nas.local:8080/Media/%E5%8A%A8%E7%94%BB/Episode%2001.6.srt",
                    name: "Episode 01.6.srt"
                )
            ]
        )
        let filesSession = try #require(LibraryRenameSession(object: remoteObject))
        #expect(
            filesSession.info == .files(
                currentName: "Episode 01",
                extensions: ".5.mp4, .5.ass, .6.srt",
                folderPath: "http://nas.local:8080/Media/动画",
                videoCount: 1,
                subtitleCount: 2
            )
        )

        // Validation error appears on submit, survives language switch with re-localization,
        // does not clear on no-op assignment, and clears immediately when text actually changes.
        AppLocalization.apply(.english)
        #expect(filesSession.validationError == nil)
        #expect(filesSession.validationMessage == nil)
        #expect(filesSession.hintMessage == "This modifies the actual file names of the video and paired subtitles.")

        #expect(!filesSession.validate())
        #expect(filesSession.validationError == .unchanged)
        #expect(filesSession.validationMessage == "The name is unchanged")

        // No-op assignment keeps the active error.
        let unchangedValue = filesSession.newName
        filesSession.newName = unchangedValue
        #expect(filesSession.validationError == .unchanged)

        // Switching language re-localizes the stored error without clearing or re-validating.
        AppLocalization.apply(.simplifiedChinese)
        #expect(filesSession.validationError == .unchanged)
        #expect(filesSession.validationMessage == "名称未改变")
        #expect(filesSession.hintMessage == "此操作会同步修改源位置中视频与配对字幕的真实文件名")

        // Any actual text edit clears the error immediately without live re-validation.
        filesSession.newName = "   "
        #expect(filesSession.validationError == nil)
        #expect(filesSession.validationMessage == nil)

        // Next submit validates the edited value; invalid characters re-localize across languages.
        #expect(!filesSession.validate())
        #expect(filesSession.validationError == .empty)
        #expect(filesSession.validationMessage == "请输入名称")

        filesSession.newName = "bad/name"
        #expect(filesSession.validationError == nil)
        #expect(!filesSession.validate())
        #expect(filesSession.validationError == .invalid)
        AppLocalization.apply(.traditionalChinese)
        #expect(filesSession.validationError == .invalid)
        #expect(filesSession.validationMessage == L("rename.validation.invalid"))

        filesSession.newName = "Episode 02"
        #expect(filesSession.validationError == nil)
        #expect(filesSession.validate())
        #expect(filesSession.validationError == nil)
    }

    @Test
    func renameFolderSessionMatchesFolderDetailCountsForRootAndSubfolder() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CueSeekerRenameInfoTests-\(UUID().uuidString)")
        let subA = root.appendingPathComponent("Season 1")
        let subB = root.appendingPathComponent("Season 2")
        let databaseURL = root.appendingPathComponent("index.sqlite")
        try FileManager.default.createDirectory(at: subA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: subB, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let srt = "1\n00:00:01,000 --> 00:00:02,000\nHello\n"
        try Data("v".utf8).write(to: subA.appendingPathComponent("EP01.mkv"))
        try srt.write(to: subA.appendingPathComponent("EP01.srt"), atomically: true, encoding: .utf8)
        try srt.write(to: subA.appendingPathComponent("EP01.ja.srt"), atomically: true, encoding: .utf8)
        try Data("v".utf8).write(to: subB.appendingPathComponent("EP02.mkv"))
        try srt.write(to: subB.appendingPathComponent("EP02.srt"), atomically: true, encoding: .utf8)

        try DatabaseBootstrap.prepare(at: databaseURL)
        let indexingDB = try IndexingDatabase(path: databaseURL)
        let result = try SubtitleIndexer().index(folder: root, into: indexingDB)
        let libraryDB = try LibraryDatabase(path: databaseURL)
        try libraryDB.refreshPresentationAfterIndexedContentChange(
            affectedFolderPaths: Set(result.affectedFolderPaths)
        )

        let store = LibraryStore(
            userDefaults: UserDefaults(suiteName: "CueSeekerRenameInfoTests-\(UUID().uuidString)"),
            libraryDatabase: libraryDB
        )

        // Root folder rename info matches Folder Info counts (2 subfolders, 2 videos, 3 subtitles).
        store.dialogs.requestRootFolderRename(root)
        let rootSession = try #require(store.renameSession)
        let expectedRootDetail = try libraryDB.fileDetailFolderInfo(
            for: MediaFolderPathMatching.normalizedFolderPath(root.path),
            name: IndexingStore.displayName(for: root),
            isRootFolder: true
        )
        #expect(
            rootSession.info == .folder(
                path: RemoteAddressParser.decodedDisplayAddress(expectedRootDetail.path),
                subfolderCount: expectedRootDetail.folderCount,
                videoCount: expectedRootDetail.videoCount,
                subtitleCount: expectedRootDetail.subtitleCount
            )
        )
        #expect(expectedRootDetail.folderCount == 2)
        #expect(expectedRootDetail.videoCount == 2)
        #expect(expectedRootDetail.subtitleCount == 3)

        // Subfolder rename info matches Folder Info single-level counts (0 subfolders, 1 video, 2 subtitles).
        let subfolder = IndexedContentFolder(id: 1, relativePath: "Season 1", folderPath: subA.path)
        store.dialogs.requestFolderRename(subfolder)
        let subSession = try #require(store.renameSession)
        let expectedSubDetail = try libraryDB.fileDetailFolderInfo(
            for: MediaFolderPathMatching.normalizedFolderPath(subA.path),
            name: "Season 1",
            isRootFolder: false
        )
        #expect(
            subSession.info == .folder(
                path: RemoteAddressParser.decodedDisplayAddress(expectedSubDetail.path),
                subfolderCount: expectedSubDetail.folderCount,
                videoCount: expectedSubDetail.videoCount,
                subtitleCount: expectedSubDetail.subtitleCount
            )
        )
        #expect(expectedSubDetail.folderCount == 0)
        #expect(expectedSubDetail.videoCount == 1)
        #expect(expectedSubDetail.subtitleCount == 2)

        // Remote folder path is decoded for display.
        let remoteFolder = IndexedContentFolder(
            id: 2,
            relativePath: "动画",
            folderPath: "http://nas.local:8080/Media/%E5%8A%A8%E7%94%BB"
        )
        let remoteSession = LibraryRenameSession(folder: remoteFolder)
        #expect(
            remoteSession.info == .folder(
                path: "http://nas.local:8080/Media/动画",
                subfolderCount: 0,
                videoCount: 0,
                subtitleCount: 0
            )
        )
    }

    @Test
    func requestFolderDetailMatchesRootVsSubfolderCaliberAndCloseSyncsDialogLayer() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CueSeekerFolderDetailCaliberTests-\(UUID().uuidString)", isDirectory: true)
        let sub = root.appendingPathComponent("Season 1", isDirectory: true)
        let databaseURL = root.appendingPathComponent("index.sqlite")
        let suiteName = "CueSeekerFolderDetailCaliberTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults.temporary(suiteName: suiteName))
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomainAndPlist(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }

        let srt = "1\n00:00:01,000 --> 00:00:02,000\nHello\n"
        try Data("v".utf8).write(to: root.appendingPathComponent("Root01.mkv"))
        try srt.write(to: root.appendingPathComponent("Root01.srt"), atomically: true, encoding: .utf8)
        try Data("v".utf8).write(to: sub.appendingPathComponent("EP01.mkv"))
        try srt.write(to: sub.appendingPathComponent("EP01.srt"), atomically: true, encoding: .utf8)
        try srt.write(to: sub.appendingPathComponent("EP01.en.srt"), atomically: true, encoding: .utf8)

        let app = AppCoordinator(userDefaults: defaults, databaseURL: databaseURL)
        let indexingDB = try #require(app.indexingDatabase)
        let libraryDB = try #require(app.library.libraryDatabase)
        let result = try SubtitleIndexer().index(folder: root, into: indexingDB)
        try libraryDB.refreshPresentationAfterIndexedContentChange(
            affectedFolderPaths: Set(result.affectedFolderPaths)
        )
        app.indexing.selectedFolders = [root.standardizedMediaURL]

        // Matching helper recognizes root paths (with or without trailing slash) and distinguishes subfolders.
        #expect(
            LibraryStore.matchingRootFolder(
                forFolderPath: root.mediaPath + "/",
                in: app.indexing.selectedFolders
            ) == root.standardizedMediaURL
        )
        #expect(
            LibraryStore.matchingRootFolder(
                forFolderPath: sub.mediaPath,
                in: app.indexing.selectedFolders
            ) == nil
        )

        // Root folder requested from Library uses root-folder aggregate caliber (1 subfolder, 2 videos, 3 subtitles).
        app.library.requestFolderDetail(for: root.mediaPath)
        #expect(app.activeDialogAccessibilityID() == .fileDetail)
        if case .folder(let rootInfo) = app.library.fileDetailSession?.kind {
            #expect(rootInfo.isRootFolder == true)
            #expect(rootInfo.folderCount == 1)
            #expect(rootInfo.videoCount == 2)
            #expect(rootInfo.subtitleCount == 3)
        } else {
            Issue.record("Expected root folder detail session")
        }

        // Closing File Info clears the active dialog accessibility state.
        app.library.closeFileDetailDialog()
        #expect(app.library.fileDetailSession == nil)
        #expect(app.activeDialogAccessibilityID() == nil)

        // Subfolder requested from Library uses single-level caliber (0 subfolders, 1 video, 2 subtitles).
        app.library.requestFolderDetail(for: sub.mediaPath)
        #expect(app.activeDialogAccessibilityID() == .fileDetail)
        if case .folder(let subInfo) = app.library.fileDetailSession?.kind {
            #expect(subInfo.isRootFolder == false)
            #expect(subInfo.folderCount == 0)
            #expect(subInfo.videoCount == 1)
            #expect(subInfo.subtitleCount == 2)
        } else {
            Issue.record("Expected subfolder detail session")
        }
        app.library.closeFileDetailDialog()
        #expect(app.activeDialogAccessibilityID() == nil)

        // Opening File Info over a focused playback overlay converges underlying playback accessibility focus.
        app.workbenchAccessibility.setScopedFocus("playback.overlay.card", in: .playbackOverlay)
        #expect(app.workbenchAccessibility.focusedPlaybackScope == .playbackOverlay)
        app.library.requestVideoDetail(for: sub.appendingPathComponent("EP01.mkv").mediaPath)
        #expect(app.activeDialogAccessibilityID() == .fileDetail)
        #expect(app.workbenchAccessibility.focusedPlaybackScope == nil)
        app.library.closeFileDetailDialog()
        #expect(app.activeDialogAccessibilityID() == nil)
    }
}
