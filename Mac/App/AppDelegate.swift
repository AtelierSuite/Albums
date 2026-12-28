import AppKit
import CoreSpotlight
import Engine
import UserNotifications
import WidgetKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {

    #if DEBUG && ATELIER_SCREENSHOTS
    lazy var model = AppModel()
    #else
    let model = AppModel()
    #endif
    private var mainWindowController: MainWindowController?
    private var settingsWindowController: SettingsWindowController?
    private lazy var appLock = AppLockController(auth: model.auth)
    private let backgroundSync = BackgroundSyncScheduler()

    func applicationWillFinishLaunching(_ notification: Notification) {
        #if DEBUG && ATELIER_SCREENSHOTS && os(macOS)
        ScreenshotWindow.listen()
        #endif
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenuBuilder.build()
        #if DEBUG
        if ScreenshotSeeder.isActive { return }
        #endif
        appLock.start()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if ScreenshotSeeder.isActive {
            showMainWindow()
            return
        }
        #endif
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        model.mcpServer.configure(navigation: model.navigation, auth: model.auth)
        showMainWindow()
        backgroundSync.start()
        model.mcpServer.startIfEnabled()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.webServer.stop()
        model.mcpServer.stop()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        #if DEBUG
        if ScreenshotSeeder.isActive { return }
        #endif
        Task { await SyncManager.shared.refresh() }
    }

    func applicationDidResignActive(_ notification: Notification) {
        WidgetCenter.shared.reloadTimelines(ofKind: "Photostand")
        WidgetCenter.shared.reloadTimelines(ofKind: "PhotoGrid")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        #if DEBUG && ATELIER_SCREENSHOTS
        guard urls.count == 1, let folder = urls.first,
              folder.isFileURL, folder.standardizedFileURL == PicLibrary.screenshotFolder.standardizedFileURL else { return }
        _ = folder.startAccessingSecurityScopedResource()
        #else
        showMainWindow()
        model.openRequests.urls.append(contentsOf: urls)
        #endif
    }

    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard userActivity.activityType == CSSearchableItemActionType,
              let identifier = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              let item = SpotlightItemID(identifier) else { return false }
        showMainWindow()
        Task {
            if let destination = await DeepLinkRouter.destination(for: item) {
                IntentNavigator.shared.open(destination)
            }
        }
        return true
    }

    @objc func showMainWindow(_ sender: Any? = nil) {
        if mainWindowController == nil {
            mainWindowController = MainWindowController(model: model)
        }
        mainWindowController?.showWindow(nil)
    }

    @objc func showSettings(_ sender: Any?) {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(model: model)
            settingsWindowController?.window?.center()
        }
        settingsWindowController?.showWindow(nil)
    }

    @objc func zoomIn(_ sender: Any?) {
        NotificationCenter.default.post(name: .viewerZoomCommand, object: ViewerZoomCommand.zoomIn)
    }

    @objc func zoomOut(_ sender: Any?) {
        NotificationCenter.default.post(name: .viewerZoomCommand, object: ViewerZoomCommand.zoomOut)
    }

    @objc func zoomToActualSize(_ sender: Any?) {
        NotificationCenter.default.post(name: .viewerZoomCommand, object: ViewerZoomCommand.actualSize)
    }

    @objc func previousPic(_ sender: Any?) {
        NotificationCenter.default.post(name: .viewerNavigateCommand, object: ViewerNavigateCommand.previous)
    }

    @objc func nextPic(_ sender: Any?) {
        NotificationCenter.default.post(name: .viewerNavigateCommand, object: ViewerNavigateCommand.next)
    }

    @objc func newAlbum(_ sender: Any?) {
        MacMenuState.shared.album?.createAlbum()
    }

    @objc func newLibrary(_ sender: Any?) {
        showMainWindow()
        MacMenuState.shared.createLibrary?()
    }

    @objc func findDuplicates(_ sender: Any?) {
        MacMenuState.shared.album?.findDuplicates()
    }

    @objc func sortIntelligently(_ sender: Any?) {
        MacMenuState.shared.album?.sortIntelligently()
    }

    @objc func importFiles(_ sender: Any?) {
        MacMenuState.shared.album?.importFiles()
    }

    @objc func importPhotos(_ sender: Any?) {
        MacMenuState.shared.album?.importPhotos()
    }

    @objc func importVideos(_ sender: Any?) {
        MacMenuState.shared.album?.importVideos()
    }

    @objc func browseAlbums(_ sender: Any?) {
        MacMenuState.shared.album?.browseAlbums()
    }

    @objc func selectFolder(_ sender: Any?) {
        MacMenuState.shared.album?.selectFolder()
    }

    @objc func toggleSectionHeaders(_ sender: Any?) {
        guard let binding = MacMenuState.shared.album?.options.hideSectionHeaders else { return }
        binding.wrappedValue.toggle()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let isAlbumWindowKey = NSApp.keyWindow === mainWindowController?.window
        let isUnlocked = !AppLockController.isEnabled || model.auth.isUnlocked
        switch menuItem.action {
        case #selector(zoomIn(_:)), #selector(zoomOut(_:)), #selector(zoomToActualSize(_:)),
             #selector(previousPic(_:)), #selector(nextPic(_:)):
            return isUnlocked && NSApp.keyWindow?.windowController is ViewerWindowController
        case #selector(toggleSectionHeaders(_:)):
            menuItem.state = MacMenuState.shared.album?.options.hideSectionHeaders.wrappedValue == true ? .on : .off
            return isUnlocked && isAlbumWindowKey && MacMenuState.shared.album != nil
        case #selector(newLibrary(_:)):
            return isUnlocked && MacMenuState.shared.createLibrary != nil
        case #selector(newAlbum(_:)), #selector(importFiles(_:)), #selector(importPhotos(_:)),
             #selector(importVideos(_:)), #selector(browseAlbums(_:)), #selector(selectFolder(_:)),
             #selector(findDuplicates(_:)), #selector(sortIntelligently(_:)):
            return isUnlocked && isAlbumWindowKey && MacMenuState.shared.album != nil
        case #selector(showSettings(_:)):
            return isUnlocked
        default:
            return true
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let showsAlbumOptions = MacMenuState.shared.album != nil
        for item in menu.items where item.tag == MainMenuBuilder.albumOptionsTag {
            item.isHidden = !showsAlbumOptions
        }
    }
}
