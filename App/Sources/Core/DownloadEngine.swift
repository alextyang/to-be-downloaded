// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import Foundation
import Darwin

/// Events emitted during a download.
enum DownloadEvent: Sendable {
    case progress(DownloadProgress)
    /// yt-dlp finished downloading and is starting ffmpeg post-processing
    /// (video+audio merge, MP3 extraction, container fixup).
    case postProcessing
    /// Seconds of a clip written so far. With a range, yt-dlp hands the
    /// download to FFmpeg and its own progress stays silent: FFmpeg's
    /// `time=` is the only measure there is.
    case clipProgress(seconds: Double)
    case completed(fileURL: URL?)
    case failed(message: String)
}

/// Runs yt-dlp as a subprocess (arguments as array, NEVER shell) and
/// streams parsed progress from `--progress-template`.
final class DownloadEngine: @unchecked Sendable {

    struct Config {
        let ytDlp: URL
        /// Folder containing ffmpeg + ffprobe (passed to --ffmpeg-location).
        let ffmpegDirectory: URL
        let outputDirectory: URL
        /// Combined CA bundle (Mozilla + system keychain) honored by curl_cffi
        /// via CURL_CA_BUNDLE. Fixes "certificate verify failed" even
        /// behind TLS interceptors (parental controls, antivirus, proxy).
        let trustBundle: URL?
        /// Complete `-o` pattern, extension included.
        var outputPattern: String = "%(title)s.%(ext)s"
        /// Subtitle language to embed or save.
        var subtitleLanguage: SubtitleLanguage = .en
        /// Accept YouTube's machine transcription when the channel wrote no
        /// subtitles of its own.
        var autoSubtitles: Bool = true
        /// The language the video was made in, when its metadata says so.
        /// Set per download (see `start`), read by `.original`.
        var originalLanguage: String?
        /// Passed to EVERY yt-dlp call (metadata, playlist, download): the
        /// JavaScript runtimes and the cache folder. Without them on the
        /// metadata call, the preview and the download would see different
        /// formats.
        var commonArguments: [String] = []
        /// Comma-separated custom `--sub-langs` override when non-empty.
        var customSubtitleLanguage: String = ""
        /// Tier-1 invisible metadata defaults (enabled at runtime in DownloadManager).
        var embedMetadata: Bool = false
        var embedChapters: Bool = false
        var embedThumbnail: Bool = false
        var concurrentFragments: Int = 1

        /// Codes handed to `--sub-langs`, in preference order.
        var subtitleLanguages: [String] {
            let custom = customSubtitleLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
            if !custom.isEmpty {
                let codes = custom.split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                if !codes.isEmpty { return codes }
            }
            return subtitleLanguage.resolvedCodes(originalLanguage: originalLanguage,
                                                  autoCaptions: autoSubtitles)
        }
    }

    /// A download in progress; allows pause, resume, and cancellation.
    final class Running: @unchecked Sendable {
        private let process: Process
        let events: AsyncStream<DownloadEvent>

        init(process: Process, events: AsyncStream<DownloadEvent>) {
            self.process = process
            self.events = events
        }

        /// Suspends yt-dlp (SIGSTOP). The `.part` file stays in place and
        /// resume restarts from the current byte; if the server closed the
        /// connection in the meantime, yt-dlp resumes the transfer on its own
        /// (`--continue` is active by default).
        ///
        /// The FFmpeg yt-dlp started is stopped too: for a clip, FFmpeg is
        /// the one downloading, and stopping only its parent left it running.
        /// FFmpeg cannot pick up a connection the server dropped, so a paused
        /// clip is restarted on resume (see `DownloadManager.resume`).
        @discardableResult
        func pause() -> Bool {
            guard process.isRunning else { return false }
            Self.signalDescendants(of: process.processIdentifier, SIGSTOP)
            return process.suspend()
        }

        @discardableResult
        func resume() -> Bool {
            guard process.isRunning else { return false }
            let resumed = process.resume()
            Self.signalDescendants(of: process.processIdentifier, SIGCONT)
            return resumed
        }

