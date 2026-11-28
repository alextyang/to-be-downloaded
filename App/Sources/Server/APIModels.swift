// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import Foundation

/// Shared helper to apply request overrides onto a baseline `DownloadFormat`.
enum FormatOverrideMapper {
    static func apply(
        kind: String,
        quality: String?,
        sponsorBlock: Bool? = nil,
        hdr: Bool? = nil,
        highFPS: Bool? = nil,
        splitChapters: Bool? = nil,
        audioLanguage: String? = nil,
        liveFromStart: Bool? = nil,
        waitForVideo: Bool? = nil,
        to defaults: DownloadFormat
    ) -> DownloadFormat {
        let mediaKind = MediaKind(rawValue: kind) ?? .video
        var format = defaults
        format.kind = mediaKind
        if let quality, !quality.isEmpty {
            switch mediaKind {
            case .video:
                if quality.lowercased() == "max" {
                    format.videoQuality = .max
                } else if let h = Int(quality), let q = VideoQuality(rawValue: h) {
                    format.videoQuality = q
                }
            case .audio:
                if let b = Int(quality), let br = AudioBitrate(rawValue: b) {
                    format.audioBitrate = br
                }
            }
        }
        if let sponsorBlock { format.sponsorBlock = sponsorBlock }
        if let hdr { format.preferHDR = hdr }
        if let highFPS { format.preferHighFPS = highFPS }
        if let splitChapters { format.splitChapters = splitChapters }
        if let audioLanguage {
            let trimmed = audioLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
            format.audioLanguage = trimmed.isEmpty ? nil : trimmed
        }
        if let liveFromStart { format.liveFromStart = liveFromStart }
        if let waitForVideo { format.waitForVideo = waitForVideo }
        return format
    }
}

/// Download request received from the web UI.
struct DownloadRequestDTO: Codable, Sendable {
    let url: String
    let kind: String        // "video" | "audio"
    let quality: String?    // "360".."2160" / "max"  or  "128".."320"
    /// Optional single part of the video, in seconds. Both or neither.
    var start: Double? = nil
    var end: Double? = nil
    /// Optional multiple clip ranges. Takes precedence over `start`/`end` when present.
    var ranges: [ClipRange]? = nil
    /// Per-link contextual toggles.
    var sponsorBlock: Bool? = nil
    var hdr: Bool? = nil
    var highFPS: Bool? = nil
    var splitChapters: Bool? = nil
    var audioLanguage: String? = nil
    var liveFromStart: Bool? = nil
    var waitForVideo: Bool? = nil

    /// The single part to download, or `nil` when the two times do not make a range
    /// (the server then answers 400 rather than fetch the whole video).
    var clipRange: ClipRange? {
        guard let start, let end else { return nil }
        let range = ClipRange(start: max(0, start), end: end)
        return range.isValid ? range : nil
    }

    /// Validated clip ranges (supports both `ranges` array and legacy `start`/`end`).
    var resolvedRanges: [ClipRange]? {
        if let ranges, !ranges.isEmpty {
            let valid = ranges.map { ClipRange(start: max(0, $0.start), end: $0.end) }.filter(\.isValid)
            return valid.isEmpty ? nil : valid
        }
        if let single = clipRange { return [single] }
        return nil
    }

    /// True if the request included malformed clip inputs.
    var hasMalformedRange: Bool {
        if let ranges, !ranges.isEmpty {
            return ranges.contains { !ClipRange(start: max(0, $0.start), end: $0.end).isValid }
        }
        return (start != nil || end != nil) && clipRange == nil
    }

    /// `defaults` carries what the web page does not expose per request (audio
    /// container, subtitles, codec policy): these choices belong to settings.
    func toFormat(defaults: DownloadFormat) -> DownloadFormat {
        FormatOverrideMapper.apply(
            kind: kind,
            quality: quality,
            sponsorBlock: sponsorBlock,
            hdr: hdr,
            highFPS: highFPS,
            splitChapters: splitChapters,
            audioLanguage: audioLanguage,
            liveFromStart: liveFromStart,
            waitForVideo: waitForVideo,
            to: defaults
        )
    }
}

