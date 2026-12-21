import Combine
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

    @Test
    func syncAppleLanguagesWritesExplicitLanguageAndRemovesOnFollowSystem() {
        let suiteName = "CueSeekerAppleLanguagesTests-\(UUID().uuidString)"
        let suitePath = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(suiteName).plist").path
        let targetDefaults = UserDefaults.temporary(suiteName: suiteName)!
        defer {
            targetDefaults.removePersistentDomainAndPlist(forName: suiteName)
        }

        #expect(AppLocalization.storedLanguage(in: targetDefaults) == .followSystem)
        targetDefaults.set("unexpected", forKey: AppLocalization.appLanguageDefaultsKey)
        #expect(AppLocalization.storedLanguage(in: targetDefaults) == .followSystem)
        targetDefaults.set(AppLanguage.simplifiedChinese.rawValue, forKey: AppLocalization.appLanguageDefaultsKey)
        #expect(AppLocalization.storedLanguage(in: targetDefaults) == .simplifiedChinese)

        AppLocalization.syncAppleLanguages(for: .english, in: targetDefaults)
        #expect(persistedAppleLanguages(in: targetDefaults, suitePath: suitePath) == ["en"])

        AppLocalization.syncAppleLanguages(for: .simplifiedChinese, in: targetDefaults)
        #expect(persistedAppleLanguages(in: targetDefaults, suitePath: suitePath) == ["zh-Hans"])

        AppLocalization.syncAppleLanguages(for: .traditionalChinese, in: targetDefaults)
        #expect(persistedAppleLanguages(in: targetDefaults, suitePath: suitePath) == ["zh-Hant"])

        AppLocalization.syncAppleLanguages(for: .followSystem, in: targetDefaults)
        #expect(persistedAppleLanguages(in: targetDefaults, suitePath: suitePath) == nil)
    }

    @MainActor
    @Test
    func localizationStoreSyncsInjectedAppleLanguagesDomainOnLanguageChange() {
        defer { AppLocalization.apply(.english) }

        withTemporaryLocalizationUserDefaults { appDefaults in
            let appleSuiteName = "CueSeekerAppleLanguagesStoreTests-\(UUID().uuidString)"
            let appleSuitePath = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(appleSuiteName).plist").path
            let appleLanguagesDefaults = UserDefaults.temporary(suiteName: appleSuiteName)!
            defer {
                appleLanguagesDefaults.removePersistentDomainAndPlist(forName: appleSuiteName)
            }

            let store = AppLocalizationStore(
                language: .followSystem,
                userDefaults: appDefaults,
                userDefaultsKey: AppLocalization.appLanguageDefaultsKey,
                appleLanguagesUserDefaults: appleLanguagesDefaults
            )

            store.set(.english)
            #expect(appDefaults.string(forKey: AppLocalization.appLanguageDefaultsKey) == "en")
            #expect(persistedAppleLanguages(in: appleLanguagesDefaults, suitePath: appleSuitePath) == ["en"])

            store.set(.simplifiedChinese)
            #expect(persistedAppleLanguages(in: appleLanguagesDefaults, suitePath: appleSuitePath) == ["zh-Hans"])

            store.set(.traditionalChinese)
            #expect(persistedAppleLanguages(in: appleLanguagesDefaults, suitePath: appleSuitePath) == ["zh-Hant"])

            store.set(.followSystem)
            #expect(appDefaults.string(forKey: AppLocalization.appLanguageDefaultsKey) == AppLanguage.followSystem.rawValue)
            #expect(persistedAppleLanguages(in: appleLanguagesDefaults, suitePath: appleSuitePath) == nil)
        }
    }

    private func persistedAppleLanguages(in defaults: UserDefaults, suitePath: String) -> [String]? {
        _ = defaults.synchronize()
        return (NSDictionary(contentsOfFile: suitePath) as? [String: Any])?[AppLocalization.appleLanguagesDefaultsKey] as? [String]
    }

    @Test
    func followSystemResolvesAgainstProvidedSystemLanguagePreferences() {
        #expect(
            AppLocalization.resolvedLocalization(for: .followSystem, preferredLanguages: ["zh-Hans-CN", "en-US"])
                == "zh-Hans"
        )
        #expect(
            AppLocalization.resolvedLocalization(for: .followSystem, preferredLanguages: ["zh-Hant-TW", "en-US"])
                == "zh-Hant"
        )
        #expect(
            AppLocalization.resolvedLocalization(for: .followSystem, preferredLanguages: ["zh-HK", "en-US"])
                == "zh-Hant"
        )
        #expect(
            AppLocalization.resolvedLocalization(for: .followSystem, preferredLanguages: ["en-US", "zh-Hans-CN"])
                == "en"
        )
        #expect(
            AppLocalization.resolvedLocalization(for: .followSystem, preferredLanguages: ["ja-JP"])
                == "en"
        )
        #expect(
            AppLocalization.resolvedLocalization(for: .english, preferredLanguages: ["zh-Hans-CN"])
                == "en"
        )
        #expect(
            AppLocalization.resolvedLocalization(for: .simplifiedChinese, preferredLanguages: ["en-US"])
                == "zh-Hans"
        )
        #expect(
            AppLocalization.resolvedLocalization(for: .traditionalChinese, preferredLanguages: ["en-US"])
                == "zh-Hant"
        )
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

        #expect(en["index.stage.scanning.folders.one"] == "1 folder")
        #expect(en["index.stage.scanning.folders.other"] == "%d folders")
        #expect(zhHans["index.stage.scanning.folders.one"] == "已扫描 1 个文件夹")
        #expect(zhHans["index.stage.scanning.folders.other"] == "已扫描 %d 个文件夹")
        #expect(zhHant["index.stage.scanning.folders.one"] == "已掃描 1 個資料夾")
        #expect(zhHant["index.stage.scanning.folders.other"] == "已掃描 %d 個資料夾")
        #expect(en["index.stage.optimizing_database"] == "Optimizing database")
        #expect(zhHans["index.stage.optimizing_database"] == "正在整理数据库")
        #expect(zhHant["index.stage.optimizing_database"] == "正在整理資料庫")
        #expect(en["task.error.remote.network_error"] == "Couldn’t connect to %@ server.")
        #expect(zhHans["task.error.remote.network_error"] == "无法连接到 %@ 服务器。")
        #expect(zhHant["task.error.remote.network_error"] == "無法連線至 %@ 伺服器。")
        for retiredKey in ["status.compaction_running", "status.reclaimed", "status.not_enough_disk_space", "task.error.scan.volume_disconnected", "task.error.scan.disk_io_error"] {
            #expect(en[retiredKey] == nil)
            #expect(zhHans[retiredKey] == nil)
            #expect(zhHant[retiredKey] == nil)
        }

        #expect(en["settings.category.play"] == "Playback")
        #expect(zhHans["settings.category.play"] == "播放")
        #expect(zhHant["settings.category.play"] == "播放")

        #expect(en["settings.play.section.general"] == "General Playback")
        #expect(zhHans["settings.play.section.general"] == "通用播放")
        #expect(zhHant["settings.play.section.general"] == "一般播放")

        #expect(en["settings.play.section.cue_queue"] == "Cue Queue Playback")
        #expect(zhHans["settings.play.section.cue_queue"] == "台词队列播放")
        #expect(zhHant["settings.play.section.cue_queue"] == "台詞佇列播放")

        #expect(en["settings.play.default_current_cue.last"] == "Last Matching Cue")
        #expect(zhHans["settings.play.default_current_cue.last"] == "符合要求的最后一句")
        #expect(zhHant["settings.play.default_current_cue.last"] == "符合要求的最後一句")

        for entries in [en, zhHans, zhHant] {
            #expect(entries["settings.appearance.hdr_screenshot"] == nil)
            #expect(entries["settings.decode.auto"] == nil)
            #expect(entries["settings.category.decode"] == nil)
            #expect(entries["settings.decode.description"] == nil)
            #expect(entries["settings.decode.note"] == nil)
            #expect(entries["excerpt.no_description"] == nil)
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

        #expect(en["playback.auto_switch"] == "Auto Switch")
        #expect(zhHans["playback.auto_switch"] == "自动切换")
        #expect(zhHant["playback.auto_switch"] == "自動切換")

        #expect(en["playback.hud.first_cue"] == "Already at First Cue")
        #expect(zhHans["playback.hud.first_cue"] == "已经是第一条台词")
        #expect(zhHant["playback.hud.first_cue"] == "已經是第一條台詞")

        #expect(en["playback.hud.last_cue"] == "Already at Last Cue")
        #expect(zhHans["playback.hud.last_cue"] == "已经是最后一条台词")
        #expect(zhHant["playback.hud.last_cue"] == "已經是最後一條台詞")

        #expect(en["playback.hud.no_available_cues"] == "No Available Cues")
        #expect(zhHans["playback.hud.no_available_cues"] == "没有可用的台词")
        #expect(zhHant["playback.hud.no_available_cues"] == "沒有可用的台詞")

        for entries in [en, zhHans, zhHant] {
            #expect(entries["playback.auto_pause"] != nil)
            #expect(entries["settings.play.auto_pause"] != nil)
            #expect(entries["playback.hud.auto_pause"] == nil)
            #expect(entries["playback.hud.enter_fullscreen"] == nil)
            #expect(entries["playback.hud.exit_fullscreen"] == nil)
            #expect(entries["playback.hud.previous_cue.multiple"] == nil)
            #expect(entries["playback.hud.next_cue.multiple"] == nil)
            #expect(entries["playback.hud.previous_video.multiple"] == nil)
            #expect(entries["playback.hud.next_video.multiple"] == nil)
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
            #expect(entries["row_menu.copy_time_range"] == nil)
            #expect(entries["toast.table.time_range_copied"] == nil)
            #expect(entries["library.video_subtitle_count"] == nil)
            #expect(entries["library.episode_count.one"] == nil)
            #expect(entries["library.episode_count.other"] == nil)
            #expect(entries["library.episodes_empty"] == nil)
            #expect(entries["table.selected_count"] == nil)
            #expect(entries["playback.collage.selected_cue_count.one"] == nil)
            #expect(entries["playback.collage.selected_cue_count.other"] == nil)
            #expect(entries["task.card_count"] == nil)
            #expect(entries["task.progress.exported"] == nil)
            #expect(entries["export.error.database_execute"] == nil)
            #expect(entries["export.error.database_prepare"] == nil)
            #expect(entries["export.error.database_bind"] == nil)
            #expect(entries["export.error.database_write"] == nil)
            #expect(entries["toast.library.remote_folder_open_unsupported"] == nil)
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
        #expect(en["toast.library.folder_not_found"] == "Folder Not Found")
        #expect(zhHans["toast.library.folder_not_found"] == "找不到文件夹")
        #expect(zhHant["toast.library.folder_not_found"] == "找不到資料夾")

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

    @Test
    func cueQueueSourceLabelTrilingualCopy() {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        #expect(en["playback.cue_queue.source_label"] == "Source:")
        #expect(zhHans["playback.cue_queue.source_label"] == "来源：")
        #expect(zhHant["playback.cue_queue.source_label"] == "來源：")

        #expect(en["playback.collage.selected_cue_count"] == "%1$d / %2$d cues selected")
        #expect(zhHans["playback.collage.selected_cue_count"] == "已选 %1$d / %2$d 条台词")
        #expect(zhHant["playback.collage.selected_cue_count"] == "已選 %1$d / %2$d 條台詞")

        #expect(en["menu.hide"] == "Hide %@")
        #expect(zhHans["menu.hide"] == "隐藏%@")
        #expect(zhHant["menu.hide"] == "隱藏%@")
        #expect(en["menu.hide_others"] == "Hide Others")
        #expect(zhHans["menu.hide_others"] == "隐藏其他")
        #expect(zhHant["menu.hide_others"] == "隱藏其他")
        #expect(en["menu.show_all"] == "Show All")
        #expect(zhHans["menu.show_all"] == "全部显示")
        #expect(zhHant["menu.show_all"] == "顯示全部")
        #expect(en["menu.window.close"] == "Close Window")
        #expect(zhHans["menu.window.close"] == "关闭窗口")
        #expect(zhHant["menu.window.close"] == "關閉視窗")

        let expectedShortcutEntries: [(key: String, en: String, zhHans: String, zhHant: String)] = [
            ("settings.play.playback_speed_interval", "Playback Speed Interval", "播放速度调节间隔", "播放速度調整間隔"),
            ("settings.shortcuts.action.navigateBack", "Back", "后退", "後退"),
            ("settings.shortcuts.action.navigateForward", "Forward", "前进", "前進"),
            ("settings.shortcuts.action.toggleMute", "Mute / Unmute", "静音 / 取消静音", "靜音 / 取消靜音"),
            ("settings.shortcuts.action.togglePlaybackSpeed", "Toggle 1× / Previous Playback Speed", "切换 1× / 上次播放速度", "切換 1× / 上次播放速度"),
            ("settings.shortcuts.action.speedUp", "Increase Playback Speed", "增加播放速度", "增加播放速度"),
            ("settings.shortcuts.action.speedDown", "Decrease Playback Speed", "减少播放速度", "減少播放速度"),
            ("settings.shortcuts.action.previous", "Previous Video / Previous Cue", "上一个视频 / 上一条台词", "上一部影片 / 上一條台詞"),
            ("settings.shortcuts.action.next", "Next Video / Next Cue", "下一个视频 / 下一条台词", "下一部影片 / 下一條台詞"),
            ("settings.shortcuts.action.returnToWorkbench", "Return to Workbench", "返回工作台", "返回工作台"),
            ("settings.shortcuts.action.openMoreMenu", "Open More Menu", "打开更多菜单", "開啟更多選單"),
            ("settings.shortcuts.action.revealInFinder", "Reveal in Finder", "在访达中显示", "在 Finder 中顯示"),
            ("settings.shortcuts.action.copyCueGroupText", "Copy Cue Group Text", "复制台词组文本", "拷貝台詞組文字"),
            ("settings.shortcuts.action.getInfo", "Get Info", "显示简介", "取得資訊"),
            ("settings.shortcuts.action.editCover", "Edit Cover", "编辑封面", "編輯封面"),
            ("settings.shortcuts.action.markAsFinished", "Mark as Finished", "标记为已看完", "標記為已看完"),
            ("settings.shortcuts.action.markAsUnwatched", "Mark as Unwatched", "标记为未观看", "標記為未觀看"),
            ("settings.shortcuts.action.markAsWatching", "Mark as Watching", "标记为在看", "標記為觀看中"),
            ("settings.shortcuts.action.editExcerptList", "Edit Excerpt List", "编辑摘录集", "編輯摘錄集"),
            ("playback.more", "More", "更多", "更多"),
            ("playback.save_to_excerpt", "Save to Excerpt List", "保存到摘录集", "儲存到摘錄集"),
        ]
        for entry in expectedShortcutEntries {
            #expect(en[entry.key] == entry.en, "en mismatch for \(entry.key)")
            #expect(zhHans[entry.key] == entry.zhHans, "zh-Hans mismatch for \(entry.key)")
            #expect(zhHant[entry.key] == entry.zhHant, "zh-Hant mismatch for \(entry.key)")
        }
    }

    @Test
    func fourSortMenusTrilingualCopyOrderAndUnchangedBoundaries() {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        #expect(LibrarySortOrder.allCases == [
            .default,
            .latestAdded,
            .oldestAdded,
            .fewestVideos,
            .mostVideos,
            .fewestSubtitles,
            .mostSubtitles,
        ])
        #expect(ExcerptOverviewSortOrder.allCases == [.latestEdited, .oldestEdited, .latestCreated, .oldestCreated])
        #expect(SearchSortOrder.allCases == [
            .default,
            .shortestDuration,
            .longestDuration,
            .fewestCharacters,
            .mostCharacters,
        ])
        #expect(ExcerptSortOrder.allCases == [
            .earliestDateAdded,
            .latestDateAdded,
            .shortestDuration,
            .longestDuration,
            .fewestCharacters,
            .mostCharacters,
        ])

        let expectedSortEntries: [(key: String, en: String, zhHans: String, zhHant: String)] = [
            ("library.overview.search_placeholder", "Search folder names", "搜索文件夹名称", "搜尋資料夾名稱"),
            ("library.sort.default", "Default Order", "默认排序", "預設排序"),
            ("library.sort.latest_added", "Date Added: Newest to Oldest", "入库时间：从晚到早", "入庫時間：從晚到早"),
            ("library.sort.oldest_added", "Date Added: Oldest to Newest", "入库时间：从早到晚", "入庫時間：從早到晚"),
            ("library.sort.fewest_videos", "Video Count: Fewest to Most", "视频数量：从少到多", "影片數量：從少到多"),
            ("library.sort.most_videos", "Video Count: Most to Fewest", "视频数量：从多到少", "影片數量：從多到少"),
            ("library.sort.fewest_subtitles", "Subtitle Count: Fewest to Most", "字幕数量：从少到多", "字幕數量：從少到多"),
            ("library.sort.most_subtitles", "Subtitle Count: Most to Fewest", "字幕数量：从多到少", "字幕數量：從多到少"),
            ("excerpt.overview.sort.latest_edited", "Date Edited: Newest to Oldest", "编辑时间：从晚到早", "編輯時間：從晚到早"),
            ("excerpt.overview.sort.oldest_edited", "Date Edited: Oldest to Newest", "编辑时间：从早到晚", "編輯時間：從早到晚"),
            ("excerpt.overview.sort.latest_created", "Date Created: Newest to Oldest", "创建时间：从晚到早", "建立時間：從晚到早"),
            ("excerpt.overview.sort.oldest_created", "Date Created: Oldest to Newest", "创建时间：从早到晚", "建立時間：從早到晚"),
            ("search.sort.default", "Default Order", "默认排序", "預設排序"),
            ("search.sort.shortest_duration", "Duration: Shortest to Longest", "时长：从短到长", "時長：從短到長"),
            ("search.sort.longest_duration", "Duration: Longest to Shortest", "时长：从长到短", "時長：從長到短"),
            ("search.sort.fewest_characters", "Character Count: Fewest to Most", "字符数量：从少到多", "字元數量：從少到多"),
            ("search.sort.most_characters", "Character Count: Most to Fewest", "字符数量：从多到少", "字元數量：從多到少"),
            ("excerpt.sort.earliest_date_added", "Date Added: Oldest to Newest", "添加时间：从早到晚", "加入時間：從早到晚"),
            ("excerpt.sort.latest_date_added", "Date Added: Newest to Oldest", "添加时间：从晚到早", "加入時間：從晚到早"),
            ("excerpt.sort.shortest_duration", "Duration: Shortest to Longest", "时长：从短到长", "時長：從短到長"),
            ("excerpt.sort.longest_duration", "Duration: Longest to Shortest", "时长：从长到短", "時長：從長到短"),
            ("excerpt.sort.fewest_characters", "Character Count: Fewest to Most", "字符数量：从少到多", "字元數量：從少到多"),
            ("excerpt.sort.most_characters", "Character Count: Most to Fewest", "字符数量：从多到少", "字元數量：從多到少"),
            // Unchanged non-regression boundaries
            ("excerpt.overview.search_placeholder", "Search excerpt lists", "搜索摘录集", "搜尋摘錄集"),
            ("table.column.date_added", "Date Added", "添加日期", "加入日期"),
            ("facet.character", "Characters", "字符数", "字元數"),
        ]
        for entry in expectedSortEntries {
            #expect(en[entry.key] == entry.en, "en mismatch for \(entry.key)")
            #expect(zhHans[entry.key] == entry.zhHans, "zh-Hans mismatch for \(entry.key)")
            #expect(zhHant[entry.key] == entry.zhHant, "zh-Hant mismatch for \(entry.key)")
        }

        // Retired unused keys must stay deleted across all three bundles.
        for deadKey in ["library.folder_summary", "library.subtitle_count"] {
            #expect(en[deadKey] == nil, "dead key \(deadKey) should be removed from en")
            #expect(zhHans[deadKey] == nil, "dead key \(deadKey) should be removed from zh-Hans")
            #expect(zhHant[deadKey] == nil, "dead key \(deadKey) should be removed from zh-Hant")
        }
    }

    @MainActor
    @Test
    func libraryOverviewAndBadgeCountFormattingFollowsTrilingualSingularPluralAndDoubleSpaces() {
        defer { AppLocalization.apply(.english) }

        AppLocalization.apply(.english)
        #expect(libraryVideoAndSubtitleCountText(videoCount: 1, subtitleCount: 1) == "1 video  1 subtitle")
        #expect(libraryVideoAndSubtitleCountText(videoCount: 13, subtitleCount: 26) == "13 videos  26 subtitles")
        #expect(libraryOverviewSummaryText(folderCount: 1, videoCount: 1, subtitleCount: 1) == "1 folder  1 video  1 subtitle")
        #expect(libraryOverviewSummaryText(folderCount: 0, videoCount: 0, subtitleCount: 0) == "0 folders  0 videos  0 subtitles")
        #expect(libraryOverviewSummaryText(folderCount: 5, videoCount: 13, subtitleCount: 26) == "5 folders  13 videos  26 subtitles")

        AppLocalization.apply(.simplifiedChinese)
        #expect(libraryVideoAndSubtitleCountText(videoCount: 13, subtitleCount: 26) == "13 个视频  26 个字幕")
        #expect(libraryOverviewSummaryText(folderCount: 5, videoCount: 13, subtitleCount: 26) == "5 个文件夹  13 个视频  26 个字幕")

        AppLocalization.apply(.traditionalChinese)
        #expect(libraryVideoAndSubtitleCountText(videoCount: 13, subtitleCount: 26) == "13 部影片  26 個字幕")
        #expect(libraryOverviewSummaryText(folderCount: 5, videoCount: 13, subtitleCount: 26) == "5 個資料夾  13 部影片  26 個字幕")
    }

    @MainActor
    @Test
    func deepLinkTrilingualLocalizationCueQueueSourceAndRetiredKeysRemoved() {
        defer { AppLocalization.apply(.english) }

        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        let expectedEntries: [(key: String, en: String, zhHans: String, zhHant: String)] = [
            ("row_menu.copy_deep_link", "Copy Cue Deep Link", "复制台词深度链接", "拷貝台詞深度連結"),
            ("row_menu.copy_cue_group_deep_link", "Copy Cue Group Deep Link", "复制台词组深度链接", "拷貝台詞組深度連結"),
            ("settings.shortcuts.action.copyDeepLink", "Copy Cue Deep Link", "复制台词深度链接", "拷貝台詞深度連結"),
            ("settings.shortcuts.action.copyCueGroupDeepLink", "Copy Cue Group Deep Link", "复制台词组深度链接", "拷貝台詞組深度連結"),
            ("table.toolbar.copy_deep_links", "Copy Deep Links", "复制深度链接", "拷貝深度連結"),
            ("toast.table.cue_deep_link_copied", "Cue Deep Link Copied", "已复制台词深度链接", "已拷貝台詞深度連結"),
            ("toast.table.cue_group_deep_link_copied", "Cue Group Deep Link Copied", "已复制台词组深度链接", "已拷貝台詞組深度連結"),
            ("toast.table.deep_links_copied", "Deep Links Copied", "已复制深度链接", "已拷貝深度連結"),
            ("toast.deep_link.invalid", "Invalid Deep Link", "无效的深度链接", "無效的深度連結"),
            ("anki_export.item.deep_link", "Deep Link", "深度链接", "深度連結"),
            ("playback.cue_queue.source.deep_link", "Deep Link", "深度链接", "深度連結"),
            (
                "settings.about.description",
                "CueSeeker is a fully offline productivity tool centered around subtitle search and queue playback. Deeply optimized for complex subtitle formats (ASS/SSA), it offers streamlined interactive workflows and deep links, making it well-suited for language learning, knowledge management, and similar workflows.",
                "字幕求索是一个以搜索字幕、队列播放字幕为核心的、全功能离线可用的效率工具，为复杂格式字幕（ASS/SSA）深度优化，支持多种便捷交互操作，支持深度链接，适合语言学习、知识管理等场景。",
                "字幕求索是一款以搜尋字幕、佇列播放字幕為核心，且全功能離線可用的效率工具，針對複雜格式字幕（ASS/SSA）深度最佳化，支援多種便捷互動操作與深度連結，適合語言學習、知識管理等場景。"
            ),
        ]
        for entry in expectedEntries {
            #expect(en[entry.key] == entry.en, "en mismatch for \(entry.key)")
            #expect(zhHans[entry.key] == entry.zhHans, "zh-Hans mismatch for \(entry.key)")
            #expect(zhHant[entry.key] == entry.zhHant, "zh-Hant mismatch for \(entry.key)")
        }

        for retiredKey in ["toast.table.deep_link_copied", "playback.hud.deep_link_copied"] {
            #expect(en[retiredKey] == nil)
            #expect(zhHans[retiredKey] == nil)
            #expect(zhHant[retiredKey] == nil)
        }

        let liveChecks: [(AppLanguage, source: String, cueToast: String, groupToast: String, invalidToast: String)] = [
            (.english, "Deep Link", "Cue Deep Link Copied", "Cue Group Deep Link Copied", "Invalid Deep Link"),
            (.simplifiedChinese, "深度链接", "已复制台词深度链接", "已复制台词组深度链接", "无效的深度链接"),
            (.traditionalChinese, "深度連結", "已拷貝台詞深度連結", "已拷貝台詞組深度連結", "無效的深度連結"),
        ]
        for entry in liveChecks {
            AppLocalization.apply(entry.0)
            #expect(PlaybackCueQueueSource.deepLink.displayText == entry.source)
            #expect(PlaybackToastRequest.deepLinkCopied.message == entry.cueToast)
            #expect(PlaybackToastRequest.cueGroupDeepLinkCopied.message == entry.groupToast)
            #expect(DeepLinkToastRequest.invalid.message == entry.invalidToast)
        }
    }

    @MainActor
    @Test
    func pluralEnglishNavigationAndSettingsLabelsPreserveChineseAndLiveBindings() {
        defer { AppLocalization.apply(.english) }

        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        let expectedEntries: [(key: String, en: String, zhHans: String, zhHant: String)] = [
            ("sidebar.file", "Files", "文件", "檔案"),
            ("library.view_in_file", "View in Files", "在文件中查看", "在檔案中檢視"),
            ("onboarding.no_folder.go_to_file", "Go to Files", "前往文件", "前往檔案"),
            ("sidebar.excerpt", "Excerpts", "摘录", "摘錄"),
            ("settings.category.subtitle", "Subtitles", "字幕", "字幕"),
        ]
        for entry in expectedEntries {
            #expect(en[entry.key] == entry.en, "en mismatch for \(entry.key)")
            #expect(zhHans[entry.key] == entry.zhHans, "zh-Hans mismatch for \(entry.key)")
            #expect(zhHant[entry.key] == entry.zhHant, "zh-Hant mismatch for \(entry.key)")
        }

        let liveChecks: [(AppLanguage, files: String, excerpts: String, subtitles: String)] = [
            (.english, "Files", "Excerpts", "Subtitles"),
            (.simplifiedChinese, "文件", "摘录", "字幕"),
            (.traditionalChinese, "檔案", "摘錄", "字幕"),
        ]
        for entry in liveChecks {
            AppLocalization.apply(entry.0)
            #expect(WorkbenchPanelMode.file.sidebarLabel == entry.files)
            #expect(AppTopBar.pageTitle(for: .file) == entry.files)
            #expect(AppTopBar.pageTitle(for: .fileFolder(rootPath: "/Media")) == entry.files)
            #expect(AppTopBar.pageTitle(for: .fileFiles(rootPath: "/Media", folderPath: "/Media/Show")) == entry.files)

            #expect(WorkbenchPanelMode.excerpt.sidebarLabel == entry.excerpts)
            #expect(AppTopBar.pageTitle(for: .excerpt) == entry.excerpts)
            #expect(AppTopBar.pageTitle(for: .excerptList(id: 1)) == entry.excerpts)

            #expect(SettingsCategory.subtitle.title == entry.subtitles)
        }
    }

    @Test
    func fileEmptyStateOnboardingRulesTrilingualCopyEmphasisAndRetiredKeyRemoved() {
        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        let expectedEntries: [(key: String, en: String, zhHans: String, zhHant: String)] = [
            (
                "file.empty.rule.1",
                "1. Added folders must contain videos (20 common formats) and external subtitles (ass / ssa / srt / vtt); embedded subtitles are not supported yet.",
                "1. 添加的文件夹需要包含视频（支持 20 种主流格式）和外挂字幕（ass / ssa / srt / vtt），暂不支持内封字幕。",
                "1. 加入的資料夾需要包含影片（支援 20 種主流格式）與外掛字幕（ass / ssa / srt / vtt），暫不支援內封字幕。"
            ),
            (
                "file.empty.rule.1.emphasis",
                "embedded subtitles are not supported yet",
                "暂不支持内封字幕",
                "暫不支援內封字幕"
            ),
            (
                "file.empty.rule.2",
                "2. Videos and subtitles in the same directory (excluding subfolders) must share the same name to pair (exact match after removing up to 2 extensions).",
                "2. 同一目录下（不包含子文件夹）的视频和字幕需要同名才可以配对（去掉最多 2 级后缀后名称完全相同即可配对）。",
                "2. 同一目錄下（不包含子資料夾）的影片與字幕需要同名才可以配對（去掉最多 2 級副檔名後名稱完全相同即可配對）。"
            ),
            (
                "file.empty.rule.3",
                "3. For example, in the same directory, It's MyGO!!!!![01].mp4 matches It's MyGO!!!!![01].scjp.ass or It's MyGO!!!!![01].srt.",
                "3. 例如同一目录下，It's MyGO!!!!![01].mp4 可匹配 It's MyGO!!!!![01].scjp.ass 或 It's MyGO!!!!![01].srt。",
                "3. 例如同一目錄下，It's MyGO!!!!![01].mp4 可匹配 It's MyGO!!!!![01].scjp.ass 或 It's MyGO!!!!![01].srt。"
            ),
            (
                "file.empty.rule.4",
                "4. Once paired, files are automatically grouped and sorted by filename (numbers and letters in ascending order).",
                "4. 配对成功后，根据文件名自动进行分组排序（按数字和字母从小到大排序）。",
                "4. 配對成功後，根據檔案名稱自動進行分組排序（按數字與字母從小到大排序）。"
            ),
            ("onboarding.no_folder.message", "Add a folder to get started.", "添加文件夹以开始使用。", "加入資料夾以開始使用。"),
        ]

        for entry in expectedEntries {
            #expect(en[entry.key] == entry.en, "en mismatch for \(entry.key)")
            #expect(zhHans[entry.key] == entry.zhHans, "zh-Hans mismatch for \(entry.key)")
            #expect(zhHant[entry.key] == entry.zhHant, "zh-Hant mismatch for \(entry.key)")
        }

        for (entries, punctuation) in [(en, "."), (zhHans, "。"), (zhHant, "。")] {
            let rule1 = entries["file.empty.rule.1"] ?? ""
            let emphasis = entries["file.empty.rule.1.emphasis"] ?? ""
            #expect(!emphasis.isEmpty)
            #expect(rule1.hasSuffix(emphasis + punctuation))
            #expect(!emphasis.hasSuffix(punctuation))
            #expect(entries["file.empty.message"] == nil)
        }
    }

    @MainActor
    @Test
    func quickSaveToExcerptActionAndNoAvailableListsToastTrilingualCopy() {
        defer { AppLocalization.apply(.english) }

        let en = localizableEntries(for: .english)
        let zhHans = localizableEntries(for: .simplifiedChinese)
        let zhHant = localizableEntries(for: .traditionalChinese)

        #expect(en["settings.shortcuts.action.quickSaveToExcerpt"] == "Quick Save to Excerpt List")
        #expect(zhHans["settings.shortcuts.action.quickSaveToExcerpt"] == "快速保存到摘录集")
        #expect(zhHant["settings.shortcuts.action.quickSaveToExcerpt"] == "快速儲存到摘錄集")

        #expect(en["toast.excerpt.no_available_lists"] == "No Available Excerpt Lists")
        #expect(zhHans["toast.excerpt.no_available_lists"] == "没有可用的摘录集")
        #expect(zhHant["toast.excerpt.no_available_lists"] == "沒有可用的摘錄集")

        let cases: [(AppLanguage, actionTitle: String, emptyListsToast: String)] = [
            (.english, "Quick Save to Excerpt List", "No Available Excerpt Lists"),
            (.simplifiedChinese, "快速保存到摘录集", "没有可用的摘录集"),
            (.traditionalChinese, "快速儲存到摘錄集", "沒有可用的摘錄集"),
        ]
        for entry in cases {
            AppLocalization.apply(entry.0)
            #expect(PlaybackShortcutAction.quickSaveToExcerpt.title == entry.actionTitle)
            let toast = ExcerptToastRequest.noAvailableLists
            #expect(toast.scenarioID == "excerpt.no_available_lists")
            #expect(toast.message == entry.emptyListsToast)
            #expect(toast.icon == .warning)
            #expect(toast.duration == ToastDuration.alert)
            #expect(!toast.message.hasSuffix("."))
            #expect(!toast.message.hasSuffix("。"))
        }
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