        func cancel() {
            guard process.isRunning else { return }
            // A suspended process won't handle SIGTERM: wake it up
            // first, or it will stay alive indefinitely.
            Self.signalDescendants(of: process.processIdentifier, SIGCONT)
            process.resume()
            // Children first: once yt-dlp is gone, its FFmpeg would be
            // orphaned and keep writing a file nobody wants.
            Self.signalDescendants(of: process.processIdentifier, SIGTERM)
            process.terminate()
        }

        /// Sends a signal to every process below `pid` (FFmpeg, ffprobe).
        static func signalDescendants(of pid: pid_t, _ signal: Int32) {
            for child in children(of: pid) {
                signalDescendants(of: child, signal)
                kill(child, signal)
            }
        }

        private static func children(of pid: pid_t) -> [pid_t] {
            // A fixed buffer: asked with a nil buffer, this call answers with
            // a number unrelated to the children (checked on macOS 27). The
            // result is the number of pids written. yt-dlp has one or two.
            var pids = [pid_t](repeating: 0, count: 64)
            let filled = pids.withUnsafeMutableBytes { buffer in
                proc_listchildpids(pid, buffer.baseAddress, Int32(buffer.count))
            }
            guard filled > 0 else { return [] }
            return Array(pids.prefix(Int(filled))).filter { $0 > 0 }
        }
    }

    let config: Config

    init(config: Config) {
        self.config = config
    }

    /// Starts a download and returns a handle streaming events.
    ///
    /// `jobID` determines the work folder, which SURVIVES app closure:
    /// this allows an interrupted download to resume from the byte where it
    /// stopped on next launch, rather than from zero. It's only deleted on
    /// success or explicit cancellation.
    ///
    /// `originalLanguage`: the video's own language, from its metadata, for
    /// the "Original language" subtitle choice. `nil` when not known yet.
    static func replacingCookieArguments(in args: [String], with source: CookieSource) -> [String] {
        var cleaned: [String] = []
        var i = 0
        while i < args.count {
            if args[i] == "--cookies" || args[i] == "--cookies-from-browser" {
                i += 2
                continue
            }
            cleaned.append(args[i])
            i += 1
        }
        return cleaned + source.arguments
    }