/// Snapshot of a job exposed as JSON to the web UI.
struct JobDTO: Codable, Sendable {
    let id: String
    let title: String
    let channel: String?
    let thumbnail: String?
    let format: String
    let state: String
    /// OVERALL progress [0...1], same as the native app's bar:
    /// one continuous race, from the first byte to the end of assembly.
    let progress: Double
    /// Current stream progress, for byte counters.
    let fraction: Double?
    let downloaded: Int64?
    let total: Int64?
    let speed: Double?
    let eta: Double?
    let fileName: String?
    let fileSize: Int64?
    let error: String?
    let canFetch: Bool

    init(
        id: String,
        title: String,
        channel: String?,
        thumbnail: String?,
        format: String,
        state: String,
        progress: Double,
        fraction: Double?,
        downloaded: Int64?,
        total: Int64?,
        speed: Double?,
        eta: Double?,
        fileName: String?,
        fileSize: Int64?,
        error: String?,
        canFetch: Bool
    ) {
        self.id = id
        self.title = title
        self.channel = channel
        self.thumbnail = thumbnail
        self.format = format
        self.state = state
        self.progress = progress
        self.fraction = fraction
        self.downloaded = downloaded
        self.total = total
        self.speed = speed
        self.eta = eta
        self.fileName = fileName
        self.fileSize = fileSize
        self.error = error
        self.canFetch = canFetch
    }

    init(_ job: DownloadJob) {
        id = job.id.uuidString
        title = job.displayTitle
        channel = job.metadata?.channel
        thumbnail = job.metadata?.thumbnailURL
        format = job.formatLabel
        state = job.state.apiValue
        progress = job.state == .completed ? 1 : job.overallProgress
        fraction = job.progress?.fraction
        downloaded = job.progress?.downloadedBytes
        total = job.progress?.totalBytes
        speed = job.progress?.speed
        eta = job.progress?.eta
        fileName = job.fileName
        fileSize = job.fileSize
        error = job.errorMessage
        canFetch = job.state == .completed && (job.fileURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
    }
}

/// Metadata preview exposed to the web UI (endpoint /api/metadata).
struct MetadataDTO: Codable, Sendable {
    let title: String
    let channel: String?
    let duration: Double?
    let thumbnail: String?
    let isLive: Bool
    let isUpcoming: Bool
    let hasHDR: Bool
    let hasHighFPS: Bool
    let maxFPS: Int?
    let hasSponsorBlock: Bool
    let sponsorSegmentsCount: Int
    let chapters: [MediaMetadata.Chapter]
    let audioLanguages: [String]
    let availableHeights: [Int]
    let videoBytes: [String: Int64]?
    let audioBytes: Int64?
    let isPlaylist: Bool
    let playlistURL: String?
    let focusedVideoID: String?
    let alreadyDownloadedVideo: Bool
    let alreadyDownloadedAudio: Bool

    init(
        _ meta: MediaMetadata,
        isPlaylist: Bool = false,
        playlistURL: String? = nil,
        focusedVideoID: String? = nil,
        alreadyDownloadedVideo: Bool = false,
        alreadyDownloadedAudio: Bool = false
    ) {
        title = meta.title
        channel = meta.channel
        duration = meta.duration
        thumbnail = meta.thumbnailURL
        isLive = meta.isLive
        isUpcoming = meta.isUpcoming
        hasHDR = meta.hasHDR
        hasHighFPS = meta.hasHighFPS
        maxFPS = meta.maxFPS
        hasSponsorBlock = meta.hasSponsorBlock
        sponsorSegmentsCount = meta.sponsorSegmentsCount
        chapters = meta.chapters
        audioLanguages = meta.audioLanguages
        availableHeights = meta.availableHeights
        videoBytes = meta.videoBytes.map { dict in
            Dictionary(uniqueKeysWithValues: dict.map { (String($0.key), $0.value) })
        }
        audioBytes = meta.audioBytes
        self.isPlaylist = isPlaylist
        self.playlistURL = playlistURL
        self.focusedVideoID = focusedVideoID
        self.alreadyDownloadedVideo = alreadyDownloadedVideo
        self.alreadyDownloadedAudio = alreadyDownloadedAudio
    }

