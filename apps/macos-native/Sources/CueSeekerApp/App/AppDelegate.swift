import AppKit
import QuartzCore
import SwiftUI
import CueSeekerCore
import CueSeekerPlayback

extension Notification.Name {
    static let cueSeekerShowSettings = Notification.Name("cueSeekerShowSettings")
    static let cueSeekerAppLanguageChanged = Notification.Name("cueSeekerAppLanguageChanged")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private struct ManagedWindowResizeState {
        var settledFrame: CGRect
        var isFullscreenTransitioning = false
    }

    private var window: NSWindow?
    private var settingsWindow: NSWindow?
    private weak var pendingForegroundWindow: NSWindow?
    private var windowResizeStates: [ObjectIdentifier: ManagedWindowResizeState] = [:]
    private let appState = AppCoordinator()
    private var controllerInputMonitor: GameControllerInputMonitor?
    private var pendingURLSchemeString: String?
    private var initialMainWindowFrame: NSRect?
    private var hasScheduledDeferredStartupTasks = false
#if DEBUG
    private var debugE2EController: DebugE2EController?
#endif

    static func resolvedInitialMainWindowFrame(visibleFrame: NSRect? = NSScreen.main?.visibleFrame) -> NSRect {
        let minW = AppShellLayout.minimumWindowWidth, minH = AppShellLayout.minimumWindowHeight
        guard let v = visibleFrame, v.width.isFinite, v.width > 0, v.height.isFinite, v.height > 0 else {
            return NSRect(x: 0, y: 0, width: max(minW, AppShellLayout.defaultWindowWidth), height: max(minH, 720))
        }
        return NSRect(x: v.origin.x, y: v.origin.y, width: max(minW, v.width), height: max(minH, v.height))
    }

    static func startInitialLaunchDataLoad(for appState: AppCoordinator, windowSize: CGSize) {
        guard appState.startupError == nil else { return }
        appState.initialLaunchWindowSize = windowSize
        _ = appState.workbenchLayout.syncCompactWindow(width: windowSize.width, collapsesSidebar: true)
        let surface = WorkbenchPresentedSurface.current(from: appState.workbenchLayout.route)
        let startedAt = DebugInteractionLatencyProbe.processLaunchStartedAt ?? DebugInteractionLatencyProbe.now()
        DebugInteractionLatencyProbe.beginNavigation(domain: "workbench", from: "launch", to: surface.diagnosticLabel, trigger: "app_launch", startedAt: startedAt)
        DebugInteractionLatencyProbe.markNavigationSyncPrepFinished(domain: "workbench", to: surface.diagnosticLabel)
        switch surface {
        case .libraryRoot: appState.library.hydrateCompleteLibraryAsync()
        case .recent(.videos): appState.library.hydrateTestRecentWatchingAsync()
        case .recent(.excerpts), .excerptOverview: appState.excerpt.loadListOverviewIfNeeded()
        default: break
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL)
        )
        let targetFrame = Self.resolvedInitialMainWindowFrame()
        initialMainWindowFrame = targetFrame
        Self.startInitialLaunchDataLoad(for: appState, windowSize: targetFrame.size)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let buildVersion = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        let osVersionString = "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
        let memoryGB = Int((Double(ProcessInfo.processInfo.physicalMemory) / (1024 * 1024 * 1024)).rounded())
        let maxEDRHeadroom = NSScreen.main?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1.0
        let mainDisplayHDR = maxEDRHeadroom > 1.0
        AppLogger.shared.info(
            .app,
            "App launched",
            fields: [
                ("version", "\(shortVersion)(\(buildVersion))"),
                ("build", AppBuildConfiguration.current.rawValue),
                ("telemetry", AppDiagnosticTelemetryCollectionMode.current.rawValue),
                ("macOS", osVersionString),
                ("arch", Self.hardwareArchitectureString()),
                ("chip", Self.hardwareChipBrandString()),
                ("memory_gb", "\(memoryGB)"),
                ("main_display_hdr", mainDisplayHDR ? "1" : "0"),
                ("max_edr_headroom", String(format: "%.2f", maxEDRHeadroom))
            ]
        )
        DebugInteractionLatencyProbe.startMainRunLoopObserver()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(showSettingsFromNotification(_:)),
            name: .cueSeekerShowSettings,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applyLanguageChange(_:)),
            name: .cueSeekerAppLanguageChanged,
            object: nil
        )
        configureMainMenu()
        let launchesFromPendingURLScheme = pendingURLSchemeString != nil
        createMainWindow(showImmediately: !launchesFromPendingURLScheme)
        configureControllerInput()
        consumePendingURLScheme()
        if !launchesFromPendingURLScheme {
            presentMainWindow()
        }
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  let targetWindow = self.pendingForegroundWindow,
                  targetWindow.isVisible,
                  !targetWindow.isMiniaturized
            else {
                return
            }
            if !NSApp.isActive || !targetWindow.isKeyWindow {
                NSRunningApplication.current.activate(
                    options: [.activateAllWindows, .activateIgnoringOtherApps]
                )
                NSApp.activate(ignoringOtherApps: true)
                targetWindow.makeKeyAndOrderFront(nil)
            }
        }
#if DEBUG
        configureDebugE2EIfRequested()
