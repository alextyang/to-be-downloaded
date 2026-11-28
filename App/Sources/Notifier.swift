// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import Foundation
import UserNotifications
import AppKit

/// System notifications of download completion (disabled in headless mode).
final class Notifier: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = Notifier()

    private override init() {
        super.init()
    }

    /// Request authorization on first launch (no-op in headless mode).
    func requestAuthorization() {}

    /// Post a "download complete" notification (no-op in headless mode).
    func downloadFinished(title: String, fileURL: URL?) {}
}
