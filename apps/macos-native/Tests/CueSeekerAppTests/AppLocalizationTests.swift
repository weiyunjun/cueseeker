import AppKit
import Combine
import CoreText
import CueSeekerCore
import Foundation
import Testing
@testable import CueSeekerApp

@Suite
struct AppLocalizationTests {
    @Test
    func eachLanguageResolvesItsOwnLocalizationBundle() {
        let expectedTitles: [AppLanguage: String] = [
            .english: "Language",
            .simplifiedChinese: "语言",
            .traditionalChinese: "語言"
        ]

        for (language, expectedTitle) in expectedTitles {
            let bundle = AppLocalization.bundle(for: language)
            #expect(
                bundle.localizedString(
                    forKey: "settings.category.language",
                    value: "",
                    table: nil
                ) == expectedTitle
            )
        }
    }

    @Test
    func followSystemResolvesToABundledLocalization() {
        let bundle = AppLocalization.bundle(for: .followSystem)
        let title = bundle.localizedString(
            forKey: "settings.category.language",
            value: "",
            table: nil
        )
        #expect(["Language", "语言", "語言"].contains(title))
    }

    @MainActor
    @Test
    func changingTheLanguagePublishesOnlyOnTheLocalizationStore() {
        withTemporaryLocalizationUserDefaults { userDefaults in
            let settings = SettingsStore(userDefaults: userDefaults)
            var settingsUpdates = 0
            var localizationUpdates = 0
            let settingsSubscription = settings.objectWillChange.sink { _ in
                settingsUpdates += 1
            }
            let localizationSubscription = settings.localization.objectWillChange.sink { _ in
                localizationUpdates += 1
            }

            settings.localization.set(.simplifiedChinese)

            // Only the localization store invalidates, so a language switch cannot
            // re-render every surface that observes SettingsStore.
            #expect(localizationUpdates == 1)
            #expect(settingsUpdates == 0)
            #expect(settings.localization.language == .simplifiedChinese)
            #expect(userDefaults.string(forKey: "appLanguage") == "zh-Hans")
            #expect(L("settings.category.language") == "语言")

            settings.localization.set(.followSystem)
            settingsSubscription.cancel()
            localizationSubscription.cancel()
        }
    }

    @MainActor
    private func withTemporaryLocalizationUserDefaults(_ body: (UserDefaults) -> Void) {
        let suiteName = "CueSeekerLocalizationTests-\(UUID().uuidString)"
        let userDefaults = UserDefaults.temporary(suiteName: suiteName)!
        defer {
            userDefaults.removePersistentDomainAndPlist(forName: suiteName)
        }

        body(userDefaults)
    }

    @Test
    func everyBundledLanguageDefinesTheSameKeys() {
        let english = localizableKeys(for: .english)

        #expect(!english.isEmpty)
        #expect(localizableKeys(for: .simplifiedChinese) == english)
        #expect(localizableKeys(for: .traditionalChinese) == english)
    }

    @Test
    func singularCountKeysDoNotContainUnresolvedFormatPlaceholders() {
        for language in [AppLanguage.english, .simplifiedChinese, .traditionalChinese] {
            let entries = localizableEntries(for: language)
            for (key, value) in entries where key.hasSuffix(".one") {
                #expect(!value.contains("%d"), "Key \(key) in \(language) should not contain %d: \(value)")
            }
        }
    }

    @Test
    func settingsDecodeSeekAndDefaultCurrentCueTrilingualCopyAndRetiredKeysRemoved() {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        #expect(en["settings.play.seek_forward_interval"] == "Seek Forward Interval")
        #expect(zhHans["settings.play.seek_forward_interval"] == "快进间隔")
        #expect(zhHant["settings.play.seek_forward_interval"] == "快轉間隔")

        #expect(en["settings.play.seek_backward_interval"] == "Seek Backward Interval")
        #expect(zhHans["settings.play.seek_backward_interval"] == "快退间隔")
        #expect(zhHant["settings.play.seek_backward_interval"] == "倒轉間隔")

        #expect(en["settings.play.default_current_cue"] == "Default Current Cue")
        #expect(zhHans["settings.play.default_current_cue"] == "默认当前台词选择")
        #expect(zhHant["settings.play.default_current_cue"] == "預設目前台詞選擇")

        #expect(en["settings.play.default_current_cue.first"] == "First Matching Cue")
        #expect(zhHans["settings.play.default_current_cue.first"] == "符合要求的第一句")
        #expect(zhHant["settings.play.default_current_cue.first"] == "符合要求的第一句")

        #expect(en["settings.play.default_current_cue.last"] == "Last Matching Cue")
        #expect(zhHans["settings.play.default_current_cue.last"] == "符合要求的最后一句")
        #expect(zhHant["settings.play.default_current_cue.last"] == "符合要求的最後一句")

        for entries in [en, zhHans, zhHant] {
            #expect(entries["settings.appearance.hdr_screenshot"] == nil)
            #expect(entries["settings.decode.auto"] == nil)
        }
    }

    @MainActor
    @Test
    func expandedContextMenuAndStaleToastTrilingualCopy() {
        defer { AppLocalization.apply(.english) }

        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        #expect(en["library.view_in_library"] == "View in Library")
        #expect(zhHans["library.view_in_library"] == "在媒体库中查看")
        #expect(zhHant["library.view_in_library"] == "在媒體庫中檢視")

        #expect(en["excerpt.view_in_excerpt"] == "Go to Excerpt List")
        #expect(zhHans["excerpt.view_in_excerpt"] == "前往摘录集")
        #expect(zhHant["excerpt.view_in_excerpt"] == "前往摘錄集")

        let toastCases: [(AppLanguage, folder: String, video: String, subtitle: String, excerptList: String)] = [
            (
                .english,
                "Folder Not in Library",
                "Video Not in Library",
                "Subtitle Not in Library",
                "Excerpt List Not in Library"
            ),
            (
                .simplifiedChinese,
                "文件夹不在媒体库中",
                "视频不在媒体库中",
                "字幕不在媒体库中",
                "摘录集不在媒体库中"
            ),
            (
                .traditionalChinese,
                "資料夾不在媒體庫中",
                "影片不在媒體庫中",
                "字幕不在媒體庫中",
                "摘錄集不在媒體庫中"
            ),
        ]

        for entry in toastCases {
            AppLocalization.apply(entry.0)
            let requests: [(ToastRequest, String)] = [
                (LibraryToastRequest.folderNotInLibrary, entry.folder),
                (LibraryToastRequest.videoNotInLibrary, entry.video),
                (LibraryToastRequest.subtitleNotInLibrary, entry.subtitle),
                (LibraryToastRequest.excerptListNotInLibrary, entry.excerptList),
            ]
            for (request, expectedMessage) in requests {
                #expect(request.message == expectedMessage)
                #expect(request.icon == .warning)
                #expect(request.duration == ToastDuration.alert)
            }
        }
    }

    @Test
    func excerptListEnglishCopyIsUnifiedAcrossAllThirteenKeysAndChineseUnchanged() {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        let expectedEnglish: [(String, String)] = [
            ("excerpt.new_list", "New Excerpt List"),
            ("excerpt.edit_list", "Edit Excerpt List"),
            ("excerpt.delete_list", "Delete Excerpt List"),
            (
                "excerpt.delete_list.message",
                "The excerpt list “%@” will be deleted. The original cues will not be deleted."
            ),
            ("excerpt.list_count.one", "1 excerpt list"),
            ("excerpt.list_count.other", "%d excerpt lists"),
            ("excerpt.list.not_found", "This excerpt list is no longer in the library."),
            (
                "excerpt.remove.message",
                "This cue will be removed from “%@”. The original cue will not be deleted."
            ),
            ("excerpt.list_name", "Excerpt List Name"),
            ("excerpt.list_name.placeholder", "Enter an excerpt list name"),
            ("excerpt.validation.name_required", "Enter an excerpt list name."),
            ("excerpt.validation.name_too_long", "Excerpt list name must be 30 characters or fewer."),
            ("excerpt.validation.name_taken", "An excerpt list with this name already exists."),
        ]
        #expect(expectedEnglish.count == 13)
        for (key, value) in expectedEnglish {
            #expect(en[key] == value, "Unexpected en.lproj value for \(key)")
        }

        #expect(zhHans["excerpt.new_list"] == "新建摘录集")
        #expect(zhHans["excerpt.edit_list"] == "编辑摘录集")
        #expect(zhHans["excerpt.delete_list"] == "删除摘录集")
        #expect(zhHant["excerpt.new_list"] == "新增摘錄集")
        #expect(zhHant["excerpt.edit_list"] == "編輯摘錄集")
        #expect(zhHant["excerpt.delete_list"] == "刪除摘錄集")
    }

    @Test
    func commandPanelRootActionsTrilingualCopyAndRetiredKeysRemoved() {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        #expect(en["playback.command_panel.paste_current_cue"] == "Paste Current Cue")
        #expect(zhHans["playback.command_panel.paste_current_cue"] == "粘贴当前台词")
        #expect(zhHant["playback.command_panel.paste_current_cue"] == "貼上目前台詞")

        #expect(en["playback.command_panel.return_to_workbench"] == "Return to Workbench")
        #expect(zhHans["playback.command_panel.return_to_workbench"] == "返回工作台")
        #expect(zhHant["playback.command_panel.return_to_workbench"] == "返回工作台")

        #expect(en["playback.command_panel.exit_cueseeker"] == "Quit CueSeeker")
        #expect(zhHans["playback.command_panel.exit_cueseeker"] == "退出字幕求索")
        #expect(zhHant["playback.command_panel.exit_cueseeker"] == "結束字幕求索")

        #expect(en["menu.edit.paste"] == "Paste")
        #expect(zhHans["menu.edit.paste"] == "粘贴")
        #expect(zhHant["menu.edit.paste"] == "貼上")

        for entries in [en, zhHans, zhHant] {
            #expect(entries["playback.command_panel.copy_current_cue"] == nil)
            #expect(entries["playback.copy"] == nil)
        }
    }

    @Test
    func playbackTwoLineHUDAutoPlayNextVideoCopyAndRetiredFullscreenKeysRemoved() {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        #expect(en["settings.play.auto_play_next_video"] == "Auto Play Next Video")
        #expect(zhHans["settings.play.auto_play_next_video"] == "自动播放下一个视频")
        #expect(zhHant["settings.play.auto_play_next_video"] == "自動播放下一部影片")

        #expect(en["playback.hud.seek_forward"] == "Forward %d s")
        #expect(zhHans["playback.hud.seek_forward"] == "快进 %d 秒")
        #expect(zhHant["playback.hud.seek_forward"] == "快轉 %d 秒")

        #expect(en["playback.hud.seek_backward"] == "Backward %d s")
        #expect(zhHans["playback.hud.seek_backward"] == "快退 %d 秒")
        #expect(zhHant["playback.hud.seek_backward"] == "倒轉 %d 秒")

        #expect(en["playback.hud.loading"] == "Loading")
        #expect(zhHans["playback.hud.loading"] == "加载中")
        #expect(zhHant["playback.hud.loading"] == "載入中")

        #expect(en["playback.hud.start_of_video"] == "Already at Start of Video")
        #expect(zhHans["playback.hud.start_of_video"] == "已经在视频开头")
        #expect(zhHant["playback.hud.start_of_video"] == "已經在影片開頭")

        #expect(en["playback.hud.end_of_video"] == "Already at End of Video")
        #expect(zhHans["playback.hud.end_of_video"] == "已经在视频末尾")
        #expect(zhHant["playback.hud.end_of_video"] == "已經在影片結尾")

        #expect(en["playback.hud.previous_video"] == "Previous Video")
        #expect(zhHans["playback.hud.previous_video"] == "上一个视频")
        #expect(zhHant["playback.hud.previous_video"] == "上一部影片")

        #expect(en["playback.hud.next_video"] == "Next Video")
        #expect(zhHans["playback.hud.next_video"] == "下一个视频")
        #expect(zhHant["playback.hud.next_video"] == "下一部影片")

        #expect(en["playback.hud.previous_cue"] == "Previous Cue")
        #expect(zhHans["playback.hud.previous_cue"] == "上一条台词")
        #expect(zhHant["playback.hud.previous_cue"] == "上一條台詞")

        #expect(en["playback.hud.next_cue"] == "Next Cue")
        #expect(zhHans["playback.hud.next_cue"] == "下一条台词")
        #expect(zhHant["playback.hud.next_cue"] == "下一條台詞")

        #expect(en["playback.hud.previous_cue.multiple"] == "Previous Cue ×%d")
        #expect(zhHans["playback.hud.previous_cue.multiple"] == "上一条台词 ×%d")
        #expect(zhHant["playback.hud.previous_cue.multiple"] == "上一條台詞 ×%d")

        #expect(en["playback.hud.next_cue.multiple"] == "Next Cue ×%d")
        #expect(zhHans["playback.hud.next_cue.multiple"] == "下一条台词 ×%d")
        #expect(zhHant["playback.hud.next_cue.multiple"] == "下一條台詞 ×%d")

        #expect(en["playback.hud.first_cue"] == "Already at First Cue")
        #expect(zhHans["playback.hud.first_cue"] == "已经是第一条台词")
        #expect(zhHant["playback.hud.first_cue"] == "已經是第一條台詞")

        #expect(en["playback.hud.last_cue"] == "Already at Last Cue")
        #expect(zhHans["playback.hud.last_cue"] == "已经是最后一条台词")
        #expect(zhHant["playback.hud.last_cue"] == "已經是最後一條台詞")

        #expect(en["playback.hud.no_available_cues"] == "No Available Cues")
        #expect(zhHans["playback.hud.no_available_cues"] == "没有可用的台词")
        #expect(zhHant["playback.hud.no_available_cues"] == "沒有可用的台詞")

        #expect(en["playback.hud.previous_video.multiple"] == "Previous Video ×%d")
        #expect(zhHans["playback.hud.previous_video.multiple"] == "上一个视频 ×%d")
        #expect(zhHant["playback.hud.previous_video.multiple"] == "上一部影片 ×%d")

        #expect(en["playback.hud.next_video.multiple"] == "Next Video ×%d")
        #expect(zhHans["playback.hud.next_video.multiple"] == "下一个视频 ×%d")
        #expect(zhHant["playback.hud.next_video.multiple"] == "下一部影片 ×%d")

        for entries in [en, zhHans, zhHant] {
            #expect(entries["playback.hud.enter_fullscreen"] == nil)
            #expect(entries["playback.hud.exit_fullscreen"] == nil)
            #expect(entries["playback.hud.previous_library_video"] == nil)
            #expect(entries["playback.hud.next_library_video"] == nil)
            #expect(entries["playback.hud.previous_result"] == nil)
            #expect(entries["playback.hud.next_result"] == nil)
            #expect(entries["playback.hud.previous_result.multiple"] == nil)
            #expect(entries["playback.hud.next_result.multiple"] == nil)
            #expect(entries["playback.hud.first_result"] == nil)
            #expect(entries["playback.hud.last_result"] == nil)
            #expect(entries["playback.hud.no_available_results"] == nil)
            #expect(entries["playback.hud.previous_excerpt"] == nil)
            #expect(entries["playback.hud.next_excerpt"] == nil)
            #expect(entries["playback.hud.previous_excerpt.multiple"] == nil)
            #expect(entries["playback.hud.next_excerpt.multiple"] == nil)
            #expect(entries["playback.hud.first_excerpt"] == nil)
            #expect(entries["playback.hud.last_excerpt"] == nil)
            #expect(entries["playback.hud.no_available_excerpts"] == nil)
            #expect(entries["row_menu.open_subtitle_folder"] == nil)
            #expect(entries["library.video_subtitle_count"] == nil)
            #expect(entries["library.episode_count.one"] == nil)
            #expect(entries["library.episode_count.other"] == nil)
            #expect(entries["library.episodes_empty"] == nil)
            #expect(entries["table.selected_count"] == nil)
            #expect(entries["playback.collage.selected_cue_count"] == nil)
            #expect(entries["task.card_count"] == nil)
            #expect(entries["task.progress.exported"] == nil)
            #expect(entries["export.error.database_execute"] == nil)
            #expect(entries["export.error.database_prepare"] == nil)
            #expect(entries["export.error.database_bind"] == nil)
            #expect(entries["export.error.database_write"] == nil)
        }
    }

    @Test
    func trilingualRefinementsKeepPanelTooltipsSeparateFromShortcutActionsAndPreserveEllipsis() {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        #expect(en["menu.settings"] == "Settings…")
        #expect(en["library.open_folder"] == "Reveal in Finder")
        #expect(zhHans["library.open_folder"] == "在访达中显示")
        #expect(zhHant["library.open_folder"] == "在 Finder 中顯示")

        #expect(en["tooltip.topbar.command_panel"] == "Command Panel")
        #expect(zhHans["tooltip.topbar.command_panel"] == "命令面板")
        #expect(zhHant["tooltip.topbar.command_panel"] == "指令面板")
        #expect(en["settings.shortcuts.action.openCommandPanel"] == "Open Command Panel")
        #expect(zhHans["settings.shortcuts.action.openCommandPanel"] == "打开命令面板")
        #expect(zhHant["settings.shortcuts.action.openCommandPanel"] == "開啟指令面板")

        #expect(en["tooltip.player.playback_overlay"] == "Playback Overlay")
        #expect(zhHans["tooltip.player.playback_overlay"] == "播放浮层")
        #expect(zhHant["tooltip.player.playback_overlay"] == "播放浮層")
        #expect(en["settings.shortcuts.action.openPlaybackOverlay"] == "Open Playback Overlay")
        #expect(zhHans["settings.shortcuts.action.openPlaybackOverlay"] == "打开播放浮层")
        #expect(zhHant["settings.shortcuts.action.openPlaybackOverlay"] == "開啟播放浮層")

        #expect(en["export.error.all_cards_failed.one"] == "Failed to export card.")
        #expect(en["export.error.all_cards_failed"] == "All cards failed to export.")
        #expect(zhHans["export.error.all_cards_failed.one"] == "全部卡片导出失败。")
        #expect(zhHant["export.error.all_cards_failed.one"] == "全部卡片匯出失敗。")
    }

    @Test
    func tooltipExplanatoryStringsEndWithSentencePunctuationAcrossAllThreeLanguages() {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        #expect(
            en["tooltip.table.header.display_title"]
                == "Composed of the folder name and video number, such as “Folder - 01”."
        )
        #expect(
            zhHans["tooltip.table.header.display_title"]
                == "由文件夹名称与视频序号组成，格式如“文件夹 - 01”。"
        )
        #expect(
            zhHant["tooltip.table.header.display_title"]
                == "由資料夾名稱與影片序號組成，格式如「資料夾 - 01」。"
        )
        #expect(en["table.state.library_unavailable"] == "This folder is not in the library.")

        let explanatoryKeys = [
            "tooltip.table.header.display_title",
            "table.state.changed_after_reindex",
            "table.state.library_unavailable",
            "table.state.video_missing",
            "table.state.subtitle_missing",
            "table.state.cue_missing",
            "tooltip.topbar.back.disabled",
            "tooltip.topbar.forward.disabled",
            "tooltip.player.previous.cue.disabled",
            "tooltip.player.previous.video.disabled",
            "tooltip.player.next.cue.disabled",
            "tooltip.player.next.video.disabled",
            "tooltip.player.repeat.disabled",
            "tooltip.player.fullscreen.disabled",
            "tooltip.disabled.anki_export.all_items_added",
            "tooltip.disabled.cover_summary.no_playable_content",
            "tooltip.disabled.file.task_or_compaction_running",
            "tooltip.disabled.file.index_now.no_folder",
            "tooltip.disabled.filter.reset",
            "tooltip.disabled.settings.play.auto_switch",
            "tooltip.player.auto_switch_gap.disabled",
            "tooltip.player.auto_switch_gap.decrease.disabled",
            "tooltip.player.auto_switch_gap.increase.disabled",
            "tooltip.disabled.settings.subtitle.restore_defaults",
            "tooltip.disabled.settings.maintenance.actions",
            "tooltip.disabled.edit_cover.save",
        ]
        for key in explanatoryKeys {
            #expect(en[key]?.hasSuffix(".") == true, "Expected en.lproj \(key) to end with '.'")
            #expect(zhHans[key]?.hasSuffix("。") == true, "Expected zh-Hans.lproj \(key) to end with '。'")
            #expect(zhHant[key]?.hasSuffix("。") == true, "Expected zh-Hant.lproj \(key) to end with '。'")
        }

        let actionLabelKeys = [
            "tooltip.topbar.command_panel",
            "tooltip.playback.return_to_workbench",
            "tooltip.command_panel.back",
            "tooltip.player.previous.cue",
            "tooltip.player.copy_screenshot",
            "tooltip.input.search.clear",
        ]
        for key in actionLabelKeys {
            #expect(en[key]?.hasSuffix(".") == false, "Action label \(key) should not end with '.'")
            #expect(zhHans[key]?.hasSuffix("。") == false, "Action label \(key) should not end with '。'")
            #expect(zhHant[key]?.hasSuffix("。") == false, "Action label \(key) should not end with '。'")
        }
    }

    @MainActor
    @Test
    func cueQueueSourceLabelPreservesFullWidthColonAdvanceForChineseLocales() throws {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        #expect(en["playback.cue_queue.source_label"] == "Source:")
        #expect(zhHans["playback.cue_queue.source_label"] == "来源：")
        #expect(zhHant["playback.cue_queue.source_label"] == "來源：")

        func rightmostInkX(
            in metrics: PlaybackCueQueueControlBar.SourceLabelMetrics
        ) throws -> CGFloat {
            let scale = 2
            let contentSize = metrics.contentSize
            let pixelWidth = max(1, Int(contentSize.width) * scale)
            let pixelHeight = max(1, Int(contentSize.height) * scale)
            let bytesPerRow = pixelWidth * 4
            var pixels = [UInt8](repeating: 0, count: bytesPerRow * pixelHeight)
            let context = try #require(
                CGContext(
                    data: &pixels,
                    width: pixelWidth,
                    height: pixelHeight,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            )
            context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            context.textMatrix = .identity
            let lineHeight = metrics.ascent + metrics.descent
            context.textPosition = CGPoint(
                x: 0,
                y: (contentSize.height - lineHeight) * 0.5 + metrics.descent
            )
            CTLineDraw(metrics.line, context)

            var maxX = -1
            for y in 0..<pixelHeight {
                let rowOffset = y * bytesPerRow
                for x in stride(from: pixelWidth - 1, through: maxX + 1, by: -1) {
                    if pixels[rowOffset + x * 4 + 3] > 0 {
                        maxX = x
                        break
                    }
                }
            }
            return CGFloat(maxX + 1) / CGFloat(scale)
        }

        let fontSize = PlaybackChromeMetrics.cueQueueSourceFontSize
        let cases: [(localeID: String, expectedFontName: String, prefix: String, label: String)] = [
            ("zh-Hans", "PingFangSC-Medium", "来源", "来源："),
            ("zh-Hant", "PingFangTC-Medium", "來源", "來源："),
        ]

        for entry in cases {
            let locale = Locale(identifier: entry.localeID)
            let font = PlaybackCueQueueControlBar.sourceLabelNSFont(for: locale)
            #expect(font.fontName == entry.expectedFontName)

            let features = font.fontDescriptor.object(forKey: .featureSettings)
                as? [[NSFontDescriptor.FeatureKey: Any]]
            let hasMonospacedSpacing = features?.contains { feature in
                (feature[.typeIdentifier] as? Int) == kTextSpacingType
                    && (feature[.selectorIdentifier] as? Int) == kMonospacedTextSelector
            } ?? false
            #expect(hasMonospacedSpacing)

            let prefixMetrics = PlaybackCueQueueControlBar.makeSourceLabelLine(
                text: entry.prefix,
                locale: locale
            )
            let labelMetrics = PlaybackCueQueueControlBar.makeSourceLabelLine(
                text: entry.label,
                locale: locale
            )
            let colonAdvance = labelMetrics.width - prefixMetrics.width
            #expect(colonAdvance >= fontSize * 0.9)
            #expect(labelMetrics.contentSize == CGSize(
                width: ceil(labelMetrics.width),
                height: ceil(labelMetrics.ascent + labelMetrics.descent)
            ))

            let inkRightEdge = try rightmostInkX(in: labelMetrics)
            #expect(inkRightEdge > prefixMetrics.width)
            let trailingWhitespace = labelMetrics.width - inkRightEdge
            #expect(trailingWhitespace >= fontSize * 0.3)
        }

        let englishFont = PlaybackCueQueueControlBar.sourceLabelNSFont(for: Locale(identifier: "en"))
        #expect(englishFont.pointSize == fontSize)
        #expect(englishFont.fontName != "PingFangSC-Medium")
        #expect(englishFont.fontName != "PingFangTC-Medium")
    }

    /// Reads the keys a language actually ships, so a translation that is added to
    /// one language but forgotten in another fails the build instead of silently
    /// falling back to the key name at runtime.
    private func localizableKeys(for language: AppLanguage) -> Set<String> {
        Set(localizableEntries(for: language).keys)
    }

    private func localizableEntries(for language: AppLanguage) -> [String: String] {
        let bundle = AppLocalization.bundle(for: language)
        guard let path = bundle.path(forResource: "Localizable", ofType: "strings"),
              let entries = NSDictionary(contentsOfFile: path) as? [String: String]
        else {
            return [:]
        }
        return entries
    }
}

/// The focus overlay renders localized copy, so hosting it outside the App
/// shell still needs a language store in the environment.
@MainActor
func makeTestAppLocalizationStore() -> AppLocalizationStore {
    AppLocalizationStore(
        language: .followSystem,
        userDefaults: ApplicationPersistence.sharedUserDefaults(),
        userDefaultsKey: "appLanguage"
    )
}
