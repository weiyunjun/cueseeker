import Foundation
import Testing
@testable import CueSeekerCore
@testable import CueSeekerApp

@Suite(.serialized)
@MainActor
struct WebDAVFolderDialogTests {
    private struct DialogTestFixture {
        let root: URL
        let databaseURL: URL
        let suiteName: String
        let userDefaults: UserDefaults

        init() throws {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(
                "CueSeekerWebDAVDialogTests-\(UUID().uuidString)",
                isDirectory: true
            )
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let databaseURL = root.appendingPathComponent("CueSeeker.sqlite")
            try DatabaseBootstrap.prepare(at: databaseURL)
            let suiteName = "CueSeeker.WebDAVDialogTests.\(UUID().uuidString)"
            let userDefaults = try #require(UserDefaults.temporary(suiteName: suiteName))
            self.root = root
            self.databaseURL = databaseURL
            self.suiteName = suiteName
            self.userDefaults = userDefaults
        }

        func cleanUp() {
            userDefaults.removePersistentDomainAndPlist(forName: suiteName)
            try? FileManager.default.removeItem(at: root)
        }
    }

    @Test
    func dialogValidatesInputsWithInlineMessageWithoutShowingToastOrClosingOnFailure() async throws {
        let fixture = try DialogTestFixture()
        defer { fixture.cleanUp() }

        // Blank username/password is allowed (anonymous access); if server requires auth (401),
        // it stays on Step 1, restores input state, and shows inline authentication error without toast
        let webdavClient = WebDAVClient { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            )!
            return (Data(), response)
        }
        let app = AppCoordinator(
            userDefaults: fixture.userDefaults,
            databaseURL: fixture.databaseURL,
            webdavClient: webdavClient
        )

        app.library.dialogs.openRemoteFolderDialog(for: .webdav)
        let session = try #require(app.library.webdavDialogSession)
        #expect(session.step == .connection)
        #expect(session.address.isEmpty)
        #expect(session.username.isEmpty)
        #expect(session.password.isEmpty)
        #expect(session.validationMessage == nil)
        #expect(!session.isSubmitting)

        // Invalid/empty address sets inline validation message and never shows a toast
        app.library.dialogs.confirmRemoteFolderDialog(session)
        #expect(app.library.webdavDialogSession?.id == session.id)
        #expect(session.step == .connection)
        #expect(!session.isSubmitting)
        #expect(session.validationMessage == L("webdav.error.invalid_address"))
        #expect(app.toast.visibleItems.isEmpty)

        session.address = "http://192.168.1.173:5244/115/云下载/NieR:Automata"
        app.library.dialogs.confirmRemoteFolderDialog(session)
        await session.validationTask?.value

        #expect(app.library.webdavDialogSession?.id == session.id)
        #expect(session.step == .connection)
        #expect(!session.isSubmitting)
        #expect(session.validationMessage == WebDAVError.authenticationFailed.errorDescription)
        #expect(app.toast.visibleItems.isEmpty)

        // Switching language while the dialog stays open immediately re-localizes the error,
        // and encoding under a non-English language renders localized copy directly.
        defer { AppLocalization.apply(.english) }
        AppLocalization.apply(.simplifiedChinese)
        session.refreshLocalizedValidationMessage()
        #expect(session.validationMessage == "WebDAV 认证失败，请检查用户名和密码。")

        AppLocalization.apply(.traditionalChinese)
        session.refreshLocalizedValidationMessage()
        #expect(session.validationMessage == "WebDAV 驗證失敗，請檢查使用者名稱和密碼。")

        session.setEncodedValidationError(TaskErrorCodec.encoded(for: WebDAVError.authenticationFailed))
        #expect(session.validationMessage == "WebDAV 驗證失敗，請檢查使用者名稱和密碼。")

