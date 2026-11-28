// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import AppKit

extension Notification.Name {
    /// Link received from outside: `tbd://` scheme, macOS service,
    /// share extension.
    static let externalDownloadRequest = Notification.Name("externalDownloadRequest")
}

/// Application delegate supporting both desktop GUI mode (MacBook, no web server)
/// and headless server mode (Mini behind the ops port doorbell).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    private let services = ServiceProvider()
    private var library: LibraryStore?
    private var manager: DownloadManager?
    private var server: ServerController?
    private var updater: EngineUpdater?
    private var ffmpeg: FFmpegInstaller?
    private var updateTask: Task<Void, Never>?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(AppConfig.isHeadlessServer ? .accessory : .regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let headless = AppConfig.isHeadlessServer
        NSApp.setActivationPolicy(headless ? .accessory : .regular)
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.servicesProvider = services
        NSUpdateDynamicServices()

        BinaryLocator.bootstrapExistingFFmpegIfNeeded()

        guard headless else {
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let store = LibraryStore()
        let downloads = DownloadManager(library: store)
        let engineUpdater = EngineUpdater()
        let httpServer = ServerController(downloads: downloads, updater: engineUpdater)
        let ffmpegInstaller = FFmpegInstaller()

        self.library = store
        self.manager = downloads
        self.server = httpServer
        self.updater = engineUpdater
        self.ffmpeg = ffmpegInstaller

        httpServer.start()
        store.pruneMissingFiles()
        downloads.loadResumable()

        updateTask = Task {
            await engineUpdater.checkForUpdate(userInitiated: false)
            await ffmpegInstaller.checkForUpdate(userInitiated: false)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_600 * 1_000_000_000)
                if Task.isCancelled { break }
                await engineUpdater.checkForUpdate(userInitiated: false)
                await ffmpegInstaller.checkForUpdate(userInitiated: false)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        updateTask?.cancel()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { Self.handle(url) }
    }

    /// `tbd://download?url=<encoded link>`
    nonisolated static func handle(_ url: URL) {
        guard url.scheme?.lowercased() == AppConfig.urlScheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let link = components.queryItems?.first(where: { $0.name == "url" })?.value,
              MediaLink.isSingleInput(link)
        else { return }
        post(link)
    }

    nonisolated static func post(_ link: String) {
        NotificationCenter.default.post(
            name: .externalDownloadRequest, object: nil, userInfo: ["url": link])
    }
}

/// "Download with …" entry in the Services menu.
final class ServiceProvider: NSObject {
    @objc func downloadYouTubeLink(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let candidates = [
            pasteboard.string(forType: .URL),
            pasteboard.string(forType: .string),
        ].compactMap { $0 }

        guard let link = candidates
            .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            .first(where: MediaLink.isSingleInput)
        else {
            error.pointee = "That is not a supported media link." as NSString
            return
        }
        AppDelegate.post(link)
    }
}
