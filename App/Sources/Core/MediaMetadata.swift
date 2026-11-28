// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import Foundation

/// Media metadata, extracted WITHOUT downloading via
/// `yt-dlp --dump-single-json --skip-download`. Used for preview (before
/// download) on native UI and web.
struct MediaMetadata: Codable, Sendable, Equatable {
    var title: String
    var channel: String?
    /// Duration in seconds.
    var duration: Double?
    /// Absolute URL of the video thumbnail (loaded by the client).
    var thumbnailURL: String?
    /// Channel page, when known (`https://youtube.com/@handle`).
    var channelURL: String?
    /// Channel profile photo, resolved separately (see `ChannelAvatars`).
    var channelAvatarURL: String?

    /// Estimated size of final file by video height (key 0 = "Max"),
    /// including audio track. Computed once from the format list.
    var videoBytes: [Int: Int64]?
    /// Size of the best audio track alone.
    var audioBytes: Int64?

    /// Chapters set by the channel, in order. Empty when there are none.
    var chapters: [Chapter] = []
    /// Grids of small images at fixed intervals, drawn under the trim bar.
    var storyboard: Storyboard?
    /// A stream that is live right now: it cannot be trimmed (sections of a
    /// live stream need `--live-from-start`, a separate project).
    var isLive = false
    /// The language the video was made in, as yt-dlp names it (`en`, `fr`…).
    /// Unknown for some videos and sites.
    var language: String?
    /// Scheduled premiere / upcoming livestream not started yet.
    var isUpcoming: Bool = false
    /// At least one video stream uses HDR (HLG, PQ/HDR10, Dolby Vision).
    var hasHDR: Bool = false
    /// At least one video stream has > 35 fps (e.g. 50 / 60 fps).
    var hasHighFPS: Bool = false
    /// Highest rounded fps when `hasHighFPS` is true.
    var maxFPS: Int? = nil
    /// Distinct heights offered by the formats list (sorted ascending).
    var availableHeights: [Int] = []
    /// Distinct audio track languages when > 1 track exists.
    var audioLanguages: [String] = []
    /// Whether SponsorBlock community segments may exist (YouTube extractor).
    var hasSponsorBlock: Bool = false
    /// Count of SponsorBlock segments returned by SponsorBlock API (when fetched).
    var sponsorSegmentsCount: Int = 0
    /// Lowercased yt-dlp extractor key (e.g. `"youtube"`, `"vimeo"`).
    var extractor: String? = nil

    struct Chapter: Codable, Sendable, Equatable, Hashable {
        var title: String
        var start: Double
        var end: Double
        var range: ClipRange { ClipRange(start: start, end: end) }
    }