        AppLocalization.apply(.english)
        session.refreshLocalizedValidationMessage()
        #expect(session.validationMessage == WebDAVError.authenticationFailed.errorDescription)
    }

    @Test
    func dialogDisablesInputsWhileWaitingAndAllowsImmediateCancel() async throws {
        let fixture = try DialogTestFixture()
        defer { fixture.cleanUp() }

        let gate = DispatchSemaphore(value: 0)
        let webdavClient = WebDAVClient { request in
            _ = gate.wait(timeout: .now() + 5)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 207,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            )!
            return (Data(), response)
        }
        let app = AppCoordinator(
            userDefaults: fixture.userDefaults,
            databaseURL: fixture.databaseURL,
            webdavClient: webdavClient
        )

        app.library.dialogs.openRemoteFolderDialog(for: .webdav)
        let session = try #require(app.library.webdavDialogSession)
        session.address = "http://192.168.1.173:5244/115/云下载/NieR:Automata"
        session.username = "admin"
        session.password = "secret"

        app.library.dialogs.confirmRemoteFolderDialog(session)
        #expect(session.isSubmitting)
        #expect(session.validationTask != nil)

        // Cancel while validation is in flight immediately closes dialog
        app.library.dialogs.closeRemoteFolderDialog()
        gate.signal()

        #expect(app.library.webdavDialogSession == nil)
        #expect(!session.isSubmitting)
    }

    @Test
    func dialogConnectEntersBrowserStepAndAddingWithoutSelectionAddsCurrentDirectory() async throws {
        let fixture = try DialogTestFixture()
        defer { fixture.cleanUp() }

        let rootAddress = "192.168.1.173:5244/115/%E4%BA%91%E4%B8%8B%E8%BD%BD/NieR:Automata"
        let rootURL = try #require(WebDAVAddress.parseURL(from: rootAddress))
        defer { WebDAVConfigurationStore.shared.remove(url: rootURL) }

        let webdavClient = WebDAVClient { request in
            #expect(request.url?.scheme == "http")
            let xml = """
            <?xml version="1.0" encoding="utf-8"?>
            <D:multistatus xmlns:D="DAV:">
              <D:response>
                <D:href>/115/%E4%BA%91%E4%B8%8B%E8%BD%BD/NieR:Automata/</D:href>
                <D:propstat>
                  <D:prop>
                    <D:resourcetype><D:collection/></D:resourcetype>
                  </D:prop>
                  <D:status>HTTP/1.1 200 OK</D:status>
                </D:propstat>
              </D:response>
            </D:multistatus>
            """
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 207,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/xml"]
            )!
            return (Data(xml.utf8), response)
        }
        let app = AppCoordinator(
            userDefaults: fixture.userDefaults,
            databaseURL: fixture.databaseURL,
            webdavClient: webdavClient
        )

        app.library.dialogs.openRemoteFolderDialog(for: .webdav)
        let session = try #require(app.library.webdavDialogSession)
        session.address = rootAddress
        #expect(session.address == "192.168.1.173:5244/115/云下载/NieR:Automata")
        session.username = ""
        session.password = ""

        // Step 1 Connect without scheme -> auto-completes http:// in background without mutating session.address
        app.library.dialogs.confirmRemoteFolderDialog(session)
        await session.validationTask?.value

        #expect(app.library.webdavDialogSession?.id == session.id)
        #expect(session.step == .browser)
        #expect(session.address == "192.168.1.173:5244/115/云下载/NieR:Automata")
        #expect(session.breadcrumbNodes.map(\.title) == ["NieR:Automata"])
        #expect(session.canAddInBrowser)
        #expect(session.selectedFolderPaths.isEmpty)

        // Step 2 Add with nothing selected -> adds current directory ("NieR:Automata")
        app.tasks.runAddFolder = { folders, _ in
            await MainActor.run {
                for folder in folders {
                    app.indexing.appendFolder(folder)
                }
            }
            return TaskIndexResult(videoCount: 1, subtitleCount: 1)
        }
        app.library.dialogs.confirmRemoteFolderDialog(session)
        await app.tasks.waitUntilIdle()

        #expect(app.library.webdavDialogSession == nil)
        let savedConfig = try #require(WebDAVConfigurationStore.shared.config(for: rootURL))
        #expect(savedConfig.name == "NieR:Automata")
        #expect(savedConfig.username.isEmpty)
        #expect(savedConfig.password.isEmpty)
        #expect(savedConfig.basicAuthorizationValue == nil)
        #expect(IndexingStore.displayName(for: rootURL) == "NieR:Automata")
        #expect(app.indexing.containsFolder(rootURL))
    }

    @Test
    func addingEmptyWebDAVFolderCleansUpUnusedConfigAndDoesNotJoinSelectedFolders() async throws {
        let fixture = try DialogTestFixture()
        defer { fixture.cleanUp() }

        let rootAddress = "192.168.1.174:5244/115/EmptyRemoteFolder"
        let rootURL = try #require(WebDAVAddress.parseURL(from: rootAddress))
        defer { WebDAVConfigurationStore.shared.remove(url: rootURL) }

        let webdavClient = WebDAVClient { request in
            let xml = """
            <?xml version="1.0" encoding="utf-8"?>
            <D:multistatus xmlns:D="DAV:">
              <D:response>
                <D:href>/115/EmptyRemoteFolder/</D:href>
                <D:propstat>
                  <D:prop>
                    <D:resourcetype><D:collection/></D:resourcetype>
                  </D:prop>
                  <D:status>HTTP/1.1 200 OK</D:status>
                </D:propstat>
              </D:response>
            </D:multistatus>
            """
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 207,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/xml"]
            )!
            return (Data(xml.utf8), response)
        }
        let app = AppCoordinator(
            userDefaults: fixture.userDefaults,
            databaseURL: fixture.databaseURL,
            webdavClient: webdavClient
        )

        app.library.dialogs.openRemoteFolderDialog(for: .webdav)
        let session = try #require(app.library.webdavDialogSession)
        session.address = rootAddress

        app.library.dialogs.confirmRemoteFolderDialog(session)
        await session.validationTask?.value
        #expect(session.step == .browser)

        app.library.dialogs.confirmRemoteFolderDialog(session)
        await app.tasks.waitUntilIdle()

        #expect(!app.indexing.containsFolder(rootURL))
        #expect(WebDAVConfigurationStore.shared.config(for: rootURL) == nil)
        let completed = try #require(app.tasks.completed.first)
        #expect(completed.kind == .addFolder)
        #expect(completed.videoCount == 0)
        #expect(completed.itemCount == 0)
    }

    @Test
    func stepTwoSupportsDrillDownBreadcrumbBackPreservingInputsAndMultiFolderQueueingInDisplayOrder() async throws {
        let fixture = try DialogTestFixture()
        defer { fixture.cleanUp() }

        let rootURL = try #require(WebDAVAddress.parseURL(from: "http://192.168.1.5:5244/dav/115/动漫"))
        let showAURL = try #require(WebDAVAddress.parseURL(from: "http://192.168.1.5:5244/dav/115/动漫/01. 进击的巨人"))
        let showBURL = try #require(WebDAVAddress.parseURL(from: "http://192.168.1.5:5244/dav/115/动漫/02. 葬送的芙莉莲"))
        let showCURL = try #require(WebDAVAddress.parseURL(from: "http://192.168.1.5:5244/dav/115/动漫/03. 孤独摇滚"))
        defer {
            WebDAVConfigurationStore.shared.remove(url: rootURL)
            WebDAVConfigurationStore.shared.remove(url: showAURL)
            WebDAVConfigurationStore.shared.remove(url: showBURL)
            WebDAVConfigurationStore.shared.remove(url: showCURL)
        }

        var shouldFailSubfolderLoad = false
        let webdavClient = WebDAVClient { request in
            let decodedPath = (request.url?.path.removingPercentEncoding ?? request.url?.path ?? "")
                .precomposedStringWithCanonicalMapping
            if shouldFailSubfolderLoad && decodedPath.contains("01. 进击的巨人") {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 500,
                    httpVersion: "HTTP/1.1",
                    headerFields: nil
                )!
                return (Data(), response)
            }

            let xml: String
            if decodedPath.contains("01. 进击的巨人") {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response>
                    <D:href>/dav/115/动漫/01.%20进击的巨人/</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/dav/115/动漫/01.%20进击的巨人/S01E01.mkv</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype/></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/dav/115/动漫/01.%20进击的巨人/S01E01.srt</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype/></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                </D:multistatus>
                """
            } else {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response>
                    <D:href>/dav/115/动漫/</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/dav/115/动漫/01.%20进击的巨人/</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/dav/115/动漫/02.%20葬送的芙莉莲/</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/dav/115/动漫/03.%20孤独摇滚/</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/dav/115/动漫/Preview.mp4</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype/></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                </D:multistatus>
                """
            }

            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 207,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/xml"]
            )!
            return (Data(xml.utf8), response)
        }
        let app = AppCoordinator(
            userDefaults: fixture.userDefaults,
            databaseURL: fixture.databaseURL,
            webdavClient: webdavClient
        )

        app.library.dialogs.openRemoteFolderDialog(for: .webdav)
        let session = try #require(app.library.webdavDialogSession)
        session.address = rootURL.mediaPath
        session.username = "user1"
        session.password = "pass1"

        app.library.dialogs.confirmRemoteFolderDialog(session)
        await session.validationTask?.value

        #expect(session.step == .browser)
        #expect(session.breadcrumbNodes.map(\.title) == ["动漫"])
        #expect(session.items.map(\.name) == ["01. 进击的巨人", "02. 葬送的芙莉莲", "03. 孤独摇滚", "Preview.mp4"])

        // File items cannot be selected
        let fileItem = try #require(session.items.last)
        session.toggleFolderSelection(fileItem)
        #expect(session.selectedFolderPaths.isEmpty)

        // Select folders in reverse order (03 then 01) -> targetFoldersToAdd preserves top-to-bottom display order (01 then 03)
        let folder1 = session.items[0]
        let folder3 = session.items[2]
        session.toggleFolderSelection(folder3)
        session.toggleFolderSelection(folder1)
        #expect(session.targetFoldersToAdd() == [showAURL.standardizedMediaURL, showCURL.standardizedMediaURL])

        // Double-clicking a subfolder clears selection and updates breadcrumb; failure disables Add
        // and localizes directory errors dynamically across languages.
        shouldFailSubfolderLoad = true
        app.library.dialogs.openRemoteSubfolder(folder1, in: session)
        #expect(session.selectedFolderPaths.isEmpty)
        await session.directoryTask?.value
        #expect(session.breadcrumbNodes.map(\.title) == ["动漫", "01. 进击的巨人"])
        #expect(session.directoryErrorMessage == "WebDAV server returned HTTP 500.")
        #expect(!session.canAddInBrowser)
        do {
            defer { AppLocalization.apply(.english) }
            AppLocalization.apply(.simplifiedChinese)
            session.refreshLocalizedValidationMessage()
            #expect(session.directoryErrorMessage == "WebDAV 服务器返回 HTTP 500。")
            AppLocalization.apply(.traditionalChinese)
            session.refreshLocalizedValidationMessage()
            #expect(session.directoryErrorMessage == "WebDAV 伺服器傳回 HTTP 500。")
            AppLocalization.apply(.english)
            session.refreshLocalizedValidationMessage()
            #expect(session.directoryErrorMessage == "WebDAV server returned HTTP 500.")
        }

        // Clicking root breadcrumb node navigates back to root and clears error
        shouldFailSubfolderLoad = false
        let rootNode = try #require(session.breadcrumbNodes.first)
        app.library.dialogs.navigateRemoteBreadcrumb(to: rootNode, in: session)
        await session.directoryTask?.value
        #expect(session.breadcrumbNodes.map(\.title) == ["动漫"])
        #expect(session.directoryErrorMessage == nil)
        #expect(session.canAddInBrowser)

        // Select a folder, then click Back -> returns to Step 1, clears selection, and preserves inputs
        session.toggleFolderSelection(folder1)
        #expect(!session.selectedFolderPaths.isEmpty)
        app.library.dialogs.navigateBackInRemoteFolderDialog(session)
        #expect(session.step == .connection)
        #expect(session.selectedFolderPaths.isEmpty)
        #expect(session.address == rootURL.mediaPath)
        #expect(session.username == "user1")
        #expect(session.password == "pass1")

        // Reconnect and select two folders (03 and 01) -> queues 2 Add Folder tasks in display order (01 running, 03 queued)
        app.library.dialogs.confirmRemoteFolderDialog(session)
        await session.validationTask?.value
        session.toggleFolderSelection(session.items[2])
        session.toggleFolderSelection(session.items[0])

        let gate = DispatchSemaphore(value: 0)
        var startedFolders: [URL] = []
        app.tasks.runAddFolder = { folders, _ in
            let folder = folders[0]
            await MainActor.run {
                startedFolders.append(folder)
            }
            if startedFolders.count == 1 {
                await Task.detached {
                    _ = gate.wait(timeout: .now() + 5)
                }.value
            }
            await MainActor.run {
                app.indexing.appendFolder(folder)
            }
            return TaskIndexResult(videoCount: 1, subtitleCount: 1)
        }

        app.library.dialogs.confirmRemoteFolderDialog(session)
        #expect(app.library.webdavDialogSession == nil)
        #expect(app.tasks.current.count == 2)
        #expect(app.tasks.current[0].record.kind == .addFolder)
        #expect(app.tasks.current[0].record.state == .running)
        #expect(app.tasks.current[0].record.oldPaths == [showAURL.mediaPath])
        #expect(app.tasks.current[1].record.kind == .addFolder)
        #expect(app.tasks.current[1].record.state == .queued)
        #expect(app.tasks.current[1].record.oldPaths == [showCURL.mediaPath])

        gate.signal()
        await app.tasks.waitUntilIdle()

        #expect(startedFolders == [showAURL.standardizedMediaURL, showCURL.standardizedMediaURL])
        #expect(app.tasks.completed.count == 2)
    }

    @Test
    func alreadyAddedFolderRulesDisableSelectionAllowSubfolderInspectionAndUpdateAddButtonTitle() async throws {
        let fixture = try DialogTestFixture()
        defer { fixture.cleanUp() }

        let rootURL = try #require(WebDAVAddress.parseURL(from: "http://192.168.1.5:5244/dav/115/动漫"))
        let showAURL = try #require(WebDAVAddress.parseURL(from: "http://192.168.1.5:5244/dav/115/动漫/01. 进击的巨人"))
        let showBURL = try #require(WebDAVAddress.parseURL(from: "http://192.168.1.5:5244/dav/115/动漫/02. 葬送的芙莉莲"))

        let webdavClient = WebDAVClient { request in
            let decodedPath = (request.url?.path.removingPercentEncoding ?? request.url?.path ?? "")
                .precomposedStringWithCanonicalMapping
            let xml: String
            if decodedPath.contains("01. 进击的巨人") {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response>
                    <D:href>/dav/115/动漫/01.%20进击的巨人/</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/dav/115/动漫/01.%20进击的巨人/S01E01.mkv</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype/></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                </D:multistatus>
                """
            } else if decodedPath.contains("02. 葬送的芙莉莲") {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response>
                    <D:href>/dav/115/动漫/02.%20葬送的芙莉莲/</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/dav/115/动漫/02.%20葬送的芙莉莲/S01E01.mkv</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype/></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                </D:multistatus>
                """
            } else {
                xml = """
                <?xml version="1.0" encoding="utf-8"?>
                <D:multistatus xmlns:D="DAV:">
                  <D:response>
                    <D:href>/dav/115/动漫/</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/dav/115/动漫/01.%20进击的巨人/</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                  <D:response>
                    <D:href>/dav/115/动漫/02.%20葬送的芙莉莲/</D:href>
                    <D:propstat>
                      <D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop>
                      <D:status>HTTP/1.1 200 OK</D:status>
                    </D:propstat>
                  </D:response>
                </D:multistatus>
                """
            }
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 207,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/xml"]
            )!
            return (Data(xml.utf8), response)
        }
        let app = AppCoordinator(
            userDefaults: fixture.userDefaults,
            databaseURL: fixture.databaseURL,
            webdavClient: webdavClient
        )

        // Pre-populate showBURL as an already-added root folder in Library
        app.indexing.appendFolder(showBURL)

        app.library.dialogs.openRemoteFolderDialog(for: .webdav)
        let session = try #require(app.library.webdavDialogSession)
        session.address = rootURL.mediaPath
        app.library.dialogs.confirmRemoteFolderDialog(session)
        await session.validationTask?.value

        #expect(session.step == .browser)
        #expect(session.items.count == 2)
        let folderA = session.items[0]
        let folderB = session.items[1]

        // folderA is not added -> enabled; folderB is already added -> disabled for selection
        #expect(!session.isFolderItemDisabled(folderA))
        #expect(session.isFolderItemDisabled(folderB))

        // Disabled folderB cannot be selected, but CAN be navigated into via its right enter button
        session.toggleFolderSelection(folderB)
        #expect(session.selectedFolderPaths.isEmpty)
        app.library.dialogs.openRemoteSubfolder(folderB, in: session)
        await session.directoryTask?.value
        #expect(session.breadcrumbNodes.map(\.title) == ["动漫", "02. 葬送的芙莉莲"])
        #expect(!session.canAddInBrowser)
        #expect(session.browserAddButtonTitle == L("remote.browser.add_current_folder"))

        // Return to root via breadcrumb
        let initialRootNode = try #require(session.breadcrumbNodes.first)
        app.library.dialogs.navigateRemoteBreadcrumb(to: initialRootNode, in: session)
        await session.directoryTask?.value
        #expect(session.breadcrumbNodes.map(\.title) == ["动漫"])

        // When selectedFolderPaths is empty, because folderA is still enabled and current directory is not added,
        // canAddInBrowser is true, button title is "Add Current Folder", and targetFoldersToAdd returns [currentDirectoryURL]
        #expect(session.canAddInBrowser)
        #expect(session.browserAddButtonTitle == L("remote.browser.add_current_folder"))
        #expect(session.targetFoldersToAdd() == [rootURL.standardizedMediaURL])

        // Selecting folderA toggles selection without navigating into the folder
        session.toggleFolderSelection(folderA)
        #expect(session.selectedFolderPaths == [folderA.id])
        #expect(session.browserAddButtonTitle == L("remote.browser.add_folders.one"))
        #expect(session.breadcrumbNodes.map(\.title) == ["动漫"])
        #expect(session.targetFoldersToAdd() == [showAURL.standardizedMediaURL])

        // If 2 enabled folders are selected, button title uses plural format
        app.indexing.selectedFolders = []
        session.existingRootFolders = []
        session.toggleFolderSelection(folderB)
        #expect(session.activeSelectedFolderItems.count == 2)
        #expect(session.browserAddButtonTitle == L("remote.browser.add_folders.other", 2))
        app.indexing.selectedFolders = [showBURL]
        session.existingRootFolders = [showBURL]

        // Opening folderA navigates into the subfolder and clears previous selections
        app.library.dialogs.openRemoteSubfolder(folderA, in: session)
        #expect(session.selectedFolderPaths.isEmpty)
        await session.directoryTask?.value
        #expect(session.breadcrumbNodes.map(\.title) == ["动漫", "01. 进击的巨人"])

        // Navigate back to root via breadcrumb
        let rootNode = try #require(session.breadcrumbNodes.first)
        app.library.dialogs.navigateRemoteBreadcrumb(to: rootNode, in: session)
        await session.directoryTask?.value
        #expect(session.breadcrumbNodes.map(\.title) == ["动漫"])

        // If all subfolders in the current directory are already added (disabled) and nothing is selected,
        // canAddInBrowser is false and targetFoldersToAdd() is empty.
        app.indexing.appendFolder(showAURL)
        session.existingRootFolders = app.indexing.selectedFolders
        #expect(session.isFolderItemDisabled(folderA))
        #expect(session.isFolderItemDisabled(folderB))
        #expect(session.selectedFolderPaths.isEmpty)
        #expect(!session.canAddInBrowser)
        #expect(session.targetFoldersToAdd().isEmpty)

        // If the current directory itself (or an ancestor) is already added:
        // all subfolders inside it are also covered/disabled, and even in a folder without subfolders,
        // canAddInBrowser is false and targetFoldersToAdd() is empty.
        app.indexing.selectedFolders = [rootURL.standardizedMediaURL]
        session.existingRootFolders = app.indexing.selectedFolders
        #expect(session.isFolderAlreadyAdded(rootURL))
        #expect(session.isFolderItemDisabled(folderA))
        #expect(!session.canAddInBrowser)
        #expect(session.targetFoldersToAdd().isEmpty)

        // Even if current directory has no subfolders (e.g. only media files), if current directory is already added,
        // canAddInBrowser remains false and targetFoldersToAdd() is empty.
        session.items = [
            WebDAVBrowserItem(
                url: rootURL.appendingPathComponent("Preview.mp4"),
                name: "Preview.mp4",
                kind: .video
            )
        ]
        #expect(!session.canAddInBrowser)
        #expect(session.targetFoldersToAdd().isEmpty)
    }
}

