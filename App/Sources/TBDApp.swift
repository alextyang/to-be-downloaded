// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import SwiftUI

extension Notification.Name {
    static let openSettingsPane = Notification.Name("openSettingsPane")
}

@main
enum TBDMain {
    static func main() {
        if AppConfig.isHeadlessServer {
            HeadlessTBDApp.main()
        } else {
            DesktopTBDApp.main()
        }
    }
}

struct HeadlessTBDApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

struct DesktopTBDApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var manager: DownloadManager
    @StateObject private var server: ServerController
    @StateObject private var library: LibraryStore
    @StateObject private var settings = AppSettings.shared
    @StateObject private var updater = EngineUpdater()
    @StateObject private var appUpdater = AppUpdater()
    @StateObject private var ffmpeg = FFmpegInstaller()

    init() {
        BinaryLocator.bootstrapExistingFFmpegIfNeeded()
        let store = LibraryStore()
        let downloads = DownloadManager(library: store)
        _library = StateObject(wrappedValue: store)
        _manager = StateObject(wrappedValue: downloads)
        _server = StateObject(wrappedValue: ServerController(downloads: downloads))
    }

    private func undoRedo(text selector: String, library: () -> Void) {
        if NSApp.keyWindow?.firstResponder is NSTextView {
            _ = NSApp.sendAction(Selector((selector)), to: nil, from: nil)
        } else {
            library()
        }
    }

    var body: some Scene {
        Window(AppConfig.displayName, id: "main") {
            RootView(manager: manager, server: server, settings: settings,
                     library: library, updater: updater, appUpdater: appUpdater,
                     ffmpeg: ffmpeg)
                .tint(Theme.ink)
                .task { AppSettings.applyAppearance(settings.appearance) }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1000, height: 680)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    NotificationCenter.default.post(name: .openSettingsPane, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { undoRedo(text: "undo:", library: library.undo) }
                    .keyboardShortcut("z", modifiers: .command)
                Button("Redo") { undoRedo(text: "redo:", library: library.redo) }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra {
            MenuBarView(manager: manager, server: server, settings: settings)
        } label: {
            HStack(spacing: 3) {
                Image(nsImage: MascotImage.menuBar())
                if manager.activeCount > 0 {
                    Text("\(manager.activeCount)").monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