#endif
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard let targetWindow = pendingForegroundWindow,
              targetWindow.isVisible,
              !targetWindow.isMiniaturized
        else {
            pendingForegroundWindow = nil
            return
        }
        targetWindow.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self, weak targetWindow] in
            guard let self,
                  let targetWindow,
                  self.pendingForegroundWindow === targetWindow,
                  targetWindow.isVisible,
                  !targetWindow.isMiniaturized
            else {
                return
            }
            if NSApp.isActive, !targetWindow.isKeyWindow {
                targetWindow.makeKeyAndOrderFront(nil)
            }
            self.pendingForegroundWindow = nil
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// Only a Confirmation keeps the App open: Cmd+Q and the Dock's Quit do
    /// nothing while one is up. The system's own quit — log out, restart,
    /// shut down — is never held; the confirmed action simply does not run.
    /// See `docs/human/requirements/20260911-UI-In-Window Dialogs And Only
    /// Confirmation Blocks Closing.md`.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard appState.isBlockingConfirmationPresented,
              !Self.isSystemQuit(NSAppleEventManager.shared().currentAppleEvent)
        else {
            return .terminateNow
        }
        return .terminateCancel
    }

    /// The system states why it asks the App to quit; Cmd+Q and the Dock do
    /// not.
    private static func isSystemQuit(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event,
              event.eventClass == AEEventClass(kCoreEventClass),
              event.eventID == AEEventID(kAEQuitApplication)
        else {
            return false
        }
        let keyword = AEKeyword(kAEQuitReason)
        let reason = event.paramDescriptor(forKeyword: keyword)
            ?? event.attributeDescriptor(forKeyword: keyword)
        guard let reason = reason?.enumCodeValue else {
            return false
        }
        return [kAEShutDown, kAERestart, kAEReallyLogOut, kAEQuitAll]
            .map { OSType($0) }
            .contains(reason)
    }

    func applicationWillTerminate(_ notification: Notification) {
        controllerInputMonitor?.stop()
        controllerInputMonitor = nil
        NotificationCenter.default.removeObserver(self)
        NSAppleEventManager.shared().removeEventHandler(
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
        appState.settings.handleAppWillTerminate()
        appState.saveCurrentLibraryPlaybackHistorySynchronously()
        appState.playback.playbackFullscreenManager.exitFullscreen()
        AppLogger.shared.info(.app, "App terminating")
        AppLogger.shared.flush()
    }

    @objc private func handleGetURLEvent(
        _ event: NSAppleEventDescriptor,
        withReplyEvent replyEvent: NSAppleEventDescriptor
    ) {
        guard let urlString = event.paramDescriptor(
            forKeyword: AEKeyword(keyDirectObject)
        )?.stringValue
        else {
            return
        }

        guard window != nil else {
            pendingURLSchemeString = urlString
            appState.cancelInitialLaunchDataLoad()
            return
        }
        executeURLScheme(urlString)
    }

    private func consumePendingURLScheme() {
        guard let urlString = pendingURLSchemeString else {
            return
        }
        pendingURLSchemeString = nil
        executeURLScheme(urlString)
    }

    private func executeURLScheme(_ urlString: String) {
        appState.handleURLSchemeURLString(urlString) { [weak self] in
            self?.presentMainWindow()
            if self?.appState.isPlaybackPageVisible == true {
                self?.scheduleDeferredStartupTasksIfNeeded()
            }
        }
    }

    private func scheduleDeferredStartupTasksIfNeeded() {
        guard !hasScheduledDeferredStartupTasks else { return }
        hasScheduledDeferredStartupTasks = true
        let (appState, coverDir, dbURL, bootstrapped) = (
            self.appState, appState.library.libraryCoverDirectory, appState.databaseURL, appState.isDatabaseBootstrapped
        )
        DispatchQueue.main.async {
            Task.detached(priority: .utility) {
                await LibraryCoverImagePipeline.shared.waitForActivePrewarm(domain: "workbench")
                AppLogger.shared.performStartupMaintenance()
                GitHubReleaseUpdateChecker.clearUpdatesCacheDirectory()
                AppCoordinator.adoptPreRenameExcerptCoversIfNeeded(coverDirectory: coverDir, databaseURL: dbURL, isDatabaseBootstrapped: bootstrapped)
                PlaybackPlayer.warmUpSubtitleEnvironmentInBackground()
                await MainActor.run {
                    appState.playback.ensurePlayerInitialized()
                    _ = appState.playback.player?.renderView
                }
            }
        }
    }

    private func presentMainWindow() {
        activateWindowForForeground(window)
    }

    private func activateWindowForForeground(_ targetWindow: NSWindow?, sender: Any? = nil) {
        guard let targetWindow else {
            return
        }
        let isMiniaturized = targetWindow.isMiniaturized
        pendingForegroundWindow = isMiniaturized ? nil : targetWindow
        NSRunningApplication.current.activate(
            options: [.activateAllWindows, .activateIgnoringOtherApps]
        )
        NSApp.activate(ignoringOtherApps: true)
        if isMiniaturized {
            targetWindow.deminiaturize(sender)
            return
        }
        targetWindow.makeKeyAndOrderFront(sender)

        DispatchQueue.main.async { [weak self, weak targetWindow] in
            guard let self,
                  let targetWindow,
                  self.pendingForegroundWindow === targetWindow,
                  targetWindow.isVisible,
                  !targetWindow.isMiniaturized
            else {
                return
            }
            if !NSApp.isActive || !targetWindow.isKeyWindow {
                NSRunningApplication.current.activate(
                    options: [.activateAllWindows, .activateIgnoringOtherApps]
                )
                NSApp.activate(ignoringOtherApps: true)
                targetWindow.makeKeyAndOrderFront(nil)
            }
            if NSApp.isActive && targetWindow.isKeyWindow {
                self.pendingForegroundWindow = nil
            }
        }
    }

    private func createMainWindow(showImmediately: Bool) {
        let contentView = ContentView(onFirstScreenReady: { [weak self] in self?.scheduleDeferredStartupTasksIfNeeded() })
            .environmentObject(appState)
            .environmentObject(appState.workbenchLayout)
            .environmentObject(appState.workbenchLayout.route)
            .environmentObject(appState.settings)
            .environmentObject(appState.settings.playbackShortcuts)
            .environmentObject(appState.settings.cueGroupPresentation)
            .environmentObject(appState.settings.localization)
            .environmentObject(appState.indexing)
            .environmentObject(appState.excerpt)
            .environmentObject(appState.library)
            .environmentObject(appState.search)
            .environmentObject(appState.playback)
            .environmentObject(appState.playback.routeVisibility)
            .environmentObject(appState.filterDialog)
            .environmentObject(appState.workbenchAccessibility)

        let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        let visibleFrame = NSScreen.main?.visibleFrame
        let targetFrame = initialMainWindowFrame ?? Self.resolvedInitialMainWindowFrame(visibleFrame: visibleFrame)
        initialMainWindowFrame = nil
        _ = appState.workbenchLayout.syncCompactWindow(width: targetFrame.width, collapsesSidebar: true)
        let window = CueSeekerMainWindow(
            contentRect: NSWindow.contentRect(forFrameRect: targetFrame, styleMask: styleMask),
            styleMask: styleMask, backing: .buffered, defer: false
        )
        window.onMouseDownClearAccessibility = { [appState, weak window] clickedInsideFocusedTextInput in
            MainActor.assumeIsolated {
                let wasSearchFocused = appState.workbenchAccessibility.isTextInputActive(
                    AccessibilityNodeID.commandPanelSearchField,
                    in: .commandPanel(.root)
                )
                let shouldRestoreCommandPanelRootFocus = appState.playback.commandPanelPresentation?.page == .root
                    && appState.workbenchAccessibility.isPlaybackActive
                    && !appState.interfaceLayers.hasOpenDialog
                    && !appState.interfaceLayers.hasUncoveredOpenMenu
                    && !(wasSearchFocused && clickedInsideFocusedTextInput)
                _ = appState.workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
                if shouldRestoreCommandPanelRootFocus {
                    if wasSearchFocused {
                        appState.workbenchAccessibility.focusTextInput(
                            nodeID: AccessibilityNodeID.commandPanelSearchField,
                            in: .commandPanel(.root),
                            selectsAll: true
                        )
                    } else {
                        DispatchQueue.main.async { [appState, weak window] in
                            MainActor.assumeIsolated {
                                guard let window,
                                      window.isKeyWindow,
                                      appState.playback.commandPanelPresentation?.page == .root,
                                      !appState.interfaceLayers.hasOpenDialog,
                                      !appState.interfaceLayers.hasUncoveredOpenMenu,
                                      !appState.workbenchAccessibility.isPlaybackActive
                                else {
                                    return
                                }
                                if appState.workbenchAccessibility.isTextInputActive(
                                    AccessibilityNodeID.commandPanelSearchField,
                                    in: .commandPanel(.root)
                                ) {
                                    return
                                }
                                appState.workbenchAccessibility.focusTextInput(
                                    nodeID: AccessibilityNodeID.commandPanelSearchField,
                                    in: .commandPanel(.root),
                                    selectsAll: true
                                )
                            }
                        }
                    }
                }
            }
        }
        window.onPointerDragged = { [appState] in
            MainActor.assumeIsolated {
                appState.playback.chromeVisibility.notePointerDragged()
            }
        }
        window.onPointerMoved = { [appState] in
            MainActor.assumeIsolated {
                appState.playback.chromeVisibility.noteWindowPointerMoved()
            }
        }
        window.onWindowChromeDragChanged = { [appState] isActive, isResize in
            MainActor.assumeIsolated {
                appState.playback.chromeVisibility.setWindowChromeDragging(isActive, isResize: isResize)
            }
        }
        // While a menu owns input nothing under it may take the keyboard back.
        window.isFocusLocked = { [appState] in
            MainActor.assumeIsolated {
                appState.interfaceLayers.hasUncoveredOpenMenu
            }
        }
        window.isCommandPanelRootSearchFocused = { [appState] in
            MainActor.assumeIsolated {
                appState.playback.commandPanelPresentation?.page == .root
                    && !appState.interfaceLayers.hasOpenDialog
                    && !appState.interfaceLayers.hasUncoveredOpenMenu
                    && appState.workbenchAccessibility.isTextInputActive(
                        AccessibilityNodeID.commandPanelSearchField,
                        in: .commandPanel(.root)
                    )
            }
        }
        window.interfaceLayers = appState.interfaceLayers
        appState.interfaceLayers.window = window
        appState.workbenchAccessibility.mainWindow = window
        window.dialogSize = { [appState] in
            MainActor.assumeIsolated {
                appState.interfaceLayers.topDialogSize
            }
        }
        window.isWorkbenchCovered = { [appState] in
            MainActor.assumeIsolated {
                appState.interfaceLayers.isCovered(.workbenchPage)
            }
        }
        window.isLayerCovered = { [appState] layer in
            MainActor.assumeIsolated {
                appState.interfaceLayers.isCovered(layer)
            }
        }
        window.isWorkbenchDockedSidebarVisible = { [appState] width in
            MainActor.assumeIsolated {
                !AppShellLayout.isCompactWindow(width: width)
                    && appState.workbenchLayout.isSidebarVisible
            }
        }
        window.handlesFullscreenRequest = { [appState] in
            MainActor.assumeIsolated {
                guard appState.playback.isPlaybackPageVisible,
                      appState.playback.playbackFullscreenManager.state == .windowed
                else {
                    return false
                }
                appState.playback.togglePlaybackFullscreenFromUser()
                return true
            }
        }
        window.isWindowCloseAllowed = { [appState] in
            MainActor.assumeIsolated { !appState.isBlockingConfirmationPresented }
        }
        window.onKeyDown = { [appState, weak window] event in
            MainActor.assumeIsolated { window.map { appState.handleMainWindowKeyDown(event, in: $0) } ?? .unhandled }
        }
        window.onKeyboardHoldStateChanged = { [appState] activationState, modifierFlags in
            MainActor.assumeIsolated {
                appState.handleMainWindowKeyboardHoldStateChanged(
                    activationState: activationState,
                    modifierFlags: modifierFlags
                )
            }
        }
        window.onResignKey = { [appState] in
            MainActor.assumeIsolated { appState.endPlaybackHoldFreezeSession() }
        }
        window.onPerformKeyEquivalent = { [appState, weak window] event in
            MainActor.assumeIsolated { window.map { appState.handleMainWindowCommandKeyEquivalent(event, in: $0) } ?? false }
        }
        window.onMouseSideNavigation = { [appState, weak window] isForward in
            MainActor.assumeIsolated {
                appState.handleWorkbenchMouseSideNavigation(isForward: isForward, in: window)
            }
        }
        bindWindowSizeTransitionCallbacks(to: window)

        window.title = L("app.name")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = false
        window.acceptsMouseMovedEvents = true
        let minSize = NSSize(width: AppShellLayout.minimumWindowWidth, height: AppShellLayout.minimumWindowHeight)
        window.minSize = minSize
        window.minFullScreenContentSize = minSize
        window.delegate = self
        if visibleFrame != nil {
            window.setFrame(targetFrame, display: false)
        } else {
            window.center()
        }
        // Measured and placed before the content view is hosted: the top bar
        // reads the window controls' width on its first layout, and a reading
        // taken later would not reach a layout that never changes again.
        AppWindowControls.attach(to: window, isPrimary: true)
        let hostingView = CueSeekerHostingView(rootView: contentView)
        hostingView.sizingOptions = []
        // The window controls' band is not a safe area to the pages: every
        // page lays itself out from the window's top edge with the band's
        // token. Left as a safe area, SwiftUI drops any subtree that lies
        // wholly inside the band - a top bar of exactly the band's height
        // is neither drawn nor hit-tested.
        if #available(macOS 13.3, *) {
            hostingView.safeAreaRegions = []
        }
        window.contentView = hostingView

        #if DEBUG
        DebugFPSHUDView.attachIfRequested(to: window)
        #endif
        refreshSettledWindowSizeSnapshot(for: window)

        self.window = window
        if showImmediately {
            presentMainWindow()
        }
    }

    private func configureControllerInput() {
        let monitor = GameControllerInputMonitor(
            inputEligibility: { [weak self] in
                guard let self else {
                    return false
                }
                let isMainFocused = NSApplication.shared.isActive && self.window?.isKeyWindow == true
                let isSettingsFocused = NSApplication.shared.isActive && self.settingsWindow?.isKeyWindow == true
                return isMainFocused || isSettingsFocused
            }
        ) { [weak self] input in
            guard let self else {
                return false
            }
            let isMainFocused = NSApplication.shared.isActive && self.window?.isKeyWindow == true
            let isSettingsFocused = NSApplication.shared.isActive && self.settingsWindow?.isKeyWindow == true
            return self.appState.handleGlobalControllerInput(
                input,
                isMainWindowKey: isMainFocused,
                isSettingsWindowKey: isSettingsFocused
            )
        }
        monitor.onInputReleased = { [weak self] input in
            self?.appState.handleGlobalControllerInputReleased(input)
        }
        monitor.onControllerDisconnected = { [weak self] in
            self?.appState.handleGlobalControllerDisconnected()
        }
        controllerInputMonitor = monitor
        monitor.start()
    }