    init(playlistStubTitle: String, playlistURL: String?, focusedVideoID: String?) {
        title = playlistStubTitle
        channel = nil
        duration = nil
        thumbnail = nil
        isLive = false
        isUpcoming = false
        hasHDR = false
        hasHighFPS = false
        maxFPS = nil
        hasSponsorBlock = false
        sponsorSegmentsCount = 0
        chapters = []
        audioLanguages = []
        availableHeights = []
        videoBytes = nil
        audioBytes = nil
        isPlaylist = true
        self.playlistURL = playlistURL
        self.focusedVideoID = focusedVideoID
        alreadyDownloadedVideo = false
        alreadyDownloadedAudio = false
    }
}

struct PlaylistEntryDTO: Codable, Sendable {
    let id: String
    let title: String
    let duration: Double?
    let url: String
    let thumbnail: String
    let alreadyDownloaded: Bool
}

struct PlaylistDTO: Codable, Sendable {
    let title: String
    let entries: [PlaylistEntryDTO]
    let focusedVideoID: String?
}

struct PlaylistDownloadRequestDTO: Codable, Sendable {
    let urls: [String]
    let kind: String
    let quality: String?
    var sponsorBlock: Bool? = nil
    var hdr: Bool? = nil
    var highFPS: Bool? = nil
    var audioLanguage: String? = nil

    func toFormat(defaults: DownloadFormat) -> DownloadFormat {
        FormatOverrideMapper.apply(
            kind: kind,
            quality: quality,
            sponsorBlock: sponsorBlock,
            hdr: hdr,
            highFPS: highFPS,
            audioLanguage: audioLanguage,
            to: defaults
        )
    }
}

struct BrowserPermissionDTO: Codable, Sendable {
    let id: String
    let label: String
    let status: String
    let detail: String
    let verified: Bool
    let cookieCount: Int?
}

struct CookieVerifyRequestDTO: Codable, Sendable {
    let browser: String
}

struct WebhookTweetRequestDTO: Codable, Sendable {
    var url: String? = nil
    var tweet: String? = nil
    var tweet_url: String? = nil
    var link: String? = nil
    var text: String? = nil

    var candidateText: String? {
        [url, tweet_url, link, tweet, text]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }
}

struct SettingsDTO: Codable, Sendable {
    let defaultKind: String
    let defaultVideoQuality: Int
    let videoContainer: String
    let videoCodecPolicy: String
    let audioFormat: String
    let defaultAudioBitrate: Int
    let embedSubtitles: Bool
    let saveSubtitleFile: Bool
    let subtitleLanguage: String
    let customSubtitleLanguage: String
    let autoSubtitles: Bool
    let filenameTemplate: String
    let filenameCustom: String
    let maxConcurrent: Int
    let updateChannel: String
    let autoUpdateEngine: Bool
    let ytDlpVersion: String?
    let useCookieFile: Bool
    let hasCookieFile: Bool
    let cookieBrowser: String?
    let installedBrowsers: [String]
    let browserPermissions: [BrowserPermissionDTO]
    let signedByDeveloperID: Bool
}

struct SettingsUpdateDTO: Codable, Sendable {
    var defaultKind: String? = nil
    var defaultVideoQuality: Int? = nil
    var videoContainer: String? = nil
    var videoCodecPolicy: String? = nil
    var audioFormat: String? = nil
    var defaultAudioBitrate: Int? = nil
    var embedSubtitles: Bool? = nil
    var saveSubtitleFile: Bool? = nil
    var subtitleLanguage: String? = nil
    var customSubtitleLanguage: String? = nil
    var autoSubtitles: Bool? = nil
    var filenameTemplate: String? = nil
    var filenameCustom: String? = nil
    var maxConcurrent: Int? = nil
    var updateChannel: String? = nil
    var autoUpdateEngine: Bool? = nil
    var useCookieFile: Bool? = nil
    var cookieBrowser: String? = nil
    var clearCookieBrowser: Bool? = nil
}

struct CookieUploadDTO: Codable, Sendable {
    let content: String
}

extension DownloadJob.State {
    var apiValue: String {
        switch self {
        case .queued:      return "queued"
        case .downloading: return "downloading"
        case .paused:      return "paused"
        case .merging:     return "merging"
        case .completed:   return "completed"
        case .failed:      return "failed"
        case .cancelled:   return "cancelled"
        }
    }
}