    /// Decode yt-dlp's `--dump-single-json` output keeping only useful fields.
    /// The full payload is huge: ignore everything else.
    static func decode(from data: Data) -> MediaMetadata? {
        struct RawFormat: Decodable {
            let height: Int?
            let vcodec: String?
            let acodec: String?
            let abr: Double?
            let filesize: Int64?
            let filesize_approx: Int64?
            let format_id: String?
            let width: Int?
            let rows: Int?
            let columns: Int?
            let fps: Double?
            let dynamic_range: String?
            let language: String?
            let fragments: [RawFragment]?

            var bytes: Int64? { filesize ?? filesize_approx }
            var isVideoOnly: Bool { (acodec ?? "none") == "none" && (vcodec ?? "none") != "none" }
            var isAudioOnly: Bool { (vcodec ?? "none") == "none" && (acodec ?? "none") != "none" }
            var isVideoBearing: Bool {
                (vcodec ?? "none") != "none" && !(format_id?.hasPrefix("sb") ?? false)
            }
            var isH264: Bool { (vcodec ?? "").hasPrefix("avc1") }
            var isHDR: Bool {
                guard let dr = dynamic_range?
                    .trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                      !dr.isEmpty else { return false }
                return dr != "SDR"
            }
        }
        struct RawFragment: Decodable {
            let url: String?
        }
        struct RawChapter: Decodable {
            let title: String?
            let start_time: Double?
            let end_time: Double?
        }
        struct RawEntry: Decodable {
            let duration: Double?
            let thumbnail: String?
            let formats: [RawFormat]?
        }
        struct Raw: Decodable {
            let chapters: [RawChapter]?
            let live_status: String?
            let is_live: Bool?
            let title: String?
            let uploader: String?
            let channel: String?
            let duration: Double?
            let thumbnail: String?
            let formats: [RawFormat]?
            let entries: [RawEntry]?
            let language: String?
            let extractor: String?
            let extractor_key: String?
            let webpage_url: String?
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { return nil }
        let title = raw.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let title, !title.isEmpty else { return nil }

        var metadata = MediaMetadata(
            title: title,
            channel: raw.channel ?? raw.uploader,
            duration: raw.duration ?? raw.entries?.first?.duration,
            thumbnailURL: raw.thumbnail ?? raw.entries?.first?.thumbnail
        )

        metadata.isLive = raw.is_live == true || raw.live_status == "is_live"
        metadata.isUpcoming = raw.live_status == "is_upcoming"
        metadata.extractor = (raw.extractor ?? raw.extractor_key)?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isYT = (metadata.extractor?.hasPrefix("youtube") == true)
            || (raw.webpage_url.map(YouTubeLink.isValid) == true)
        metadata.hasSponsorBlock = isYT
        // The top-level field is the one of the formats yt-dlp would pick,
        // joined with "+" when the picture and the sound both name one.
        let language = raw.language?.split(separator: "+").first
            .map { $0.trimmingCharacters(in: .whitespaces) }
        metadata.language = language?.isEmpty == false ? language : nil
        metadata.chapters = (raw.chapters ?? []).enumerated().compactMap { index, chapter in
            guard let start = chapter.start_time, let end = chapter.end_time, end > start
            else { return nil }
            let title = chapter.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Chapter(title: (title?.isEmpty == false ? title! : "Chapter \(index + 1)"),
                           start: start, end: end)
        }

        if let formats = raw.formats ?? raw.entries?.first?.formats {
            metadata.storyboard = Storyboard.pick(from: formats.compactMap { f in
                guard f.format_id?.hasPrefix("sb") == true,
                      // Zero sizes would divide by zero when cutting tiles.
                      let width = f.width, width > 0, let height = f.height, height > 0,
                      let rows = f.rows, rows > 0, let columns = f.columns, columns > 0,
                      let fps = f.fps, fps > 0
                else { return nil }
                let sheets = (f.fragments ?? []).compactMap(\.url)
                guard !sheets.isEmpty else { return nil }
                return Storyboard(tileWidth: width, tileHeight: height, rows: rows,
                                  columns: columns, secondsPerTile: 1 / fps, sheets: sheets)
            })

            let videoFormats = formats.filter { $0.isVideoBearing }
            metadata.hasHDR = videoFormats.contains { $0.isHDR }
            let maxFPSValue = videoFormats.compactMap(\.fps).max() ?? 0
            metadata.hasHighFPS = maxFPSValue > 35
            metadata.maxFPS = maxFPSValue > 35 ? Int(maxFPSValue.rounded()) : nil
            metadata.availableHeights = Array(Set(videoFormats.compactMap(\.height).filter { $0 > 0 })).sorted()

            var seenLangs: [String] = []
            for f in formats where f.isAudioOnly {
                if let lang = f.language?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !lang.isEmpty, lang != "und", !seenLangs.contains(lang) {
                    seenLangs.append(lang)
                }
            }
            metadata.audioLanguages = seenLangs.count > 1 ? seenLangs : []

            let audio = formats.filter { $0.isAudioOnly && $0.bytes != nil }
            // The track picked for download is the best available: estimate
            // with the same.
            let bestAudio = audio.max { ($0.abr ?? 0) < ($1.abr ?? 0) }
            metadata.audioBytes = bestAudio?.bytes

            let dashVideo = formats.filter { $0.isVideoOnly && $0.height != nil && $0.bytes != nil }
            let muxedOnly = dashVideo.isEmpty
            let video = muxedOnly
                ? videoFormats.filter { $0.height != nil && $0.bytes != nil }
                : dashVideo
            var sizes: [Int: Int64] = [:]
            for target in VideoQuality.allCases {
                let candidates = target == .max
                    ? video
                    : video.filter { $0.height! <= target.rawValue }
                guard let best = candidates.max(by: { a, b in
                    if a.height! != b.height! { return a.height! < b.height! }
                    if target.rawValue > 0 && target.rawValue <= 1080 {
                        return (a.isH264 ? 0 : 1) > (b.isH264 ? 0 : 1)
                    }
                    return (a.bytes ?? 0) < (b.bytes ?? 0)
                }) else { continue }
                let audioAdd = best.isVideoOnly ? (bestAudio?.bytes ?? 0) : 0
                sizes[target.rawValue] = (best.bytes ?? 0) + audioAdd
            }
            metadata.videoBytes = sizes.isEmpty ? nil : sizes
        }

        return metadata
    }

    /// Expected size of the produced file for a given format, `nil` if formats
    /// have not been read yet. This is an ESTIMATE: yt-dlp itself knows only
    /// approximately the size of fragmented streams.
    func estimatedBytes(for format: DownloadFormat) -> Int64? {
        switch format.kind {
        case .video:
            return videoBytes?[format.videoQuality.rawValue]
        case .audio:
            switch format.audioFormat {
            case .m4a, .opus:
                // Both YouTube tracks have about the same bitrate.
                return audioBytes
            case .wav:
                // 48 kHz, 16-bit, stereo: 1,536 kbit/s whatever the source.
                guard let duration, duration > 0 else { return nil }
                return Int64(duration * 1_536_000 / 8)
            case .flac:
                // Lossless compression of that: about 60 % of the WAV.
                guard let duration, duration > 0 else { return nil }
                return Int64(duration * 1_536_000 / 8 * 0.6)
            case .mp3:
                // MP3 is re-encoded at constant bitrate: its size is deduced
                // from duration, not from the source's.
                guard let duration, duration > 0 else { return nil }
                return Int64(duration * Double(format.audioBitrate.rawValue) * 1000 / 8)
            }
        }
    }

    /// Expected size of a clip. A share of the whole file for audio, which is
    /// copied; for video, the picture is re-encoded at a known bitrate, so
    /// the size follows that bitrate rather than the source's.
    func estimatedBytes(for format: DownloadFormat, range: ClipRange) -> Int64? {
        let length = range.length
        guard length > 0 else { return nil }
        switch format.kind {
        case .video:
            let videoRate = Double(DownloadEngine.clipVideoKilobits(
                for: format.videoQuality, container: format.forClip().videoContainer))
                * 1_000 / 8
            var audioRate = 128_000.0 / 8
            if let audioBytes, let duration, duration > 0 {
                audioRate = Double(audioBytes) / duration
            }
            return Int64((videoRate + audioRate) * length)
        case .audio:
            guard let whole = estimatedBytes(for: format), let duration, duration > 0
            else { return nil }
            return Int64(Double(whole) * min(1, length / duration))
        }
    }

    /// Title and channel from YouTube's public oEmbed endpoint.
    ///
    /// `yt-dlp --dump-single-json` launches a Python interpreter and extracts
    /// the whole page: several seconds, during which the input shows neither
    /// title nor channel. oEmbed replies in a JSON request of hundreds of
    /// milliseconds. We use it to populate the display right away, yt-dlp
    /// completing later (duration, formats).
    ///
    /// No consequence on failure: it is a shortcut, not a source.
    static func oEmbed(for url: String) async -> MediaMetadata? {
        guard YouTubeLink.isValid(url),
              var components = URLComponents(string: "https://www.youtube.com/oembed")
        else { return nil }
        components.queryItems = [
            URLQueryItem(name: "url", value: url),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let endpoint = components.url else { return nil }

        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 5
        request.setValue("\(AppConfig.shortName)/\(AppConfig.version)",
                         forHTTPHeaderField: "User-Agent")

        struct Payload: Decodable {
            let title: String?
            let author_name: String?
            let author_url: String?
            let thumbnail_url: String?
        }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              let title = payload.title?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty
        else { return nil }

        return MediaMetadata(
            title: title,
            channel: payload.author_name,
            duration: nil,
            thumbnailURL: payload.thumbnail_url,
            channelURL: payload.author_url
        )
    }

    /// Cache key of a channel: the `@handle` or `UC…` identifier extracted
    /// from the channel URL. Stable, unlike the displayed name.
    var channelKey: String? {
        guard let channelURL, let url = URL(string: channelURL) else { return nil }
        let last = url.lastPathComponent
        return last.isEmpty ? nil : last
    }

    private struct SponsorSegment: Decodable {
        let UUID: String?
    }

    /// Queries SponsorBlock public API for skip segments count on a YouTube video.
    static func fetchSponsorBlockCount(videoID: String) async -> Int {
        guard !videoID.isEmpty,
              let url = URL(string: "https://sponsor.ajay.app/api/skipSegments?videoID=\(videoID)&categories=%5B%22sponsor%22,%22selfpromo%22,%22interaction%22,%22intro%22,%22outro%22,%22preview%22,%22music_offtopic%22%5D")
        else { return 0 }
        var request = URLRequest(url: url)
        request.timeoutInterval = 2.0
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let segments = try? JSONDecoder().decode([SponsorSegment].self, from: data)
        else { return 0 }
        return segments.count
    }
}

/// YouTube's storyboard: sheets of small images taken at a fixed interval,
/// listed by yt-dlp as `sb0`…`sb3` formats in the metadata already fetched.
/// Enough to draw a strip of thumbnails under the trim bar, with no player.
struct Storyboard: Codable, Sendable, Equatable {
    var tileWidth: Int
    var tileHeight: Int
    var rows: Int
    var columns: Int
    var secondsPerTile: Double
    /// Image URLs, one per sheet of `rows × columns` tiles.
    var sheets: [String]

    var tilesPerSheet: Int { max(1, rows * columns) }

    /// Where the image for a given time is: which sheet, and the tile's
    /// top-left corner in pixels within it.
    func tile(at seconds: Double) -> (sheet: Int, x: Int, y: Int)? {
        guard secondsPerTile > 0, !sheets.isEmpty else { return nil }
        let index = max(0, Int(seconds / secondsPerTile))
        let sheet = min(index / tilesPerSheet, sheets.count - 1)
        // Past the last tile (the end of the video): the last one there is.
        let within = sheet == index / tilesPerSheet ? index % tilesPerSheet : tilesPerSheet - 1
        return (sheet, (within % columns) * tileWidth, (within / columns) * tileHeight)
    }

    /// The level that draws best at the trim bar's size: tiles about 80 px
    /// wide (`sb2` on YouTube), larger only if that is all there is.
    static func pick(from candidates: [Storyboard]) -> Storyboard? {
        candidates.min { a, b in
            abs(a.tileWidth - 80) < abs(b.tileWidth - 80)
        }
    }
}