#if DEBUG
    private func configureDebugE2EIfRequested() {
        guard DebugE2EController.isRequested(), let window else {
            return
        }

        do {
            let controller = try DebugE2EController(mainWindow: window)
            debugE2EController = controller
            controller.start()
        } catch {
            DebugE2EController.reportStartupError(error)
        }
    }
#endif

    /// The menu bar and window titles are AppKit state that does not take part
    /// in SwiftUI invalidation, so they are refreshed explicitly.
    @objc private func applyLanguageChange(_ notification: Notification) {
        AppLogger.shared.info(
            .app,
            "App language changed",
            details: "language=\(appState.settings.localization.language.rawValue)"
        )
        configureMainMenu()
        window?.title = L("app.name")
        settingsWindow?.title = L("settings.window.title")
    }

    @objc private func showSettingsFromNotification(_ notification: Notification) {
        showSettings(notification.object)
    }

    @objc private func showAboutSettings(_ sender: Any?) {
        if settingsWindow == nil {
            appState.settings.resetSettingsCategoryHistory(to: .about)
        } else {
            _ = appState.settings.navigateSettingsCategory(to: .about)
        }
        showSettings(sender)
    }

    @objc private func showSettings(_ sender: Any?) {
        let startedAt = DebugInteractionLatencyProbe.now()
        let targetCategory = appState.settings.selectedSettingsCategory.rawValue
        AppLogger.shared.info(.app, "Settings window opened")
        appState.workbenchLayout.isSettingsWindowOpen = true
        PointerHoverScrollState.shared.refreshHoverAfterInterfaceChange(for: .settings)

        if let settingsWindow {
            refreshSettledWindowSizeSnapshot(for: settingsWindow)
            activateWindowForForeground(settingsWindow, sender: sender)
            DebugInteractionLatencyProbe.completeImmediateNavigation(
                domain: "settings",
                from: "closed_cached",
                to: "settings_\(targetCategory)",
                trigger: "open_settings_window",
                startedAt: startedAt
            )
            return
        }

        let settingsInterfaceLayers = appState.settings.interfaceLayers
        let contentView = SettingsView()
            .modifier(InterfaceLayerCoverageBridge(layers: settingsInterfaceLayers))
            .environment(\.workbenchAccessibility, appState.workbenchAccessibility)
            .environmentObject(appState)
            .environmentObject(appState.workbenchLayout)
            .environmentObject(appState.workbenchLayout.route)
            .environmentObject(appState.settings)
            .environmentObject(appState.settings.cueGroupPresentation)
            .environmentObject(appState.settings.localization)
            .environmentObject(appState.settings.playbackShortcuts)
            .environmentObject(appState.indexing)
            .environmentObject(appState.excerpt)
            .environmentObject(appState.library)
            .environmentObject(appState.search)
            .environmentObject(appState.playback)
            .environmentObject(appState.workbenchAccessibility)
        let settingsWindow = CueSeekerWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: WorkbenchControlMetrics.redesignSettingsWindowWidth,
                height: WorkbenchControlMetrics.redesignSettingsWindowHeight
            ),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        settingsWindow.onMouseDownClearAccessibility = { [appState] _ in
            MainActor.assumeIsolated {
                _ = appState.workbenchAccessibility.clearSettingsFocus(
                    keepTextInputFocus: true
                )
            }
        }
        settingsWindow.isFocusLocked = { [settingsInterfaceLayers] in
            MainActor.assumeIsolated {
                settingsInterfaceLayers.hasUncoveredOpenMenu
                    || settingsInterfaceLayers.hasOpenDialog
            }
        }
        settingsWindow.interfaceLayers = settingsInterfaceLayers
        settingsInterfaceLayers.window = settingsWindow
        appState.workbenchAccessibility.settingsWindow = settingsWindow
        settingsWindow.isWindowCloseAllowed = { [appState] in
            MainActor.assumeIsolated { !appState.settings.isSettingsWindowCloseBlocked }
        }
        settingsWindow.onPreDispatchMouseDown = { [appState] event in
            MainActor.assumeIsolated { appState.settings.shortcutRecorder.handlePress(event) }
        }
        settingsWindow.onFlagsChanged = { [appState] event in
            MainActor.assumeIsolated { appState.settings.shortcutRecorder.handleFlagsChanged(event) }
        }
        settingsWindow.onKeyDown = { [appState] event in
            MainActor.assumeIsolated { appState.settings.handleWindowKeyDown(event) }
        }
        settingsWindow.onPerformKeyEquivalent = { [appState, weak settingsWindow] event in
            MainActor.assumeIsolated {
                settingsWindow.map {
                    appState.settings.handleWindowCommandKeyEquivalent(event, in: $0)
                } ?? false
            }
        }
        settingsWindow.onMouseSideNavigation = { [appState, weak settingsWindow] isForward in
            MainActor.assumeIsolated {
                appState.settings.navigateSettingsHistory(
                    isForward: isForward,
                    in: settingsWindow
                )
            }
        }
        bindWindowSizeTransitionCallbacks(to: settingsWindow)
        settingsWindow.title = L("settings.window.title")
        settingsWindow.titleVisibility = .hidden
        settingsWindow.titlebarAppearsTransparent = true
        settingsWindow.titlebarSeparatorStyle = .none
        let minSize = NSSize(
            width: WorkbenchControlMetrics.redesignSettingsWindowWidth,
            height: WorkbenchControlMetrics.redesignSettingsWindowMinimumHeight
        )
        settingsWindow.minSize = minSize
        settingsWindow.minFullScreenContentSize = minSize
        settingsWindow.acceptsMouseMovedEvents = true
        settingsWindow.delegate = self
        AppWindowControls.attach(to: settingsWindow)
        let hostingView = CueSeekerHostingView(rootView: contentView)
        hostingView.sizingOptions = []
        if #available(macOS 13.3, *) {
            hostingView.safeAreaRegions = []
        }
        settingsWindow.contentView = hostingView
        settingsWindow.center()
        refreshSettledWindowSizeSnapshot(for: settingsWindow)
        self.settingsWindow = settingsWindow
        activateWindowForForeground(settingsWindow, sender: sender)
        DebugInteractionLatencyProbe.completeImmediateNavigation(
            domain: "settings",
            from: "closed_uninitialized",
            to: "settings_\(targetCategory)",
            trigger: "open_settings_window",
            startedAt: startedAt
        )
    }

    private func handleSettingsWindowWillClose(_ closingWindow: NSWindow, restoresMainWindowFocus: Bool = true) {
        endManagedWindowTransition(closingWindow, finalSize: closingWindow.frame.size)
        PointerHoverScrollState.shared.clearTransitionHoverSuppression(for: .settings)
        if pendingForegroundWindow === closingWindow {
            pendingForegroundWindow = nil
        }
        appState.workbenchLayout.isSettingsWindowOpen = false
        _ = appState.settings.closeSoftwareUpdateDialogIfAllowed()
        appState.settings.shortcutRecorder.stop()
        _ = appState.workbenchAccessibility.clearSettingsFocus(
            keepTextInputFocus: false
        )
        appState.settings.activeSubtitleColorPopover = nil
        if restoresMainWindowFocus,
           NSApp.isActive,
           let window,
           window.isVisible,
           !window.isMiniaturized {
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func managedWindow(from candidate: Any?) -> NSWindow? {
        guard let w = candidate as? NSWindow, w === window || w === settingsWindow else { return nil }
        return w
    }

    private func isWindowTransitionFrozen(_ targetWindow: NSWindow) -> Bool {
        targetWindow === window ? appState.workbenchLayout.isVideoSizeTransitionInProgress : appState.settings.isWindowSizeTransitionInProgress
    }

    private func syncMainCompactWindowIfVisible(_ targetWindow: NSWindow) {
        if targetWindow === window, !isWorkbenchChromeHidden {
            _ = appState.workbenchLayout.syncCompactWindow(width: targetWindow.frame.width, collapsesSidebar: true)
        }
    }

    private func bindWindowSizeTransitionCallbacks(to targetWindow: CueSeekerWindow) {
        targetWindow.isSizeTransitionFrozen = { [weak self, weak targetWindow] in
            MainActor.assumeIsolated { targetWindow.map { self?.isWindowTransitionFrozen($0) == true } ?? false }
        }
        targetWindow.onBeginAnimatedFrameTransition = { [weak self, weak targetWindow] startSize, endSize in
            MainActor.assumeIsolated {
                guard let self, let targetWindow else { return false }
                return self.beginManagedWindowTransition(targetWindow, startSize: startSize, endSize: endSize, kind: .windowZoom)
            }
        }
        targetWindow.onEndAnimatedFrameTransition = { [weak self, weak targetWindow] finalSize in
            MainActor.assumeIsolated {
                if let self, let targetWindow { self.endManagedWindowTransition(targetWindow, finalSize: finalSize) }
            }
        }
    }

    private func diagnosticWindowLabel(for targetWindow: NSWindow) -> String {
        targetWindow === settingsWindow ? "settings" : "main"
    }

    private func diagnosticSurfaceLabel(for targetWindow: NSWindow) -> String {
        if targetWindow === window { return appState.currentWindowDiagnosticSurfaceLabel }
        if targetWindow === settingsWindow { return "settings_\(appState.settings.selectedSettingsCategory.rawValue)" }
        return "unknown"
    }

    private func beginStoreSizeTransition(
        for targetWindow: NSWindow, kind: DiscreteSizeTransition.Kind, startSize: CGSize, endSize: CGSize
    ) -> Bool {
        if targetWindow === window {
            return appState.workbenchLayout.beginDiscreteZoomTransition(
                kind: kind, startWindowSize: startSize, endWindowSize: endSize, hidesWorkbenchChrome: isWorkbenchChromeHidden
            )
        }
        return targetWindow === settingsWindow
            ? appState.settings.beginWindowSizeTransition(isFullscreen: kind == .fullscreen)
            : false
    }

    private func refreshSettledWindowSizeSnapshot(for targetWindow: NSWindow) {
        let frame = targetWindow.frame
        guard frame.width > 0, frame.height > 0 else { return }
        let id = ObjectIdentifier(targetWindow)
        var entry = windowResizeStates[id] ?? ManagedWindowResizeState(settledFrame: frame)
        guard !targetWindow.styleMask.contains(.fullScreen), !entry.isFullscreenTransitioning else {
            windowResizeStates[id] = entry
            return
        }
        entry.settledFrame = frame
        windowResizeStates[id] = entry
    }

    private func beginManagedWindowTransition(
        _ targetWindow: NSWindow, startSize: CGSize, endSize: CGSize, kind: DiscreteSizeTransition.Kind = .windowZoom
    ) -> Bool {
        let id = ObjectIdentifier(targetWindow)
        guard windowResizeStates[id]?.isFullscreenTransitioning != true, !isWindowTransitionFrozen(targetWindow) else { return false }
        guard beginStoreSizeTransition(for: targetWindow, kind: kind, startSize: startSize, endSize: endSize) else { return false }
        DebugInteractionLatencyProbe.beginSizeTransition(
            window: diagnosticWindowLabel(for: targetWindow), trigger: kind.rawValue,
            surface: diagnosticSurfaceLabel(for: targetWindow), startSize: startSize
        )
        beginPlaybackDiagnosticTransitionIfNeeded(for: targetWindow)
        return true
    }

    private func beginPlaybackDiagnosticTransitionIfNeeded(for targetWindow: NSWindow) {
        #if DEBUG
        guard targetWindow === window, isWorkbenchChromeHidden,
              DebugInteractionLatencyProbe.hasActiveSizeTransition(window: "main")
        else { return }
        appState.playback.player?.beginDiagnosticSizeTransition()
        #endif
    }

    private func recordPlaybackDiagnosticTransitionEndIfNeeded(
        for targetWindow: NSWindow,
        expectedTrigger: String? = nil
    ) {
        #if DEBUG
        let label = diagnosticWindowLabel(for: targetWindow)
        guard targetWindow === window,
              DebugInteractionLatencyProbe.hasActiveSizeTransition(window: label, expectedTrigger: expectedTrigger),
              let summary = appState.playback.player?.consumeDiagnosticSizeTransition()
        else { return }
        DebugInteractionLatencyProbe.recordPlaybackSizeTransition(
            window: label,
            isPlaying: summary.isPlaying,
            videoFrames: summary.videoFrames,
            maxInterFrameGapMs: summary.maxInterFrameGapMs,
            displayLayerLayouts: summary.displayLayerLayouts,
            displayLayerFlushes: summary.displayLayerFlushes
        )
        #endif
    }

    private func endManagedWindowTransition(_ targetWindow: NSWindow, finalSize: CGSize) {
        windowResizeStates[ObjectIdentifier(targetWindow)]?.isFullscreenTransitioning = false
        recordPlaybackDiagnosticTransitionEndIfNeeded(for: targetWindow)
        if targetWindow === window {
            appState.workbenchLayout.endDiscreteZoomTransition(finalWindowWidth: finalSize.width, hidesWorkbenchChrome: isWorkbenchChromeHidden)
        } else if targetWindow === settingsWindow {
            appState.settings.endWindowSizeTransition()
        }
        DebugInteractionLatencyProbe.endSizeTransition(window: diagnosticWindowLabel(for: targetWindow), endSize: finalSize)
        refreshSettledWindowSizeSnapshot(for: targetWindow)
    }

    private func fullscreenTargetFrame(for targetWindow: NSWindow, entering: Bool) -> CGRect {
        if entering { return (targetWindow.screen ?? NSScreen.main)?.frame ?? targetWindow.frame }
        if let settled = windowResizeStates[ObjectIdentifier(targetWindow)]?.settledFrame, settled.width > 0, settled.height > 0 {
            return settled
        }
        return targetWindow.frame
    }

    private func beginManagedFullscreenTransition(for targetWindow: NSWindow, entering: Bool) {
        let id = ObjectIdentifier(targetWindow)
        var entry = windowResizeStates[id] ?? ManagedWindowResizeState(settledFrame: targetWindow.frame)
        if entering, !targetWindow.styleMask.contains(.fullScreen), targetWindow.frame.width > 0, targetWindow.frame.height > 0 {
            entry.settledFrame = targetWindow.frame
        }
        entry.isFullscreenTransitioning = true
        windowResizeStates[id] = entry

        let startSize = targetWindow.frame.size
        let endSize = fullscreenTargetFrame(for: targetWindow, entering: entering).size
        _ = beginStoreSizeTransition(for: targetWindow, kind: .fullscreen, startSize: startSize, endSize: endSize)
        DebugInteractionLatencyProbe.beginSizeTransition(
            window: diagnosticWindowLabel(for: targetWindow),
            trigger: DiscreteSizeTransition.Kind.fullscreen.rawValue,
            surface: diagnosticSurfaceLabel(for: targetWindow),
            startSize: startSize
        )
        beginPlaybackDiagnosticTransitionIfNeeded(for: targetWindow)
    }

    private func animateFullscreenWindow(_ targetWindow: NSWindow, entering: Bool, duration: TimeInterval) {
        let targetFrame = fullscreenTargetFrame(for: targetWindow, entering: entering)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = max(0, duration)
            context.timingFunction = CAMediaTimingFunction(name: DiscreteSizeTransition.fullscreenTimingFunctionName)
            targetWindow.animator().setFrame(targetFrame, display: true)
        }
    }

    private func applyFullscreenWindowChrome(
        for targetWindow: NSWindow,
        inFullscreen: Bool,
        phase: AppWindowControls.FullscreenChromePhase
    ) {
        AppWindowControls.applyFullscreenChrome(phase, for: targetWindow)
        if targetWindow === window {
            appState.workbenchLayout.isAppFullscreen = inFullscreen
        }
        if phase != .willEnter, phase != .willExit {
            let isCloseEnabled = targetWindow === settingsWindow
                ? !appState.settings.isSettingsWindowCloseBlocked
                : appState.confirmation.session == nil
            AppWindowControls.setCloseEnabled(isCloseEnabled, for: targetWindow)
        }
    }

    func customWindowsToEnterFullScreen(for window: NSWindow) -> [NSWindow]? {
        managedWindow(from: window).map { [$0] }
    }

    func window(_ window: NSWindow, startCustomAnimationToEnterFullScreenWithDuration duration: TimeInterval) {
        guard let targetWindow = managedWindow(from: window) else { return }
        animateFullscreenWindow(targetWindow, entering: true, duration: duration)
    }

    func customWindowsToExitFullScreen(for window: NSWindow) -> [NSWindow]? {
        managedWindow(from: window).map { [$0] }
    }

    func window(_ window: NSWindow, startCustomAnimationToExitFullScreenWithDuration duration: TimeInterval) {
        guard let targetWindow = managedWindow(from: window) else { return }
        AppWindowControls.applyFullscreenChrome(.willExit, for: targetWindow)
        animateFullscreenWindow(targetWindow, entering: false, duration: duration)
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        guard let targetWindow = managedWindow(from: notification.object) else { return }
        beginManagedFullscreenTransition(for: targetWindow, entering: true)
        if targetWindow === window {
            appState.playback.windowWillEnterSystemFullscreen(targetWindow)
            appState.playback.playbackFullscreenManager.windowWillEnterFullScreen(notification)
        }
        applyFullscreenWindowChrome(for: targetWindow, inFullscreen: true, phase: .willEnter)
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        guard let targetWindow = managedWindow(from: notification.object) else { return }
        endManagedWindowTransition(targetWindow, finalSize: targetWindow.frame.size)
        if targetWindow === window { appState.playback.playbackFullscreenManager.windowDidEnterFullScreen(notification) }
        applyFullscreenWindowChrome(for: targetWindow, inFullscreen: true, phase: .didEnter)
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        guard let targetWindow = managedWindow(from: notification.object) else { return }
        beginManagedFullscreenTransition(for: targetWindow, entering: false)
        if targetWindow === window { appState.playback.playbackFullscreenManager.windowWillExitFullScreen(notification) }
        applyFullscreenWindowChrome(for: targetWindow, inFullscreen: false, phase: .willExit)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        guard let restoredWindow = managedWindow(from: notification.object),
              !NSApp.isActive || !restoredWindow.isKeyWindow
        else { return }
        activateWindowForForeground(restoredWindow)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === window { return !appState.isBlockingConfirmationPresented }
        if sender === settingsWindow { return !appState.settings.isSettingsWindowCloseBlocked }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = managedWindow(from: notification.object) else { return }
        if closingWindow === settingsWindow {
            handleSettingsWindowWillClose(closingWindow)
            return
        }
        endManagedWindowTransition(closingWindow, finalSize: closingWindow.frame.size)
        PointerHoverScrollState.shared.clearTransitionHoverSuppression(for: .main)
        if pendingForegroundWindow === closingWindow { pendingForegroundWindow = nil }
        AppLogger.shared.info(.app, "Main window closing")
        appState.playback.playbackFullscreenManager.windowWillClose(notification)
        appState.settings.handleAppWillTerminate()
        appState.saveCurrentLibraryPlaybackHistorySynchronously()
        try? appState.playback.player?.stop()
        appState.playback.playbackFullscreenManager.exitFullscreen()
        if !appState.isBlockingConfirmationPresented,
           let settingsWindow,
           appState.workbenchLayout.isSettingsWindowOpen || settingsWindow.isVisible
               || settingsWindow.isMiniaturized || settingsWindow.styleMask.contains(.fullScreen)
        {
            let isSettingsFullscreen = settingsWindow.styleMask.contains(.fullScreen)
                || windowResizeStates[ObjectIdentifier(settingsWindow)]?.isFullscreenTransitioning == true
            handleSettingsWindowWillClose(settingsWindow, restoresMainWindowFocus: false)
            if !isSettingsFullscreen, !settingsWindow.isMiniaturized { settingsWindow.orderOut(nil) }
            NSApp.terminate(nil)
        }
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        guard let targetWindow = managedWindow(from: notification.object) else { return }
        if let settledFrame = windowResizeStates[ObjectIdentifier(targetWindow)]?.settledFrame,
           settledFrame.width > 0, settledFrame.height > 0,
           !targetWindow.styleMask.contains(.fullScreen),
           targetWindow.frame != settledFrame
        {
            targetWindow.setFrame(settledFrame, display: true)
        }
        endManagedWindowTransition(targetWindow, finalSize: targetWindow.frame.size)
        if targetWindow === window {
            appState.playback.playbackFullscreenManager.windowDidExitFullScreen(notification)
            syncMainCompactWindowIfVisible(targetWindow)
        }
        applyFullscreenWindowChrome(for: targetWindow, inFullscreen: false, phase: .didExit)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard !sender.styleMask.contains(.fullScreen),
              windowResizeStates[ObjectIdentifier(sender)]?.isFullscreenTransitioning != true
        else {
            return frameSize
        }
        if sender === window {
            return NSSize(
                width: max(AppShellLayout.minimumWindowWidth, frameSize.width),
                height: max(AppShellLayout.minimumWindowHeight, frameSize.height)
            )
        }
        if sender === settingsWindow {
            return NSSize(
                width: max(WorkbenchControlMetrics.redesignSettingsWindowWidth, frameSize.width),
                height: max(WorkbenchControlMetrics.redesignSettingsWindowMinimumHeight, frameSize.height)
            )
        }
        return frameSize
    }

    func windowDidFailToEnterFullScreen(_ failedWindow: NSWindow) {
        guard let targetWindow = managedWindow(from: failedWindow) else { return }
        endManagedWindowTransition(targetWindow, finalSize: targetWindow.frame.size)
        if targetWindow === window { appState.playback.playbackFullscreenManager.windowDidFailToEnterFullScreen(targetWindow) }
        applyFullscreenWindowChrome(for: targetWindow, inFullscreen: false, phase: .didFailToEnter)
    }

    func windowDidFailToExitFullScreen(_ failedWindow: NSWindow) {
        guard let targetWindow = managedWindow(from: failedWindow) else { return }
        endManagedWindowTransition(targetWindow, finalSize: targetWindow.frame.size)
        if targetWindow === window { appState.playback.playbackFullscreenManager.windowDidFailToExitFullScreen(targetWindow) }
        applyFullscreenWindowChrome(for: targetWindow, inFullscreen: true, phase: .didFailToExit)
    }

    private var isWorkbenchChromeHidden: Bool {
        appState.playback.playbackFullscreenManager.isFullscreen || appState.playback.isPlaybackPageVisible
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        guard let resizedWindow = managedWindow(from: notification.object),
              !isWindowTransitionFrozen(resizedWindow), !resizedWindow.styleMask.contains(.fullScreen),
              resizedWindow.frame.width > 0, resizedWindow.frame.height > 0
        else { return }
        let id = ObjectIdentifier(resizedWindow)
        let entry = windowResizeStates[id] ?? ManagedWindowResizeState(settledFrame: resizedWindow.frame)
        guard !entry.isFullscreenTransitioning else { return }
        windowResizeStates[id] = entry
        DebugInteractionLatencyProbe.beginSizeTransition(
            window: diagnosticWindowLabel(for: resizedWindow),
            trigger: "live_resize",
            surface: diagnosticSurfaceLabel(for: resizedWindow),
            startSize: resizedWindow.frame.size
        )
        beginPlaybackDiagnosticTransitionIfNeeded(for: resizedWindow)
    }

    func windowDidMove(_ notification: Notification) {
        guard let movedWindow = managedWindow(from: notification.object),
              !isWindowTransitionFrozen(movedWindow), !movedWindow.styleMask.contains(.fullScreen),
              var entry = windowResizeStates[ObjectIdentifier(movedWindow)],
              !entry.isFullscreenTransitioning,
              abs(movedWindow.frame.width - entry.settledFrame.width) <= 0.5,
              abs(movedWindow.frame.height - entry.settledFrame.height) <= 0.5
        else { return }
        entry.settledFrame.origin = movedWindow.frame.origin
        windowResizeStates[ObjectIdentifier(movedWindow)] = entry
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let resizedWindow = managedWindow(from: notification.object) else { return }
        recordPlaybackDiagnosticTransitionEndIfNeeded(for: resizedWindow, expectedTrigger: "live_resize")
        DebugInteractionLatencyProbe.endSizeTransition(
            window: diagnosticWindowLabel(for: resizedWindow),
            endSize: resizedWindow.frame.size,
            expectedTrigger: "live_resize"
        )
        refreshSettledWindowSizeSnapshot(for: resizedWindow)
        syncMainCompactWindowIfVisible(resizedWindow)
    }

    func windowDidResize(_ notification: Notification) {
        guard let resizedWindow = managedWindow(from: notification.object) else { return }
        DebugInteractionLatencyProbe.recordSizeTransitionFrame(window: diagnosticWindowLabel(for: resizedWindow))
        let id = ObjectIdentifier(resizedWindow)
        guard !isWindowTransitionFrozen(resizedWindow),
              resizedWindow.isVisible,
              !resizedWindow.isMiniaturized,
              !resizedWindow.styleMask.contains(.fullScreen),
              windowResizeStates[id]?.isFullscreenTransitioning != true
        else {
            return
        }
        refreshSettledWindowSizeSnapshot(for: resizedWindow)
        if resizedWindow === window, !isWorkbenchChromeHidden {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                _ = appState.workbenchLayout.syncCompactWindow(
                    width: resizedWindow.frame.width,
                    collapsesSidebar: true,
                    animatingSidebarIn: resizedWindow
                )
            }
        }
    }
    
    private func configureMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let aboutItem = NSMenuItem(
            title: L("menu.about", L("app.name")),
            action: #selector(showAboutSettings(_:)),
            keyEquivalent: ""
        )
        aboutItem.target = self
        appMenu.addItem(aboutItem)
        appMenu.addItem(NSMenuItem.separator())
        let settingsItem = NSMenuItem(
            title: L("menu.settings"),
            action: #selector(showSettings(_:)),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(
            NSMenuItem(
                title: L("menu.hide", L("app.name")),
                action: #selector(NSApplication.hide(_:)),
                keyEquivalent: "h"
            )
        )
        let hideOthersItem = NSMenuItem(
            title: L("menu.hide_others"),
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthersItem.keyEquivalentModifierMask = [.option, .command]
        appMenu.addItem(hideOthersItem)
        appMenu.addItem(
            NSMenuItem(
                title: L("menu.show_all"),
                action: #selector(NSApplication.unhideAllApplications(_:)),
                keyEquivalent: ""
            )
        )
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(
            NSMenuItem(
                title: L("menu.quit", L("app.name")),
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit Menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: L("menu.edit"))
        editMenu.addItem(NSMenuItem(title: L("menu.edit.undo"), action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: L("menu.edit.redo"), action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: L("menu.edit.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: L("menu.edit.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: L("menu.edit.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: L("menu.edit.delete"), action: #selector(NSText.delete(_:)), keyEquivalent: "\u{8}")) // Backspace
        let selectAllItem = NSMenuItem(
            title: L("menu.edit.select_all"),
            action: #selector(performSelectAll(_:)),
            keyEquivalent: "a"
        )
        selectAllItem.target = self
        editMenu.addItem(selectAllItem)
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // View Menu
        let viewMenuItem = NSMenuItem(
            title: L("menu.view"),
            action: nil,
            keyEquivalent: ""
        )
        let viewMenu = NSMenu(title: L("menu.view"))
        let fullScreenItem = NSMenuItem(
            title: L("menu.view.enter_full_screen"),
            action: #selector(NSWindow.toggleFullScreen(_:)),
            keyEquivalent: "f"
        )
        fullScreenItem.keyEquivalentModifierMask = [.control, .command]
        viewMenu.addItem(fullScreenItem)
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // Window Menu
        let windowMenuItem = NSMenuItem(
            title: L("menu.window"),
            action: nil,
            keyEquivalent: ""
        )
        let windowMenu = NSMenu(title: L("menu.window"))
        windowMenu.addItem(
            NSMenuItem(
                title: L("menu.window.close"),
                action: #selector(NSWindow.performClose(_:)),
                keyEquivalent: "w"
            )
        )
        windowMenu.addItem(
            NSMenuItem(
                title: L("menu.window.minimize"),
                action: #selector(NSWindow.performMiniaturize(_:)),
                keyEquivalent: "m"
            )
        )
        windowMenu.addItem(
            NSMenuItem(
                title: L("menu.window.zoom"),
                action: #selector(NSWindow.performZoom(_:)),
                keyEquivalent: ""
            )
        )
        windowMenu.addItem(NSMenuItem.separator())
        windowMenu.addItem(
            NSMenuItem(
                title: L("menu.window.bring_all_to_front"),
                action: #selector(NSApplication.arrangeInFront(_:)),
                keyEquivalent: ""
            )
        )
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    static func canPerformSelectAll(in window: NSWindow? = nil) -> Bool {
        CueSeekerWindow.isEditableTextInputFocused(in: window ?? CueSeekerWindow.activeKeyWindow)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(performSelectAll(_:)) {
            return Self.canPerformSelectAll()
        }
        return true
    }

    @discardableResult
    static func performSelectAll(in window: NSWindow? = nil, sender: Any? = nil) -> Bool {
        let targetWindow = window
            ?? CueSeekerWindow.activeKeyWindow
            ?? NSApplication.shared.windows.first { $0 is CueSeekerMainWindow }
        guard let targetWindow,
              canPerformSelectAll(in: targetWindow),
              let responder = targetWindow.firstResponder
        else {
            return false
        }
        if let field = responder as? WorkbenchNativeSingleLineTextField {
            field.selectAllInCurrentEditor()
            return true
        }
        return responder.tryToPerform(#selector(NSText.selectAll(_:)), with: sender)
    }

    @objc func performSelectAll(_ sender: Any?) {
        _ = Self.performSelectAll(sender: sender)
    }

    private static func hardwareArchitectureString() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    private static func hardwareChipBrandString() -> String {
        if let brand = sysctlString(named: "machdep.cpu.brand_string"), !brand.isEmpty {
            return brand
        }
        if let model = sysctlString(named: "hw.model"), !model.isEmpty {
            return model
        }
        return "unknown"
    }

    private static func sysctlString(named name: String) -> String? {
        var size: Int = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else {
            return nil
        }
        let nullTerminated = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: nullTerminated, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
