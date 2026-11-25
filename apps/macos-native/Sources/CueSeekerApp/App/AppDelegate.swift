import AppKit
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
        var lastUntiledSize: CGSize?
        var activeTilingTargetSize: CGSize?
        var settleTask: Task<Void, Never>?
        var isFullscreenTransitioning = false
    }

    private var window: NSWindow?
    private var settingsWindow: NSWindow?
    private weak var pendingForegroundWindow: NSWindow?
    private var windowResizeStates: [ObjectIdentifier: ManagedWindowResizeState] = [:]
    private let appState = AppCoordinator()
    private var controllerInputMonitor: GameControllerInputMonitor?
    private var pendingURLSchemeCommand: URLSchemeCommand?
#if DEBUG
    private var debugE2EController: DebugE2EController?
#endif

    func applicationWillFinishLaunching(_ notification: Notification) {
        AppLogger.shared.performStartupMaintenance()
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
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
        let launchesFromPendingURLSchemeCommand = pendingURLSchemeCommand != nil
        createMainWindow(showImmediately: !launchesFromPendingURLSchemeCommand)
        configureControllerInput()
        consumePendingURLSchemeCommand()
        if !launchesFromPendingURLSchemeCommand {
            presentMainWindow()
        }
        DispatchQueue.main.async { [weak self, appState] in
            appState.playback.ensurePlayerInitialized()
            _ = appState.playback.player?.renderView
            PlaybackPlayer.warmUpSubtitleEnvironmentInBackground()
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
        )?.stringValue,
              let command = URLSchemeCommand(urlString: urlString)
        else {
            return
        }

        guard window != nil else {
            pendingURLSchemeCommand = command
            return
        }
        executeURLSchemeCommand(command)
    }

    private func consumePendingURLSchemeCommand() {
        guard let command = pendingURLSchemeCommand else {
            return
        }
        pendingURLSchemeCommand = nil
        executeURLSchemeCommand(command)
    }

    private func executeURLSchemeCommand(_ command: URLSchemeCommand) {
        appState.handleURLSchemeCommand(command) { [weak self] in
            self?.presentMainWindow()
        }
    }

    private func presentMainWindow() {
        activateWindowForForeground(window)
    }

    private func activateWindowForForeground(_ targetWindow: NSWindow?, sender: Any? = nil) {
        guard let targetWindow else {
            return
        }
        pendingForegroundWindow = targetWindow
        if targetWindow.isMiniaturized {
            targetWindow.deminiaturize(sender)
        }
        NSRunningApplication.current.activate(
            options: [.activateAllWindows, .activateIgnoringOtherApps]
        )
        NSApp.activate(ignoringOtherApps: true)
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
        let contentView = ContentView()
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

        let window = CueSeekerMainWindow(
            contentRect: NSRect(x: 0, y: 0, width: AppShellLayout.defaultWindowWidth, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.onMouseDownClearAccessibility = { [appState, weak window] in
            MainActor.assumeIsolated {
                let isSearchFocused = appState.workbenchAccessibility.isTextInputActive(
                    AccessibilityNodeID.commandPanelSearchField,
                    in: .commandPanel(.root)
                )
                let shouldRestoreCommandPanelRootFocus = appState.playback.commandPanelPresentation?.page == .root
                    && appState.workbenchAccessibility.isPlaybackActive
                    && !appState.interfaceLayers.hasOpenDialog
                    && !appState.interfaceLayers.hasUncoveredOpenMenu
                    && !isSearchFocused
                _ = appState.workbenchAccessibility.clearMainFocus(keepTextInputFocus: true)
                MenuHighlightModel.broadcastMouseDown()
                if shouldRestoreCommandPanelRootFocus {
                    DispatchQueue.main.async { [appState, weak window] in
                        MainActor.assumeIsolated {
                            guard let window,
                                  window.isKeyWindow,
                                  appState.playback.commandPanelPresentation?.page == .root,
                                  !appState.interfaceLayers.hasOpenDialog,
                                  !appState.interfaceLayers.hasUncoveredOpenMenu,
                                  !appState.workbenchAccessibility.isPlaybackActive,
                                  !appState.workbenchAccessibility.isTextInputActive(
                                      AccessibilityNodeID.commandPanelSearchField,
                                      in: .commandPanel(.root)
                                  )
                            else {
                                return
                            }
                            appState.workbenchAccessibility.focusTextInput(
                                nodeID: AccessibilityNodeID.commandPanelSearchField,
                                in: .commandPanel(.root)
                            )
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
        window.onKeyDown = { [appState, weak window] event in
            MainActor.assumeIsolated { window.map { appState.handleMainWindowKeyDown(event, in: $0) } ?? .unhandled }
        }
        window.onPerformKeyEquivalent = { [appState, weak window] event in
            MainActor.assumeIsolated { window.map { appState.handleMainWindowCommandKeyEquivalent(event, in: $0) } ?? false }
        }
        bindWindowSizeTransitionCallbacks(to: window)

        window.title = L("app.name")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.acceptsMouseMovedEvents = true
        window.minSize = NSSize(width: AppShellLayout.minimumWindowWidth, height: AppShellLayout.minimumWindowHeight)
        window.delegate = self
        window.center()
        // Measured and placed before the content view is hosted: the top bar
        // reads the window controls' width on its first layout, and a reading
        // taken later would not reach a layout that never changes again.
        AppWindowControls.attach(to: window)
        let hostingView = CueSeekerHostingView(rootView: contentView)
        // The window controls' band is not a safe area to the pages: every
        // page lays itself out from the window's top edge with the band's
        // token. Left as a safe area, SwiftUI drops any subtree that lies
        // wholly inside the band - a top bar of exactly the band's height
        // is neither drawn nor hit-tested.
        if #available(macOS 13.3, *) {
            hostingView.safeAreaRegions = []
        }
        window.contentView = hostingView

        if let screen = window.screen ?? NSScreen.main {
            window.setFrame(screen.visibleFrame, display: true)
        }
        _ = appState.workbenchLayout.syncCompactWindow(
            width: window.frame.width,
            collapsesSidebar: true
        )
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
        let wasCreated = settingsWindow != nil
        let targetCategory = appState.settings.selectedSettingsCategory.rawValue
        AppLogger.shared.info(.app, "Settings window opened")
        appState.workbenchLayout.isSettingsWindowOpen = true
        PointerHoverScrollState.shared.suppressHoverUntilMouseMoves()

        if let settingsWindow {
            refreshSettledWindowSizeSnapshot(for: settingsWindow)
            // Ordering a window that sits in the Dock to the front draws it at
            // its own place for a frame before the system notices it is still
            // minimised, so the restore has to be asked for on its own.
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
        settingsWindow.onMouseDownClearAccessibility = { [appState] in
            MainActor.assumeIsolated {
                _ = appState.workbenchAccessibility.clearSettingsFocus(
                    keepTextInputFocus: true
                )
                MenuHighlightModel.broadcastMouseDown()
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
        settingsWindow.onPreDispatchMouseDown = { [appState] event in
            MainActor.assumeIsolated { appState.settings.shortcutRecorder.handlePress(event) }
        }
        settingsWindow.onKeyDown = { [appState] event in
            MainActor.assumeIsolated { appState.settings.handleWindowKeyDown(event) }
        }
        settingsWindow.onPerformKeyEquivalent = { [appState] event in
            MainActor.assumeIsolated { appState.settings.shortcutRecorder.handleKey(event) }
        }
        bindWindowSizeTransitionCallbacks(to: settingsWindow)
        settingsWindow.title = L("settings.window.title")
        settingsWindow.titleVisibility = .hidden
        settingsWindow.titlebarAppearsTransparent = true
        settingsWindow.minSize = NSSize(
            width: WorkbenchControlMetrics.redesignSettingsWindowWidth,
            height: WorkbenchControlMetrics.redesignSettingsWindowMinimumHeight
        )
        settingsWindow.isReleasedWhenClosed = false
        settingsWindow.acceptsMouseMovedEvents = true
        settingsWindow.delegate = self
        settingsWindow.contentView = CueSeekerHostingView(rootView: contentView)
        settingsWindow.center()
        refreshSettledWindowSizeSnapshot(for: settingsWindow)
        self.settingsWindow = settingsWindow
        activateWindowForForeground(settingsWindow, sender: sender)
        _ = wasCreated
        DebugInteractionLatencyProbe.completeImmediateNavigation(
            domain: "settings",
            from: "closed_uninitialized",
            to: "settings_\(targetCategory)",
            trigger: "open_settings_window",
            startedAt: startedAt
        )
    }

    private func handleSettingsWindowWillClose(_ closingWindow: NSWindow) {
        endManagedWindowTransition(closingWindow, finalSize: closingWindow.frame.size)
        if pendingForegroundWindow === settingsWindow {
            pendingForegroundWindow = nil
        }
        appState.workbenchLayout.isSettingsWindowOpen = false
        appState.settings.shortcutRecorder.stop()
        _ = appState.workbenchAccessibility.clearSettingsFocus(
            keepTextInputFocus: false
        )
        appState.settings.activeSubtitleColorPopover = nil
        if NSApp.isActive,
           let window,
           window.isVisible,
           !window.isMiniaturized {
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func isWindowTransitionFrozen(_ targetWindow: NSWindow) -> Bool {
        targetWindow === window
            ? appState.workbenchLayout.isVideoSizeTransitionInProgress
            : appState.settings.isWindowSizeTransitionInProgress
    }

    private func bindWindowSizeTransitionCallbacks(to targetWindow: CueSeekerWindow) {
        targetWindow.isSizeTransitionFrozen = { [weak self, weak targetWindow] in
            MainActor.assumeIsolated {
                guard let self, let targetWindow else { return false }
                return self.isWindowTransitionFrozen(targetWindow)
            }
        }
        targetWindow.onBeginAnimatedFrameTransition = { [weak self, weak targetWindow] startSize, endSize in
            MainActor.assumeIsolated {
                guard let self, let targetWindow else { return false }
                return self.beginManagedWindowTransition(targetWindow, startSize: startSize, endSize: endSize, isTilingDriven: false)
            }
        }
        targetWindow.onEndAnimatedFrameTransition = { [weak self, weak targetWindow] finalSize in
            MainActor.assumeIsolated {
                guard let self, let targetWindow else { return }
                self.endManagedWindowTransition(targetWindow, finalSize: finalSize)
            }
        }
    }

    private func recordUntiledSizeIfNeeded(for targetWindow: NSWindow, into entry: inout ManagedWindowResizeState) {
        let frame = targetWindow.frame
        if #available(macOS 15.0, *) {
            let refSize = targetWindow.cascadingReferenceFrame.size
            if refSize.width > 0, refSize.height > 0,
               abs(refSize.width - frame.width) > 6 || abs(refSize.height - frame.height) > 6
            {
                entry.lastUntiledSize = refSize
                return
            }
        }
        let screen = targetWindow.screen ?? NSScreen.main
        let isTiled = screen.map {
            WindowTilingEndpointMatcher.isTiledSize(
                frame.size,
                visibleFrame: $0.visibleFrame,
                screenFrame: $0.frame,
                minSize: targetWindow.minSize,
                margin: WindowTilingEndpointMatcher.tiledWindowMargin()
            )
        } ?? false
        if !isTiled { entry.lastUntiledSize = frame.size }
    }

    private func refreshSettledWindowSizeSnapshot(for targetWindow: NSWindow) {
        let frame = targetWindow.frame
        guard frame.width > 0, frame.height > 0 else { return }
        let id = ObjectIdentifier(targetWindow)
        var entry = windowResizeStates[id] ?? ManagedWindowResizeState(settledFrame: frame)
        entry.settledFrame = frame
        if !targetWindow.styleMask.contains(.fullScreen), !entry.isFullscreenTransitioning {
            recordUntiledSizeIfNeeded(for: targetWindow, into: &entry)
        }
        windowResizeStates[id] = entry
    }

    private func beginManagedWindowTransition(
        _ targetWindow: NSWindow, startSize: CGSize, endSize: CGSize, isTilingDriven: Bool
    ) -> Bool {
        let id = ObjectIdentifier(targetWindow)
        guard windowResizeStates[id]?.isFullscreenTransitioning != true,
              !isWindowTransitionFrozen(targetWindow)
        else { return false }
        windowResizeStates[id]?.settleTask?.cancel()
        windowResizeStates[id]?.settleTask = nil
        let didStart = if targetWindow === window {
            appState.workbenchLayout.beginDiscreteZoomTransition(
                startWindowSize: startSize, endWindowSize: endSize, hidesWorkbenchChrome: isWorkbenchChromeHidden
            )
        } else if targetWindow === settingsWindow {
            appState.settings.beginWindowSizeTransition()
        } else {
            false
        }
        guard didStart else { return false }
        if isTilingDriven {
            var entry = windowResizeStates[id] ?? ManagedWindowResizeState(settledFrame: CGRect(origin: targetWindow.frame.origin, size: startSize))
            entry.activeTilingTargetSize = endSize
            windowResizeStates[id] = entry
            if !(targetWindow.inLiveResize && (NSEvent.pressedMouseButtons & 1) != 0) {
                scheduleResizeSilenceSettle(for: targetWindow, endsManagedTransition: true)
            }
        }
        return true
    }

    private func endManagedWindowTransition(_ targetWindow: NSWindow, finalSize: CGSize) {
        let id = ObjectIdentifier(targetWindow)
        windowResizeStates[id]?.settleTask?.cancel()
        windowResizeStates[id]?.settleTask = nil
        windowResizeStates[id]?.activeTilingTargetSize = nil
        if (NSEvent.pressedMouseButtons & 1) == 0 {
            (targetWindow as? CueSeekerWindow)?.isTitlebarDragActive = false
        }
        if targetWindow === window {
            appState.workbenchLayout.endDiscreteZoomTransition(
                finalWindowWidth: finalSize.width, hidesWorkbenchChrome: isWorkbenchChromeHidden
            )
        } else if targetWindow === settingsWindow {
            appState.settings.endWindowSizeTransition()
        }
        refreshSettledWindowSizeSnapshot(for: targetWindow)
    }

    private func scheduleResizeSilenceSettle(for targetWindow: NSWindow, endsManagedTransition: Bool) {
        let id = ObjectIdentifier(targetWindow)
        windowResizeStates[id]?.settleTask?.cancel()
        windowResizeStates[id]?.settleTask = Task { [weak self, weak targetWindow] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, let targetWindow else { return }
                self.windowResizeStates[id]?.settleTask = nil
                if endsManagedTransition {
                    self.endManagedWindowTransition(targetWindow, finalSize: targetWindow.frame.size)
                } else {
                    self.refreshSettledWindowSizeSnapshot(for: targetWindow)
                    if targetWindow === self.window, !self.isWorkbenchChromeHidden {
                        _ = self.appState.workbenchLayout.syncCompactWindow(width: targetWindow.frame.width, collapsesSidebar: true)
                    }
                }
            }
        }
    }

    private func setFullscreenTransitioning(_ isTransitioning: Bool, for targetWindow: NSWindow) {
        let id = ObjectIdentifier(targetWindow)
        var entry = windowResizeStates[id] ?? ManagedWindowResizeState(settledFrame: targetWindow.frame)
        if isTransitioning {
            entry.settleTask?.cancel()
            entry.settleTask = nil
            entry.activeTilingTargetSize = nil
        }
        entry.isFullscreenTransitioning = isTransitioning
        windowResizeStates[id] = entry
        if !isTransitioning { refreshSettledWindowSizeSnapshot(for: targetWindow) }
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        guard let targetWindow = notification.object as? NSWindow else { return }
        setFullscreenTransitioning(true, for: targetWindow)
        if targetWindow === settingsWindow {
            appState.settings.endWindowSizeTransition()
            return
        }
        guard targetWindow === window else { return }
        if appState.workbenchLayout.discreteSizeTransition != nil {
            appState.workbenchLayout.endVideoSizeTransition()
        }
        appState.playback.windowWillEnterSystemFullscreen(targetWindow)
        appState.playback.playbackFullscreenManager.windowWillEnterFullScreen(notification)
        window?.titleVisibility = .visible
        AppWindowControls.windowWillEnterFullScreen()
        appState.workbenchLayout.isAppFullscreen = true
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        guard let targetWindow = notification.object as? NSWindow else { return }
        setFullscreenTransitioning(false, for: targetWindow)
        guard targetWindow === window else { return }
        appState.playback.playbackFullscreenManager.windowDidEnterFullScreen(notification)
        AppWindowControls.windowDidEnterFullScreen()
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        guard let targetWindow = notification.object as? NSWindow else { return }
        setFullscreenTransitioning(true, for: targetWindow)
        guard targetWindow === window else { return }
        appState.playback.playbackFullscreenManager.windowWillExitFullScreen(notification)
        window?.titleVisibility = .hidden
        AppWindowControls.windowWillExitFullScreen()
        appState.workbenchLayout.isAppFullscreen = false
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow else { return }
        if closingWindow === settingsWindow {
            handleSettingsWindowWillClose(closingWindow)
            return
        }
        guard closingWindow === window else { return }
        endManagedWindowTransition(closingWindow, finalSize: closingWindow.frame.size)
        AppLogger.shared.info(.app, "Main window closing")
        appState.playback.playbackFullscreenManager.windowWillClose(notification)
        appState.saveCurrentLibraryPlaybackHistorySynchronously()
        appState.playback.playbackFullscreenManager.exitFullscreen()
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        guard let targetWindow = notification.object as? NSWindow else { return }
        setFullscreenTransitioning(false, for: targetWindow)
        guard targetWindow === window else { return }
        appState.playback.playbackFullscreenManager.windowDidExitFullScreen(notification)
        window?.titleVisibility = .hidden
        AppWindowControls.windowDidLeaveSystemTitlebar()
        if !isWorkbenchChromeHidden {
            _ = appState.workbenchLayout.syncCompactWindow(width: targetWindow.frame.width, collapsesSidebar: true)
        }
    }

    func windowDidFailToEnterFullScreen(_ failedWindow: NSWindow) {
        setFullscreenTransitioning(false, for: failedWindow)
        guard failedWindow === window else { return }
        appState.playback.playbackFullscreenManager.windowDidFailToEnterFullScreen(failedWindow)
        failedWindow.titleVisibility = .hidden
        appState.workbenchLayout.isAppFullscreen = false
        AppWindowControls.windowDidLeaveSystemTitlebar()
    }

    func windowDidFailToExitFullScreen(_ failedWindow: NSWindow) {
        setFullscreenTransitioning(false, for: failedWindow)
        guard failedWindow === window else { return }
        appState.playback.playbackFullscreenManager.windowDidFailToExitFullScreen(failedWindow)
        AppWindowControls.windowDidEnterFullScreen()
    }

    private var isWorkbenchChromeHidden: Bool {
        appState.playback.playbackFullscreenManager.isFullscreen || appState.playback.isPlaybackPageVisible
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        guard let resizedWindow = notification.object as? NSWindow,
              resizedWindow === window || resizedWindow === settingsWindow,
              !isWindowTransitionFrozen(resizedWindow),
              !resizedWindow.styleMask.contains(.fullScreen),
              resizedWindow.frame.width > 0, resizedWindow.frame.height > 0
        else { return }
        let id = ObjectIdentifier(resizedWindow)
        var entry = windowResizeStates[id] ?? ManagedWindowResizeState(settledFrame: resizedWindow.frame)
        guard !entry.isFullscreenTransitioning, entry.activeTilingTargetSize == nil else { return }
        recordUntiledSizeIfNeeded(for: resizedWindow, into: &entry)
        windowResizeStates[id] = entry
    }

    func windowDidMove(_ notification: Notification) {
        guard let movedWindow = notification.object as? NSWindow,
              movedWindow === window || movedWindow === settingsWindow,
              !isWindowTransitionFrozen(movedWindow),
              !movedWindow.styleMask.contains(.fullScreen),
              var entry = windowResizeStates[ObjectIdentifier(movedWindow)],
              !entry.isFullscreenTransitioning,
              entry.activeTilingTargetSize == nil,
              abs(movedWindow.frame.width - entry.settledFrame.width) <= 0.5,
              abs(movedWindow.frame.height - entry.settledFrame.height) <= 0.5
        else { return }
        entry.settledFrame.origin = movedWindow.frame.origin
        windowResizeStates[ObjectIdentifier(movedWindow)] = entry
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let resizedWindow = notification.object as? NSWindow,
              resizedWindow === window || resizedWindow === settingsWindow
        else { return }
        if (NSEvent.pressedMouseButtons & 1) == 0 {
            (resizedWindow as? CueSeekerWindow)?.isTitlebarDragActive = false
        }
        let id = ObjectIdentifier(resizedWindow)
        if windowResizeStates[id]?.activeTilingTargetSize != nil {
            endManagedWindowTransition(resizedWindow, finalSize: resizedWindow.frame.size)
            return
        }
        windowResizeStates[id]?.settleTask?.cancel()
        windowResizeStates[id]?.settleTask = nil
        refreshSettledWindowSizeSnapshot(for: resizedWindow)
        if resizedWindow === window, !isWorkbenchChromeHidden {
            _ = appState.workbenchLayout.syncCompactWindow(width: resizedWindow.frame.width, collapsesSidebar: true)
        }
    }

    func windowDidResize(_ notification: Notification) {
        guard let resizedWindow = notification.object as? NSWindow,
              resizedWindow === window || resizedWindow === settingsWindow
        else { return }
        let id = ObjectIdentifier(resizedWindow)
        let isPrimaryMouseDown = (NSEvent.pressedMouseButtons & 1) != 0
        let cueWindow = resizedWindow as? CueSeekerWindow

        if let targetSize = windowResizeStates[id]?.activeTilingTargetSize {
            let startSize = windowResizeStates[id]?.settledFrame.size
            let tolerance: CGFloat = resizedWindow.inLiveResize ? 0.5 : 2.5
            if WindowTilingEndpointMatcher.isAtTarget(
                resizedWindow.frame.size,
                start: startSize,
                target: targetSize,
                tolerance: tolerance
            ) {
                endManagedWindowTransition(resizedWindow, finalSize: resizedWindow.frame.size)
            } else if !(resizedWindow.inLiveResize && isPrimaryMouseDown) {
                scheduleResizeSilenceSettle(for: resizedWindow, endsManagedTransition: true)
            } else {
                windowResizeStates[id]?.settleTask?.cancel()
                windowResizeStates[id]?.settleTask = nil
            }
            return
        }

        if !isPrimaryMouseDown { cueWindow?.isTitlebarDragActive = false }
        guard !isWindowTransitionFrozen(resizedWindow) else { return }
        guard resizedWindow.isVisible, !resizedWindow.isMiniaturized,
              !resizedWindow.styleMask.contains(.fullScreen),
              windowResizeStates[id]?.isFullscreenTransitioning != true
        else {
            refreshSettledWindowSizeSnapshot(for: resizedWindow)
            return
        }

        let isTitlebarDragActive = cueWindow?.isTitlebarDragActive == true
        if resizedWindow.inLiveResize, isPrimaryMouseDown, !isTitlebarDragActive {
            windowResizeStates[id]?.settleTask?.cancel()
            windowResizeStates[id]?.settleTask = nil
            if resizedWindow === window, !isWorkbenchChromeHidden {
                let width = resizedWindow.frame.width
                let willAutoCollapse = !appState.workbenchLayout.isCompactWindow
                    && AppShellLayout.isCompactWindow(width: width)
                    && appState.workbenchLayout.isSidebarVisible
                if willAutoCollapse {
                    withAnimation(.easeInOut(duration: AppShellLayout.sidePanelAnimationDuration)) {
                        _ = appState.workbenchLayout.syncCompactWindow(width: width, collapsesSidebar: true)
                    }
                } else {
                    _ = appState.workbenchLayout.syncCompactWindow(width: width, collapsesSidebar: true)
                }
            }
            return
        }

        if let entry = windowResizeStates[id],
           let screen = resizedWindow.screen ?? NSScreen.main,
           let endpoint = WindowTilingEndpointMatcher.matchEndpoint(
               startSize: entry.settledFrame.size,
               startFrame: entry.settledFrame,
               currentFrame: resizedWindow.frame,
               visibleFrame: screen.visibleFrame,
               screenFrame: screen.frame,
               minSize: resizedWindow.minSize,
               margin: WindowTilingEndpointMatcher.tiledWindowMargin(),
               untiledSizes: entry.lastUntiledSize.map { [$0] } ?? [],
               isTitlebarDragRestore: isPrimaryMouseDown && isTitlebarDragActive
           ),
           beginManagedWindowTransition(resizedWindow, startSize: entry.settledFrame.size, endSize: endpoint, isTilingDriven: true)
        {
            resizedWindow.contentView?.layoutSubtreeIfNeeded()
            return
        }

        if !(resizedWindow.inLiveResize && isPrimaryMouseDown) {
            scheduleResizeSilenceSettle(for: resizedWindow, endsManagedTransition: false)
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

        // Window Menu
        let windowMenuItem = NSMenuItem(
            title: L("menu.window"),
            action: nil,
            keyEquivalent: ""
        )
        let windowMenu = NSMenu(title: L("menu.window"))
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