    func start(url: String, format: DownloadFormat, range: ClipRange? = nil,
               originalLanguage: String? = nil, cookieSource: CookieSource? = nil,
               jobID: UUID) throws -> Running {
        try FileManager.default.createDirectory(
            at: config.outputDirectory, withIntermediateDirectories: true)

        // yt-dlp writes the final path (after post-processing) to this file.
        let resultFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-\(UUID().uuidString).path")

        let workDir = Self.partialDirectory(for: jobID)
        try? FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

        var jobConfig = config
        jobConfig.originalLanguage = originalLanguage
        if let cookieSource {
            jobConfig.commonArguments = Self.replacingCookieArguments(
                in: config.commonArguments, with: cookieSource)
        }

        let process = Process()
        process.executableURL = config.ytDlp
        process.arguments = Self.downloadArguments(
            url: url, format: format, range: range, config: jobConfig,
            resultFile: resultFile, workDir: workDir)

        process.environment = trustEnvironment()
        let usesBrowserCookies = jobConfig.commonArguments.contains("--cookies-from-browser")

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let (stream, continuation) = AsyncStream<DownloadEvent>.makeStream()

        let outAcc = LineAccumulator()
        let errAcc = LineAccumulator()

        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            for line in outAcc.append(data) {
                Self.handleLine(line, continuation: continuation)
            }
        }
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            for line in errAcc.append(data) {
                Self.handleLine(line, continuation: continuation)
            }
        }

        process.terminationHandler = { proc in
            let code = proc.terminationStatus
            if code == 0 {
                let path = (try? String(contentsOf: resultFile, encoding: .utf8))?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let fileURL = (path?.isEmpty == false) ? URL(fileURLWithPath: path!) : nil
                continuation.yield(.completed(fileURL: fileURL))
                // Success: partial files are no longer needed.
                try? FileManager.default.removeItem(at: workDir)
            } else {
                // Failure or app closure: we KEEP the `.part`, else resume would
                // restart from zero. Cleanup happens on next launch for folders
                // no job depends on anymore.
                continuation.yield(.failed(message: Self.cleanError(
                    errAcc.recentTail, code: code, usesBrowserCookies: usesBrowserCookies)))
            }
            try? FileManager.default.removeItem(at: resultFile)
            continuation.finish()
        }

        do {
            try process.run()
        } catch {
            continuation.yield(.failed(message: "Lancement impossible : \(error.localizedDescription)"))
            continuation.finish()
        }

        return Running(process: process, events: stream)
    }

    // MARK: - Partial files

    /// Job work folder. Under Application Support, not in `/tmp`: macOS
    /// cleans it up on its own, and a download of several hours would
    /// lose its fragments there.
    static func partialDirectory(for jobID: UUID) -> URL {
        let base = AppConfig.portablePartialsDirectory
            ?? AppConfig.supportDirectory.appendingPathComponent("partials", isDirectory: true)
        return base.appendingPathComponent(jobID.uuidString, isDirectory: true)
    }

    /// Removes partial folders no job depends on anymore.
    static func prunePartials(keeping ids: Set<UUID>) {
        let root = partialDirectory(for: UUID()).deletingLastPathComponent()
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil) else { return }
        for entry in entries {
            guard let id = UUID(uuidString: entry.lastPathComponent), ids.contains(id) else {
                try? FileManager.default.removeItem(at: entry)
                continue
            }
        }
    }

    // MARK: - Metadata (preview, no download)

    /// Extracts title/channel/duration/thumbnail without downloading.
    /// Uses `--dump-single-json --skip-download` via the same
    /// curl_cffi backend (`--impersonate chrome`) as the download.
    func fetchMetadata(url: String) async -> MediaMetadata? {
        await fetchMetadataWithFallback(url: url, sources: [])?.metadata
    }

    func fetchMetadataWithFallback(
        url: String, sources: [CookieSource]
    ) async -> (metadata: MediaMetadata, source: CookieSource?)? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let attempts: [CookieSource?] = sources.isEmpty ? [nil] : sources.map { Optional($0) }
        for source in attempts {
            let common = source.map { Self.replacingCookieArguments(in: config.commonArguments, with: $0) }
                ?? config.commonArguments
            let args = common + [
                "--impersonate", "chrome",
                "--no-playlist",
                "--skip-download",
                "--no-warnings",
                "--dump-single-json",
                "--", trimmed,
            ]
            guard let result = try? await ProcessRunner.run(
                executable: config.ytDlp, arguments: args, environment: trustEnvironment()
            ) else { continue }
            if result.exitCode == 0,
               let decoded = MediaMetadata.decode(from: Data(result.stdout.utf8)) {
                return (decoded, source)
            }
            if !result.stderr.isEmpty && !CookieBrowser.shouldFallback(forError: result.stderr) {
                return nil
            }
        }
        return nil
    }

    /// Lists videos from a playlist, without extracting any of them.
    func fetchPlaylist(url: String) async -> Playlist? {
        await fetchPlaylistWithFallback(url: url, sources: [])?.playlist
    }

    func fetchPlaylistWithFallback(
        url: String, sources: [CookieSource]
    ) async -> (playlist: Playlist, source: CookieSource?)? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let attempts: [CookieSource?] = sources.isEmpty ? [nil] : sources.map { Optional($0) }
        for source in attempts {
            let common = source.map { Self.replacingCookieArguments(in: config.commonArguments, with: $0) }
                ?? config.commonArguments
            let args = common + [
                "--impersonate", "chrome",
                "--flat-playlist",
                "--skip-download",
                "--no-warnings",
                "--dump-single-json",
                "--", trimmed,
            ]
            guard let result = try? await ProcessRunner.run(
                executable: config.ytDlp, arguments: args, environment: trustEnvironment()
            ) else { continue }
            if result.exitCode == 0,
               let decoded = Playlist.decode(from: Data(result.stdout.utf8)) {
                return (decoded, source)
            }
            if !result.stderr.isEmpty && !CookieBrowser.shouldFallback(forError: result.stderr) {
                return nil
            }
        }
        return nil
    }

    /// Inherited environment + combined CA bundle for SSL validation behind
    /// a local TLS interceptor (parental controls, antivirus, proxy).
    private func trustEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        if let ca = config.trustBundle {
            env["CURL_CA_BUNDLE"] = ca.path      // curl_cffi backend (used via --impersonate)
            env["SSL_CERT_FILE"] = ca.path       // Python/urllib (fallback)
            env["REQUESTS_CA_BUNDLE"] = ca.path  // requests backend (fallback)
        }
        return env
    }

    // MARK: - Argument building (no shell concatenation)

    /// Every argument of a download, in order. Static and free of side
    /// effects so that tests can read exactly what yt-dlp would receive.
    static func downloadArguments(url: String, format: DownloadFormat, range: ClipRange?,
                                  config: Config, resultFile: URL, workDir: URL) -> [String] {
        let pattern = range.map {
            FilenameTemplate.inserting(suffix: $0.filenameSuffix, into: config.outputPattern)
        } ?? config.outputPattern

        var args: [String] = config.commonArguments + [
            "--ffmpeg-location", config.ffmpegDirectory.path,
            // Routes requests via curl_cffi: only backend that honors
            // CURL_CA_BUNDLE (essential behind a TLS interceptor).
            // Bonus: reduces YouTube's anti-bot detection.
            "--impersonate", "chrome",
            "--newline",
            "--no-colors",
            "--no-playlist",
            // No `--restrict-filenames`: it replaced spaces with underscores
            // and truncated accents, resulting in unreadable names. Without it,
            // yt-dlp replaces only what the system actually forbids.
            "--progress",       // forces progress even if --print activates --quiet
            "--no-simulate",    // --print-to-file would otherwise imply a simulation
            "--progress-template", Self.progressTemplate,
            "--print-to-file", "after_move:filepath", resultFile.path,
            // Partial files in the work folder, final file in ~/Downloads.
            "-P", "home:\(config.outputDirectory.path)",
            "-P", "temp:\(workDir.path)",
            "-o", pattern,
        ]

        if config.concurrentFragments > 1 {
            args += ["--concurrent-fragments", "\(config.concurrentFragments)"]
        }
        if config.embedMetadata {
            args += ["--embed-metadata"]
        }
        if config.embedChapters {
            args += ["--embed-chapters"]
        }
        if config.embedThumbnail && range == nil
            && (format.kind == .audio || format.videoContainer == .mp4 || format.videoContainer == .mkv) {
            args += ["--embed-thumbnail", "--convert-thumbnails", "jpg"]
        }
        if format.sponsorBlock {
            let cats = format.kind == .audio
                ? "sponsor,selfpromo,music_offtopic"
                : "sponsor,selfpromo,interaction"
            args += ["--sponsorblock-remove", cats]
        }
        if format.splitChapters && range == nil {
            args += ["--split-chapters", "-o",
                     "chapter:%(title)s (Chapters)/%(section_number)02d - %(section_title)s.%(ext)s"]
        }
        if format.liveFromStart && range == nil {
            args += ["--live-from-start"]
        }
        if format.waitForVideo && range == nil {
            args += ["--wait-for-video", "60"]
        }

        if let range {
            // Only the range is fetched: FFmpeg asks YouTube for those bytes
            // (plus the way back to the previous keyframe), never the file.
            args += ["--download-sections", range.sectionArgument]
        }

        // A clip is re-encoded to H.264: written as MP4 when WebM was asked.
        let format = range == nil ? format : format.forClip()

        switch format.kind {
        case .video:
            let container = format.videoContainer
            args += videoSelector(quality: format.videoQuality, container: container,
                                  trimmed: range != nil,
                                  preferHDR: format.preferHDR,
                                  preferHighFPS: format.preferHighFPS,
                                  codecPolicy: format.codecPolicy,
                                  audioLanguage: format.audioLanguage)
            // A remux, never a re-encode: the streams change box, not codec.
            args += ["--merge-output-format", container.rawValue]
            if format.audioLanguage == "all" && (container == .mkv || container == .mp4) {
                args += ["--audio-multistreams"]
            }

            if range != nil {
                args += ["--downloader-args", "ffmpeg_o:" + clipEncoderArguments(
                    quality: format.videoQuality, container: container).joined(separator: " ")]
            }

            // Not on a clip: yt-dlp would embed the subtitles of the whole
            // video, with times that no longer match the cut. Same for the
            // `.srt` file.
            let writesFile = format.subtitleFile && range == nil
            // WebM holds WebVTT only, and the `.srt` conversion happens
            // before the embedding: with the file asked for too, yt-dlp
            // would skip the track with a warning. The file is the one asked
            // for explicitly, so it wins, and nothing is half-done.
            let embeds = format.subtitles && range == nil && container.embedsSubtitles
                && !(writesFile && container == .webm)
            if embeds {
                // Embedded as a track: a track you activate in the player is
                // more useful than an extra file in the folder, which is a
                // separate choice (`subtitleFile`). yt-dlp picks the codec
                // the container takes: `mov_text` in MP4, WebVTT in WebM, and
                // SubRip in MKV once converted below (players read SRT more
                // widely than VTT).
                args += ["--embed-subs"]
            }
            if embeds || writesFile {
                args += ["--write-subs"]
                if writesFile || container == .mkv { args += ["--convert-subs", "srt"] }
                args += subtitleSelection(config: config)
                // Otherwise yt-dlp leaves `.vtt` files on disk too. Not when
                // the file is asked for: the `.srt` must stay next to the video.
                if !writesFile { args += ["--compat-options", "no-keep-subs"] }
            }

        case .audio:
            // On a clip, never the muxed fallback `b`: FFmpeg's ranged request
            // on a muxed stream is refused by YouTube (HTTP 403).
            let rawLang = format.audioLanguage?.trimmingCharacters(in: .whitespacesAndNewlines)
            let langPref = (rawLang?.isEmpty == false && rawLang != "all") ? rawLang : nil
            func audioSelector(_ base: String) -> String {
                guard let langPref else { return base }
                return "ba[language^=\(langPref)]/\(base)"
            }
            switch format.audioFormat {
            case .mp3:
                args += [
                    "-f", audioSelector(range == nil ? "ba/b" : "ba[ext=m4a]/ba"),
                    "-x",
                    "--audio-format", "mp3",
                    "--audio-quality", "\(format.audioBitrate.rawValue)K",
                ]
            case .m4a:
                args += [
                    "-f", audioSelector(range == nil ? "ba[ext=m4a]/ba/b" : "ba[ext=m4a]/ba"),
                    "-x",
                    "--audio-format", "m4a",
                ]
            case .opus:
                args += [
                    "-f", audioSelector(range == nil ? "ba[acodec=opus]/ba/b" : "ba[ext=m4a]/ba"),
                    "-x",
                    "--audio-format", "opus",
                ]
            case .flac, .wav:
                args += [
                    "-f", audioSelector(range == nil ? "ba/b" : "ba[ext=m4a]/ba"),
                    "-x",
                    "--audio-format", format.audioFormat.rawValue,
                ]
            }

            // Audio has no track to embed subtitles in, but the file works:
            // yt-dlp writes it next to the audio, with the same base name.
            // Not on a clip, for the same reason as a video's.
            if format.subtitleFile, range == nil {
                args += ["--write-subs", "--convert-subs", "srt"]
                args += subtitleSelection(config: config)
            }
        }

        // `--` then the URL last: protects against URLs starting with '-'.
        args += ["--", url]
        return args
    }

    /// Which subtitles to fetch, embedded or saved as a file.
    private static func subtitleSelection(config: Config) -> [String] {
        // Machine transcription, only if asked for. yt-dlp prefers a
        // channel's own subtitles when both exist, so this is strictly
        // a fallback — and one worth being able to refuse, since
        // YouTube's auto captions are punctuation-free and often wrong.
        (config.autoSubtitles ? ["--write-auto-subs"] : [])
            + ["--sub-langs", config.subtitleLanguages.joined(separator: ",")]
    }

    /// `-f` and `-S` for a video.
    ///
    /// Preference order: first the requested resolution, THEN the H.264/AAC
    /// codec. Without this codec preference, YouTube readily serves AV1,
    /// which QuickTime cannot decode on most Macs: the file arrives complete
    /// and refuses to open. In H.264 it plays everywhere, including Preview
    /// and on iPhone. Beyond 1080p, YouTube no longer offers H.264: we fall
    /// back to VP9/AV1, which require a player like IINA or VLC.
    ///
    /// `trimmed`: separate video and audio streams only (DASH). The muxed
    /// fallbacks (`b…`) can pick format 18, on which FFmpeg's ranged request
    /// gets HTTP 403.
    static func videoSelector(quality: VideoQuality, container: VideoContainer = .mp4,
                              trimmed: Bool) -> [String] {
        videoSelector(quality: quality, container: container, trimmed: trimmed,
                      preferHDR: false, preferHighFPS: nil,
                      codecPolicy: .compatible, audioLanguage: nil)
    }

    static func videoSelector(
        quality: VideoQuality,
        container: VideoContainer = .mp4,
        trimmed: Bool,
        preferHDR: Bool,
        preferHighFPS: Bool?,
        codecPolicy: VideoCodecPolicy,
        audioLanguage: String?
    ) -> [String] {
        let lang = audioLanguage?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveLang = (lang?.isEmpty == false && lang != "all") ? lang : nil
        let isLegacyDefault = !preferHDR
            && preferHighFPS == nil
            && codecPolicy == .compatible
            && effectiveLang == nil
            && (quality == .max || quality.rawValue <= 1080)

        if isLegacyDefault {
            switch container {
            case .mov:
                let h = quality == .max ? 1080 : quality.rawValue
                var choices = [
                    "bv*[vcodec^=avc1][height<=\(h)]+ba[acodec^=mp4a]",
                    "bv*[vcodec^=avc1]+ba[acodec^=mp4a]",
                ]
                if !trimmed { choices.append("b[vcodec^=avc1]") }
                return ["-f", choices.joined(separator: "/"), "-S", "res:\(h)"]
            case .webm:
                var choices: [String] = []
                if quality != .max {
                    choices.append("bv*[ext=webm][height<=\(quality.rawValue)]+ba[ext=webm]")
                }
                choices.append("bv*[ext=webm]+ba[ext=webm]")
                let sort = quality == .max ? "res" : "res:\(quality.rawValue)"
                return ["-f", choices.joined(separator: "/"), "-S", sort]
            case .mp4, .mkv:
                break
            }

            if quality == .max {
                return trimmed
                    ? ["-f", "bv*[height<=2160]+ba/bv*+ba",
                       "-S", "res:2160,vcodec:h264,acodec:aac,ext:mp4:m4a"]
                    : ["-f", "bv*+ba/b", "-S", "res,vcodec:h264,acodec:aac,ext:mp4:m4a"]
            }
            let h = quality.rawValue
            var choices = [
                "bv*[vcodec^=avc1][height<=\(h)]+ba[acodec^=mp4a]",
                "bv*[height<=\(h)]+ba",
            ]
            choices += trimmed ? ["bv*+ba"] : ["b[height<=\(h)]", "bv*+ba/b"]
            return ["-f", choices.joined(separator: "/"), "-S", "res:\(h),ext:mp4:m4a"]
        }

        let fpsFilter = (preferHighFPS == false) ? "[fps<=35]" : ""
        let audLangFilter = effectiveLang.map { "[language^=\($0)]" } ?? ""
        let maxHeight: Int? = {
            if quality == .max { return trimmed ? 2160 : nil }
            if container == .mov { return min(quality.rawValue, 1080) }
            return quality.rawValue
        }()
        let heightFilter = maxHeight.map { "[height<=\($0)]" } ?? ""

        var sortTokens: [String] = [maxHeight.map { "res:\($0)" } ?? "res"]
        if preferHDR { sortTokens.append("hdr") }
        if preferHighFPS == true { sortTokens.append("fps") }

        var choices: [String] = []
        switch container {
        case .mov:
            let aud = "ba[acodec^=mp4a]\(audLangFilter)"
            choices.append("bv*[vcodec^=avc1]\(heightFilter)\(fpsFilter)+\(aud)")
            if !audLangFilter.isEmpty {
                choices.append("bv*[vcodec^=avc1]\(heightFilter)\(fpsFilter)+ba[acodec^=mp4a]")
            }
            choices.append("bv*[vcodec^=avc1]+ba[acodec^=mp4a]")
            if !trimmed { choices.append("b[vcodec^=avc1]") }
            return ["-f", choices.joined(separator: "/"), "-S", sortTokens.joined(separator: ",")]

        case .webm:
            if preferHDR {
                if !audLangFilter.isEmpty {
                    choices.append("bv*[ext=webm][dynamic_range!=SDR]\(heightFilter)\(fpsFilter)+ba[ext=webm]\(audLangFilter)")
                }
                choices.append("bv*[ext=webm][dynamic_range!=SDR]\(heightFilter)\(fpsFilter)+ba[ext=webm]")
            }
            if !audLangFilter.isEmpty {
                choices.append("bv*[ext=webm]\(heightFilter)\(fpsFilter)+ba[ext=webm]\(audLangFilter)")
            }
            choices.append("bv*[ext=webm]\(heightFilter)\(fpsFilter)+ba[ext=webm]")
            choices.append("bv*[ext=webm]+ba[ext=webm]")
            return ["-f", choices.joined(separator: "/"), "-S", sortTokens.joined(separator: ",")]

        case .mp4, .mkv:
            if preferHDR {
                if !audLangFilter.isEmpty {
                    choices.append("bv*[dynamic_range!=SDR]\(heightFilter)\(fpsFilter)+ba\(audLangFilter)")
                }
                choices.append("bv*[dynamic_range!=SDR]\(heightFilter)\(fpsFilter)+ba")
            }
            if let maxHeight, maxHeight <= 1080, codecPolicy == .compatible, !preferHDR {
                if !audLangFilter.isEmpty {
                    choices.append("bv*[vcodec^=avc1]\(heightFilter)\(fpsFilter)+ba[acodec^=mp4a]\(audLangFilter)")
                }
                choices.append("bv*[vcodec^=avc1]\(heightFilter)\(fpsFilter)+ba[acodec^=mp4a]")
            }
            if !audLangFilter.isEmpty {
                choices.append("bv*\(heightFilter)\(fpsFilter)+ba\(audLangFilter)")
            }
            choices.append("bv*\(heightFilter)\(fpsFilter)+ba")
            if !trimmed {
                if !heightFilter.isEmpty { choices.append("b\(heightFilter)") }
                choices.append("bv*+ba/b")
            } else {
                choices.append("bv*+ba")
            }
            if codecPolicy == .compatible && !preferHDR {
                sortTokens += ["vcodec:h264", "acodec:aac", "ext:mp4:m4a"]
            } else if container == .mp4 {
                sortTokens += ["vcodec:av01", "acodec:aac", "ext:mp4:m4a"]
            } else {
                sortTokens += ["vcodec:av01"]
            }
            return ["-f", choices.joined(separator: "/"), "-S", sortTokens.joined(separator: ",")]
        }
    }

    /// Bitrate of a clip's picture, in kilobits per second.
    ///
    /// About two to three times what YouTube itself uses at each height:
    /// the hardware encoder is less efficient than YouTube's, and a second
    /// generation needs headroom to look the same. Higher only wastes disk.
    ///
    /// `container`: a MOV clip at Max is the best H.264, which stops at
    /// 1080p (see `videoSelector`), so it gets the 1080p rate, not 4K's.
    static func clipVideoKilobits(for quality: VideoQuality,
                                  container: VideoContainer = .mp4) -> Int {
        if quality == .max, container == .mov { return clipVideoKilobits(for: .p1080) }
        switch quality {
        case .p360:  return 1_500
        case .p480:  return 2_500
        case .p720:  return 5_000
        case .p1080: return 8_000
        case .p1440: return 14_000
        case .p2160: return 24_000
        case .max:   return 24_000
        }
    }

    /// FFmpeg output arguments for a clip: re-encode the picture with Apple's
    /// hardware encoder so the cut lands on the exact frame asked for.
    ///
    /// A plain copy can only start on a keyframe, up to a couple of seconds
    /// early, which looks like a bug to someone who placed a handle precisely.
    /// VideoToolbox re-encodes a few minutes of 1080p in seconds on Apple
    /// silicon. The bitrate is high so the second encode is not visible, and
    /// the picture is forced to 8-bit 4:2:0, the only input H.264 hardware
    /// takes (YouTube's HDR streams are 10-bit). The audio is copied.
    static func clipEncoderArguments(quality: VideoQuality,
                                     container: VideoContainer = .mp4) -> [String] {
        let kilobits = clipVideoKilobits(for: quality, container: container)
        return [
            "-c:v", "h264_videotoolbox",
            "-b:v", "\(kilobits)k",
            "-pix_fmt", "yuv420p",
            "-tag:v", "avc1",
            "-c:a", "copy",
        ]
    }

    /// Distinctive marker + explicit fields separated by tabs.
    static let progressMarker = "@@PROG@@\t"
    static let progressTemplate =
        "download:@@PROG@@\t" + DownloadProgress.templateFieldOrder.joined(separator: "\t")

    /// Transforms raw yt-dlp stderr into a readable message.
    ///
    /// `usesBrowserCookies`: whether this run read a browser's cookies. Only
    /// then can a failure be about them; otherwise a title or a path with
    /// "cookie" in it would get an explanation about Full Disk Access.
    static func cleanError(_ raw: String, code: Int32, usesBrowserCookies: Bool = false) -> String {
        let lines = raw.split(separator: "\n").map(String.init)
        let errorLines = lines.filter { $0.contains("ERROR:") }
        var message = errorLines.isEmpty
            ? (lines.last ?? "yt-dlp failed (code \(code))")
            : errorLines.joined(separator: "\n")

        // Removes the "; please report this issue…" suffix.
        if let range = message.range(of: "; please report") {
            message = String(message[..<range.lowerBound])
        }
        message = message
            .replacingOccurrences(of: "ERROR: ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // A cookie failure says what to do, not just what broke.
        if usesBrowserCookies, let explained = CookieBrowser.explain(message) { return explained }
        return message.isEmpty ? "yt-dlp failed (code \(code))" : message
    }

    /// Prefixes of yt-dlp post-processors that follow the download.
    /// They arrive on stdout as `[Merger] Merging formats into …`.
    private static let postProcessingPrefixes = [
        "[Merger]", "[ExtractAudio]", "[Fixup", "[VideoConvertor]", "[Metadata]",
    ]

    private static func handleLine(_ line: String, continuation: AsyncStream<DownloadEvent>.Continuation) {
        if line.hasPrefix("frame=") || line.hasPrefix("size=") {
            if let seconds = FFmpegProgress.time(in: line) {
                continuation.yield(.clipProgress(seconds: seconds))
            }
            return
        }
        if let range = line.range(of: progressMarker) {
            let payload = String(line[range.upperBound...])
            if let progress = DownloadProgress.parse(payload) {
                continuation.yield(.progress(progress))
            }
            return
        }
        if postProcessingPrefixes.contains(where: line.hasPrefix) {
            continuation.yield(.postProcessing)
        }
    }
}

/// Accumulates bytes and extracts complete lines from them (thread-safe).
/// Also keeps a queue of recent text for error messages.
final class LineAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private var tail = ""

    func append(_ data: Data) -> [String] {
        lock.lock(); defer { lock.unlock() }
        buffer.append(data)

        var lines: [String] = []
        // `\r` ends a line too: FFmpeg rewrites its progress line in place
        // with carriage returns and only prints `\n` at the very end.
        while let breakIndex = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            let lineData = buffer[buffer.startIndex..<breakIndex]
            buffer.removeSubrange(buffer.startIndex...breakIndex)
            let line = String(decoding: lineData, as: UTF8.self)
            if !line.isEmpty { lines.append(line) }
        }

        if !lines.isEmpty {
            tail = String((tail + "\n" + lines.joined(separator: "\n")).suffix(2000))
        }
        return lines
    }

    var recentTail: String {
        lock.lock(); defer { lock.unlock() }
        return tail.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
