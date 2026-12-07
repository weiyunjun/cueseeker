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

        #expect(en["excerpt.view_in_excerpt"] == "View in Excerpt")
        #expect(zhHans["excerpt.view_in_excerpt"] == "在摘录中查看")
        #expect(zhHant["excerpt.view_in_excerpt"] == "在摘錄中檢視")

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
                "The excerpt list “%@” and its excerpts will be deleted. The original cues will not be deleted."
            ),
            ("excerpt.list_count.one", "1 excerpt list"),
            ("excerpt.list_count.other", "%d excerpt lists"),
            ("excerpt.list.not_found", "This excerpt list is no longer in the library."),
            (
                "excerpt.remove.message",
                "This cue will be removed from this excerpt list. The original cue will not be deleted."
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

        #expect(en["playback.command_panel.exit_cueseeker"] == "Exit CueSeeker")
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

        #expect(en["playback.hud.seek_forward"] == "Forward %ds")
        #expect(zhHans["playback.hud.seek_forward"] == "快进 %d秒")
        #expect(zhHant["playback.hud.seek_forward"] == "快轉 %d秒")

        #expect(en["playback.hud.seek_backward"] == "Backward %ds")
        #expect(zhHans["playback.hud.seek_backward"] == "快退 %d秒")
        #expect(zhHant["playback.hud.seek_backward"] == "倒轉 %d秒")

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

        #expect(en["playback.hud.previous_result.multiple"] == "Previous Result ×%d")
        #expect(zhHans["playback.hud.previous_result.multiple"] == "上一条结果 ×%d")
        #expect(zhHant["playback.hud.previous_result.multiple"] == "上一筆結果 ×%d")

        #expect(en["playback.hud.next_result.multiple"] == "Next Result ×%d")
        #expect(zhHans["playback.hud.next_result.multiple"] == "下一条结果 ×%d")
        #expect(zhHant["playback.hud.next_result.multiple"] == "下一筆結果 ×%d")

        #expect(en["playback.hud.previous_excerpt.multiple"] == "Previous Excerpt ×%d")
        #expect(zhHans["playback.hud.previous_excerpt.multiple"] == "上一条摘录 ×%d")
        #expect(zhHant["playback.hud.previous_excerpt.multiple"] == "上一條摘錄 ×%d")

        #expect(en["playback.hud.next_excerpt.multiple"] == "Next Excerpt ×%d")
        #expect(zhHans["playback.hud.next_excerpt.multiple"] == "下一条摘录 ×%d")
        #expect(zhHant["playback.hud.next_excerpt.multiple"] == "下一條摘錄 ×%d")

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
