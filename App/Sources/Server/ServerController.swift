// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import Foundation
import AppKit
import FlyingFox

/// Starts/stops the LAN HTTP server and exposes its state to the UI.
/// Shares the same DownloadManager as the native UI (single engine).
@MainActor
final class ServerController: ObservableObject {

    @Published private(set) var isRunning = false
    @Published private(set) var url: String?
    @Published private(set) var lastError: String?
    /// Last call from a network device (poll /api/jobs). Used to display
    /// "device connected" as long as a client keeps the page open.
    @Published private(set) var lastClientPing: Date?

    private(set) var port: UInt16
    private let downloads: DownloadManager
    private let updater: EngineUpdater?
    private var server: HTTPServer?
    private var task: Task<Void, Never>?

    init(downloads: DownloadManager, updater: EngineUpdater? = nil) {
        self.downloads = downloads
        self.updater = updater
        self.port = AppSettings.shared.port
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    func start() {
        guard server == nil else { return }
        lastError = nil
        port = AppSettings.runtimePortOverride() ?? AppSettings.shared.port

        let server: HTTPServer
        do {
            server = try HTTPServer(address: .inet(ip4: "127.0.0.1", port: port))
        } catch {
            lastError = "Could not create loopback address for 127.0.0.1:\(port): \(error.localizedDescription)"
            return
        }
        self.server = server

        url = "http://127.0.0.1:\(port)"
        isRunning = true

        let iconData = AppIcon.png(size: 512)
        let faviconData = AppIcon.favicon(size: 64)

        task = Task { [weak self] in
            await self?.configureRoutes(on: server, iconData: iconData, faviconData: faviconData)
            do {
                try await server.run()
            } catch {
                if Task.isCancelled { return }
                await MainActor.run {
                    self?.lastError = error.localizedDescription
                    self?.isRunning = false
                    self?.server = nil
                    self?.url = nil
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        let server = self.server
        Task { await server?.stop() }
        self.server = nil
        task = nil
        isRunning = false
        url = nil
        lastClientPing = nil
    }

    /// Restarts the server (e.g. after a port change in Settings).
    func restart() {
        stop()
        start()
    }

    private func noteClientActivity() { lastClientPing = Date() }

    // MARK: - Helpers

    private nonisolated static func jsonResponse<T: Encodable>(
        _ payload: T, status: HTTPStatusCode = .ok
    ) -> HTTPResponse {
        let data = (try? JSONEncoder().encode(payload)) ?? Data("{}".utf8)
        return HTTPResponse(
            statusCode: status,
            headers: HTTPHeaders([.contentType: "application/json"]),
            body: data
        )
    }

    private nonisolated static func errorResponse(
        _ message: String, status: HTTPStatusCode = .badRequest
    ) -> HTTPResponse {
        jsonResponse(["error": message], status: status)
    }

    private static func makeSettingsDTO(
        updater: EngineUpdater?,
        overrides: [CookieBrowser: CookieBrowser.VerificationState] = [:]
    ) -> SettingsDTO {
        let s = AppSettings.shared
        let installed = CookieBrowser.installed { id in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil
        }
        let safariOK = CookieBrowser.canReadSafariCookies()
        let permissions = installed.map { browser in
            let state = overrides[browser] ?? CookieBrowser.passiveState(
                for: browser,
                verifiedBrowsers: s.verifiedCookieBrowsers,
                verifiedCounts: s.verifiedCookieCounts,
                canReadSafari: safariOK
            )
            return BrowserPermissionDTO(
                id: browser.rawValue,
                label: browser.label,
                status: state.statusCode,
                detail: state.detail(for: browser),
                verified: state.isVerified,
                cookieCount: state.verifiedCookieCount
            )
        }
        return SettingsDTO(
            defaultKind: s.defaultKind.rawValue,
            defaultVideoQuality: s.defaultVideoQuality.rawValue,
            videoContainer: s.videoContainer.rawValue,
            videoCodecPolicy: s.videoCodecPolicy.rawValue,
            audioFormat: s.audioFormat.rawValue,
            defaultAudioBitrate: s.defaultAudioBitrate.rawValue,
            embedSubtitles: s.embedSubtitles,
            saveSubtitleFile: s.saveSubtitleFile,
            subtitleLanguage: s.subtitleLanguage.rawValue,
            customSubtitleLanguage: s.customSubtitleLanguage,
            autoSubtitles: s.autoSubtitles,
            filenameTemplate: s.filenameTemplate.rawValue,
            filenameCustom: s.filenameCustom,
            maxConcurrent: s.maxConcurrent,
            updateChannel: s.updateChannel.rawValue,
            autoUpdateEngine: s.autoUpdateEngine,
            ytDlpVersion: updater?.installedVersion,
            useCookieFile: s.useCookieFile,
            hasCookieFile: CookieBrowser.hasCookieFile,
            cookieBrowser: s.cookieBrowser?.rawValue,
            installedBrowsers: installed.map(\.rawValue),
            browserPermissions: permissions,
            signedByDeveloperID: CodeSignature.isSignedByUs()
        )
    }

    private static func applySettingsUpdate(
        _ dto: SettingsUpdateDTO, downloads: DownloadManager, updater: EngineUpdater?
    ) -> SettingsDTO {
        let s = AppSettings.shared
        var needsReconfigure = false
        if let v = dto.defaultKind, let val = MediaKind(rawValue: v) { s.defaultKind = val }
        if let v = dto.defaultVideoQuality, let val = VideoQuality(rawValue: v) { s.defaultVideoQuality = val }
        if let v = dto.videoContainer, let val = VideoContainer(rawValue: v) { s.videoContainer = val }
        if let v = dto.videoCodecPolicy, let val = VideoCodecPolicy(rawValue: v) { s.videoCodecPolicy = val }
        if let v = dto.audioFormat, let val = AudioFormat(rawValue: v) { s.audioFormat = val }
        if let v = dto.defaultAudioBitrate, let val = AudioBitrate(rawValue: v) { s.defaultAudioBitrate = val }
        if let v = dto.embedSubtitles { s.embedSubtitles = v }
        if let v = dto.saveSubtitleFile { s.saveSubtitleFile = v }
        if let v = dto.subtitleLanguage, let val = SubtitleLanguage(rawValue: v) {
            s.subtitleLanguage = val
            needsReconfigure = true
        }
        if let v = dto.customSubtitleLanguage {
            s.customSubtitleLanguage = v
            needsReconfigure = true
        }
        if let v = dto.autoSubtitles {
            s.autoSubtitles = v
            needsReconfigure = true
        }
        if let v = dto.filenameTemplate, let val = FilenameTemplate(rawValue: v) {
            s.filenameTemplate = val
            needsReconfigure = true
        }
        if let v = dto.filenameCustom {
            s.filenameCustom = v
            needsReconfigure = true
        }
        if let v = dto.maxConcurrent {
            s.maxConcurrent = min(max(v, 1), 5)
        }
        if let v = dto.updateChannel, let val = UpdateChannel(rawValue: v) {
            s.updateChannel = val
        }
        if let v = dto.autoUpdateEngine {
            s.autoUpdateEngine = v
        }
        if let v = dto.useCookieFile {
            s.useCookieFile = v
            needsReconfigure = true
        }
        if dto.clearCookieBrowser == true {
            s.cookieBrowser = nil
            needsReconfigure = true
        } else if let v = dto.cookieBrowser {
            if v.isEmpty {
                s.cookieBrowser = nil
            } else if let b = CookieBrowser(rawValue: v) {
                s.cookieBrowser = b
            }
            needsReconfigure = true
        }
        if needsReconfigure { downloads.reconfigure() }
        return makeSettingsDTO(updater: updater)
    }

    // MARK: - Routes

    private func configureRoutes(
        on server: HTTPServer, iconData: Data?, faviconData: Data?
    ) async {
        let downloads = self.downloads
        let updater = self.updater
        let appName = AppConfig.displayName
        let shortName = AppConfig.shortName

        // Web page
        await server.appendRoute("GET /") { _ in
            let audioBitrateSelectable = await MainActor.run {
                AppSettings.shared.audioFormat.usesBitrate
            }
            let html = WebUI.indexHTML(
                appName: appName, shortName: shortName,
                audioBitrateSelectable: audioBitrateSelectable)
            return HTTPResponse(statusCode: .ok,
                                headers: HTTPHeaders([.contentType: "text/html; charset=utf-8"]),
                                body: Data(html.utf8))
        }

        // PWA manifest ("Add to Home Screen").
        await server.appendRoute("GET /manifest.webmanifest") { _ in
            HTTPResponse(statusCode: .ok,
                         headers: HTTPHeaders([.contentType: "application/manifest+json"]),
                         body: Data(WebUI.manifestJSON(appName: appName,
                                                       shortName: shortName).utf8))
        }

        // Home screen icon (PWA + apple-touch-icon).
        await server.appendRoute("GET /icon-512.png") { _ in
            guard let iconData else {
                return HTTPResponse(statusCode: .notFound, body: Data())
            }
            return HTTPResponse(statusCode: .ok,
                                headers: HTTPHeaders([.contentType: "image/png"]),
                                body: iconData)
        }

        // Tab icon.
        await server.appendRoute("GET /favicon.png") { _ in
            guard let faviconData else {
                return HTTPResponse(statusCode: .notFound, body: Data())
            }
            return HTTPResponse(statusCode: .ok,
                                headers: HTTPHeaders([.contentType: "image/png"]),
                                body: faviconData)
        }

        // Job list (session + persistent library items still on disk).
        await server.appendRoute("GET /api/jobs") { [weak self] _ in
            await self?.noteClientActivity()
            let jobs = await downloads.snapshot()
            return Self.jsonResponse(jobs)
        }

        // Contextual metadata preview (no download).
        await server.appendRoute("GET /api/metadata") { request in
            let url = request.query["url"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !url.isEmpty, MediaLink.isSupported(url) else {
                return Self.errorResponse("unavailable", status: .notFound)
            }
            let inputs = MediaLink.extractInputs(from: url)
            if inputs.count > 1 {
                return Self.jsonResponse(MetadataDTO(
                    playlistStubTitle: "\(inputs.count) links ready",
                    playlistURL: nil,
                    focusedVideoID: nil
                ))
            }
            let target = inputs.first ?? url
            let playlistLike = MediaLink.isPlaylistLike(target)
            let playlistURL = YouTubeLink.playlistURL(from: target) ?? (playlistLike ? target : nil)
            let focusedID = YouTubeLink.videoID(from: target)

            if let meta = await downloads.fetchMetadata(urlString: target) {
                let (hasVideo, hasAudio) = await MainActor.run {
                    (
                        downloads.library.existing(forURL: target, kind: .video) != nil,
                        downloads.library.existing(forURL: target, kind: .audio) != nil
                    )
                }
                return Self.jsonResponse(MetadataDTO(
                    meta,
                    isPlaylist: playlistLike,
                    playlistURL: playlistURL,
                    focusedVideoID: focusedID,
                    alreadyDownloadedVideo: hasVideo,
                    alreadyDownloadedAudio: hasAudio
                ))
            }
            if playlistLike {
                return Self.jsonResponse(MetadataDTO(
                    playlistStubTitle: "Playlist",
                    playlistURL: playlistURL,
                    focusedVideoID: focusedID
                ))
            }
            return Self.errorResponse("unavailable", status: .notFound)
        }

        // Playlist inspection.
        await server.appendRoute("GET /api/playlist") { request in
            let raw = request.query["url"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !raw.isEmpty, MediaLink.isSupported(raw) else {
                return Self.errorResponse("invalid url", status: .badRequest)
            }
            let inputs = MediaLink.extractInputs(from: raw)
            if inputs.count > 1 {
                let entries = await MainActor.run {
                    inputs.enumerated().map { idx, item in
                        let already = downloads.library.existing(forURL: item, kind: .video) != nil
                            || downloads.library.existing(forURL: item, kind: .audio) != nil
                        return PlaylistEntryDTO(
                            id: YouTubeLink.videoID(from: item) ?? "batch-\(idx)",
                            title: item,
                            duration: nil,
                            url: item,
                            thumbnail: YouTubeLink.thumbnailURL(for: item) ?? "",
                            alreadyDownloaded: already
                        )
                    }
                }
                return Self.jsonResponse(PlaylistDTO(
                    title: "\(entries.count) pasted links",
                    entries: entries,
                    focusedVideoID: nil
                ))
            }
            let focusedID = YouTubeLink.videoID(from: raw)
            let target = YouTubeLink.playlistURL(from: raw) ?? raw
            guard let playlist = await downloads.fetchPlaylist(urlString: target) else {
                return Self.errorResponse("unavailable", status: .notFound)
            }
            let entries = await MainActor.run {
                playlist.entries.map { entry in
                    let already = downloads.library.existing(forURL: entry.url, kind: .video) != nil
                        || downloads.library.existing(forURL: entry.url, kind: .audio) != nil
                    return PlaylistEntryDTO(
                        id: entry.id,
                        title: entry.title,
                        duration: entry.duration,
                        url: entry.url,
                        thumbnail: entry.thumbnailURL,
                        alreadyDownloaded: already
                    )
                }
            }
            return Self.jsonResponse(PlaylistDTO(
                title: playlist.title,
                entries: entries,
                focusedVideoID: focusedID
            ))
        }

        // Queue multiple selected playlist/batch entries.
        await server.appendRoute("POST /api/playlist") { request in
            guard let body = try? await request.bodyData,
                  let dto = try? JSONDecoder().decode(PlaylistDownloadRequestDTO.self, from: body),
                  !dto.urls.isEmpty else {
                return Self.errorResponse("invalid request", status: .badRequest)
            }
            let defaults = await MainActor.run { AppSettings.shared.currentDefaultFormat }
            let format = dto.toFormat(defaults: defaults)
            var ids: [String] = []
            for link in dto.urls.reversed() {
                if let id = await downloads.startDownload(urlString: link, format: format) {
                    ids.append(id.uuidString)
                }
            }
            return Self.jsonResponse(["ids": Array(ids.reversed())])
        }

        // New download (single URL, multi-line URLs, or multi-range clips).
        await server.appendRoute("POST /api/download") { request in
            guard let body = try? await request.bodyData,
                  let dto = try? JSONDecoder().decode(DownloadRequestDTO.self, from: body),
                  MediaLink.isSupported(dto.url) else {
                return Self.errorResponse("invalid request", status: .badRequest)
            }
            if dto.hasMalformedRange {
                return Self.errorResponse("invalid range", status: .badRequest)
            }
            let defaults = await MainActor.run { AppSettings.shared.currentDefaultFormat }
            let format = dto.toFormat(defaults: defaults)
            let inputs = MediaLink.extractInputs(from: dto.url)

            if inputs.count > 1 {
                var firstID = ""
                for link in inputs.reversed() {
                    if let id = await downloads.startDownload(urlString: link, format: format) {
                        firstID = id.uuidString
                    }
                }
                return Self.jsonResponse(["id": firstID])
            }

            let target = inputs.first ?? dto.url.trimmingCharacters(in: .whitespacesAndNewlines)
            if let requestedRanges = dto.resolvedRanges, !requestedRanges.isEmpty {
                let duration = await downloads.fetchMetadata(urlString: target)?.duration
                let normalized: [ClipRange]
                if let duration, duration > 0 {
                    normalized = ClipRange.normalized(requestedRanges, duration: duration)
                    guard !normalized.isEmpty else {
                        return Self.errorResponse("range past the end of the video", status: .badRequest)
                    }
                } else {
                    normalized = ClipRange.normalized(requestedRanges, duration: nil)
                }
                if normalized.count == 1, let single = normalized.first {
                    let id = await downloads.startDownload(
                        urlString: target, format: format, range: single)
                    return Self.jsonResponse(["id": id?.uuidString ?? ""])
                }
                let ids = await downloads.startClips(
                    urlString: target, format: format, ranges: normalized, duration: duration)
                return Self.jsonResponse(["id": ids.first?.uuidString ?? ""])
            }

            let id = await downloads.startDownload(
                urlString: target, format: format, range: nil)
            return Self.jsonResponse(["id": id?.uuidString ?? ""])
        }

        // Webhook entry point for IFTTT liked tweets / external automation
        await server.appendRoute("POST /api/webhook/tweet") { request in
            let bodyData = try? await request.bodyData
            let rawText: String? = {
                if let bodyData,
                   let dto = try? JSONDecoder().decode(WebhookTweetRequestDTO.self, from: bodyData),
                   let candidate = dto.candidateText {
                    return candidate
                }
                if let bodyData,
                   let raw = String(data: bodyData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !raw.isEmpty {
                    return raw
                }
                return request.query["url"]
            }()
            guard let rawText, let targetURL = MediaLink.extractFirstTweetOrMediaURL(from: rawText) else {
                return Self.errorResponse("missing or invalid tweet URL", status: .badRequest)
            }
            Task { _ = await downloads.enqueueWebhookVideo(urlString: targetURL) }
            return Self.jsonResponse([
                "ok": "true",
                "status": "accepted",
                "url": targetURL,
            ], status: .accepted)
        }

        // Cancel a download
        await server.appendRoute("POST /api/cancel/:id") { (_: HTTPRequest, id: String) in
            if let uuid = UUID(uuidString: id) { await downloads.cancel(uuid) }
            return HTTPResponse(statusCode: .ok,
                                headers: HTTPHeaders([.contentType: "application/json"]),
                                body: Data("{}".utf8))
        }

        // Pause / Resume / Retry
        await server.appendRoute("POST /api/pause/:id") { (_: HTTPRequest, id: String) in
            if let uuid = UUID(uuidString: id) { await downloads.pause(uuid) }
            return Self.jsonResponse([String: String]())
        }

        await server.appendRoute("POST /api/resume/:id") { (_: HTTPRequest, id: String) in
            if let uuid = UUID(uuidString: id) { await downloads.resume(uuid) }
            return Self.jsonResponse([String: String]())
        }

        await server.appendRoute("POST /api/retry/:id") { (_: HTTPRequest, id: String) in
            if let uuid = UUID(uuidString: id) { _ = await downloads.retry(uuid) }
            return Self.jsonResponse([String: String]())
        }

        // Clear completed/failed/cancelled downloads from the active view
        await server.appendRoute("POST /api/clear") { _ in
            await downloads.removeCompleted()
            return Self.jsonResponse([String: String]())
        }

        // Fetch / update standing preferences
        await server.appendRoute("GET /api/settings") { _ in
            let dto = await MainActor.run {
                Self.makeSettingsDTO(updater: updater)
            }
            return Self.jsonResponse(dto)
        }

        let updateSettingsHandler: @Sendable (HTTPRequest) async -> HTTPResponse = { request in
            guard let body = try? await request.bodyData,
                  let dto = try? JSONDecoder().decode(SettingsUpdateDTO.self, from: body) else {
                return Self.errorResponse("invalid settings", status: .badRequest)
            }
            let updated = await MainActor.run {
                Self.applySettingsUpdate(dto, downloads: downloads, updater: updater)
            }
            return Self.jsonResponse(updated)
        }
        await server.appendRoute("POST /api/settings", handler: updateSettingsHandler)
        await server.appendRoute("PUT /api/settings", handler: updateSettingsHandler)

        // Upload or clear Netscape cookies.txt for headless authentication
        await server.appendRoute("POST /api/cookies") { request in
            guard let body = try? await request.bodyData,
                  let dto = try? JSONDecoder().decode(CookieUploadDTO.self, from: body) else {
                return Self.errorResponse("invalid request", status: .badRequest)
            }
            let trimmed = dto.content.trimmingCharacters(in: .whitespacesAndNewlines)
            let fileURL = CookieBrowser.cookieFileURL
            if trimmed.isEmpty {
                try? FileManager.default.removeItem(at: fileURL)
                let updated = await MainActor.run {
                    AppSettings.shared.useCookieFile = false
                    downloads.reconfigure()
                    return Self.makeSettingsDTO(updater: updater)
                }
                return Self.jsonResponse(updated)
            }
            let dir = fileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? Data((trimmed + "\n").utf8).write(to: fileURL, options: .atomic)
            try? FileManager.default.setAttributes(
                [.posixPermissions: NSNumber(value: 0o600)],
                ofItemAtPath: fileURL.path
            )
            let updated = await MainActor.run {
                AppSettings.shared.useCookieFile = true
                downloads.reconfigure()
                return Self.makeSettingsDTO(updater: updater)
            }
            return Self.jsonResponse(updated)
        }

        // Probe & verify browser cookie readability without network calls
        await server.appendRoute("POST /api/cookies/verify") { request in
            guard let body = try? await request.bodyData,
                  let dto = try? JSONDecoder().decode(CookieVerifyRequestDTO.self, from: body),
                  let browser = CookieBrowser(rawValue: dto.browser) else {
                return Self.errorResponse("invalid browser", status: .badRequest)
            }
            guard let ytDlp = try? BinaryLocator.effectiveYtDlp() else {
                return Self.errorResponse("yt-dlp executable is missing", status: .internalServerError)
            }
            let state = await CookieBrowser.verify(browser: browser, ytDlp: ytDlp)
            let updated = await MainActor.run {
                if case .verified(let count) = state {
                    AppSettings.shared.recordBrowserVerified(browser, cookieCount: count)
                } else {
                    AppSettings.shared.clearBrowserVerification(browser)
                }
                downloads.reconfigure()
                return Self.makeSettingsDTO(updater: updater, overrides: [browser: state])
            }
            return Self.jsonResponse(updated)
        }

        // Trigger yt-dlp update check from web Settings
        await server.appendRoute("POST /api/engine/update") { _ in
            if let updater {
                await updater.checkForUpdate(userInitiated: true)
            }
            let dto = await MainActor.run {
                Self.makeSettingsDTO(updater: updater)
            }
            return Self.jsonResponse(dto)
        }

        // Fetch the finished file (streamed, or zipped when split into chapters)
        await server.appendRoute("GET /api/file/:id") { (_: HTTPRequest, id: String) in
            guard let uuid = UUID(uuidString: id),
                  let fileURL = await downloads.fileURL(forJobID: uuid) else {
                return HTTPResponse(statusCode: .notFound, body: Data("File unavailable".utf8))
            }

            var targetURL = fileURL
            if await downloads.isSplitChaptersJob(id: uuid) {
                let chaptersDir = fileURL.deletingLastPathComponent()
                    .appendingPathComponent(
                        fileURL.deletingPathExtension().lastPathComponent + " (Chapters)",
                        isDirectory: true
                    )
                if FileManager.default.fileExists(atPath: chaptersDir.path) {
                    let cacheDir = AppConfig.cacheDirectory
                    try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
                    let zipURL = cacheDir.appendingPathComponent("chapters-\(uuid.uuidString).zip")
                    if !FileManager.default.fileExists(atPath: zipURL.path) {
                        _ = try? await ProcessRunner.run(
                            executable: URL(fileURLWithPath: "/usr/bin/ditto"),
                            arguments: ["-c", "-k", "--keepParent", chaptersDir.path, zipURL.path],
                            timeout: 60
                        )
                    }
                    if FileManager.default.fileExists(atPath: zipURL.path) {
                        targetURL = zipURL
                    }
                }
            }

            guard let body = try? HTTPBodySequence(file: targetURL) else {
                return HTTPResponse(statusCode: .notFound, body: Data("File unavailable".utf8))
            }
            let name = targetURL == fileURL
                ? fileURL.lastPathComponent
                : (fileURL.deletingPathExtension().lastPathComponent + " (Chapters).zip")
            let encoded = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name
            return HTTPResponse(
                statusCode: .ok,
                headers: HTTPHeaders([
                    .contentType: targetURL.pathExtension == "zip"
                        ? "application/zip"
                        : "application/octet-stream",
                    .contentDisposition: "attachment; filename=\"\(name)\"; filename*=UTF-8''\(encoded)",
                ]),
                body: body
            )
        }
    }
}
