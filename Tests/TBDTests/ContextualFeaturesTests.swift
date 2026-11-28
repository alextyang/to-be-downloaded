// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import XCTest

final class ContextualFeaturesTests: XCTestCase {

    private var baseConfig: DownloadEngine.Config {
        DownloadEngine.Config(
            ytDlp: URL(fileURLWithPath: "/bin/yt-dlp"),
            ffmpegDirectory: URL(fileURLWithPath: "/ff"),
            outputDirectory: URL(fileURLWithPath: "/out"),
            trustBundle: nil
        )
    }

    private func value(after flag: String, in args: [String]) -> String? {
        guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    // MARK: - MediaLink

    func testMediaLinkAcceptsUniversalURLsBatchAndSearch() {
        XCTAssertTrue(MediaLink.isSupported("https://www.youtube.com/watch?v=dQw4w9WgXcQ"))
        XCTAssertTrue(MediaLink.isSupported("https://vimeo.com/123456"))
        XCTAssertTrue(MediaLink.isSupported("https://www.twitch.tv/videos/987654"))
        XCTAssertTrue(MediaLink.isSupported("https://vimeo.com/1\nhttps://twitch.tv/videos/2"))
        XCTAssertTrue(MediaLink.isSupported("ytsearch:swift concurrency"))
        XCTAssertTrue(MediaLink.isSupported("ytsearch5:apple silicon"))
        XCTAssertTrue(MediaLink.isSupported("ytsearchdate:wwdc"))

        XCTAssertFalse(MediaLink.isSupported(""))
        XCTAssertFalse(MediaLink.isSupported("not a link"))
        XCTAssertFalse(MediaLink.isSupported("ytsearch:"))
        XCTAssertFalse(MediaLink.isSupported("ftp://example.com/video.mp4"))
        XCTAssertFalse(MediaLink.isSupported("https://vimeo.com/1\ninvalid line"))
    }

    func testMediaLinkPlaylistDetection() {
        XCTAssertTrue(MediaLink.isPlaylistLike("https://www.youtube.com/playlist?list=PL12345"))
        XCTAssertTrue(MediaLink.isPlaylistLike("https://vimeo.com/1\nhttps://vimeo.com/2"))
        XCTAssertTrue(MediaLink.isPlaylistLike("https://www.youtube.com/@mkbhd/videos"))
        XCTAssertFalse(MediaLink.isPlaylistLike("https://www.youtube.com/watch?v=dQw4w9WgXcQ"))
        XCTAssertFalse(MediaLink.isPlaylistLike("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=RD12345"))
    }

    // MARK: - MediaMetadata Contextual Detection

    func testMetadataDetectsHDRHighFPSAudioLanguagesUpcomingAnd1440p2160pSizes() {
        let json = """
        {
          "title": "Sample 4K60 HDR",
          "uploader": "Creator",
          "duration": 120.0,
          "live_status": "is_upcoming",
          "extractor": "youtube",
          "formats": [
            {"format_id": "137", "height": 1080, "vcodec": "avc1.640028", "acodec": "none", "fps": 30, "dynamic_range": "SDR", "filesize": 50000000},
            {"format_id": "271", "height": 1440, "vcodec": "vp9", "acodec": "none", "fps": 60, "dynamic_range": "SDR", "filesize": 90000000},
            {"format_id": "337", "height": 2160, "vcodec": "vp9.2", "acodec": "none", "fps": 60, "dynamic_range": "HDR10", "filesize": 180000000},
            {"format_id": "140-0", "vcodec": "none", "acodec": "mp4a.40.2", "abr": 128, "language": "en", "filesize": 2000000},
            {"format_id": "140-1", "vcodec": "none", "acodec": "mp4a.40.2", "abr": 128, "language": "ja", "filesize": 2000000}
          ]
        }
        """
        let meta = MediaMetadata.decode(from: Data(json.utf8))
        XCTAssertNotNil(meta)
        XCTAssertEqual(meta?.isUpcoming, true)
        XCTAssertEqual(meta?.hasSponsorBlock, true)
        XCTAssertEqual(meta?.hasHDR, true)
        XCTAssertEqual(meta?.hasHighFPS, true)
        XCTAssertEqual(meta?.maxFPS, 60)
        XCTAssertEqual(meta?.audioLanguages, ["en", "ja"])
        XCTAssertEqual(meta?.availableHeights, [1080, 1440, 2160])
        XCTAssertEqual(meta?.videoBytes?[1440], 92_000_000)
        XCTAssertEqual(meta?.videoBytes?[2160], 182_000_000)
    }

    func testMetadataHidesSingleAudioLanguageAnd30fpsSDR() {
        let json = """
        {
          "title": "Plain Video",
          "extractor": "vimeo",
          "formats": [
            {"format_id": "h264", "height": 1080, "vcodec": "avc1", "acodec": "aac", "fps": 30, "dynamic_range": "SDR", "filesize": 40000000},
            {"format_id": "aud", "vcodec": "none", "acodec": "mp4a", "abr": 128, "language": "en", "filesize": 1000000}
          ]
        }
        """
        let meta = MediaMetadata.decode(from: Data(json.utf8))
        XCTAssertEqual(meta?.hasHDR, false)
        XCTAssertEqual(meta?.hasHighFPS, false)
        XCTAssertNil(meta?.maxFPS)
        XCTAssertEqual(meta?.audioLanguages, [])
        XCTAssertEqual(meta?.hasSponsorBlock, false)
        XCTAssertEqual(meta?.videoBytes?[1080], 40_000_000)
    }

    // MARK: - DownloadEngine Arguments

    func testSponsorBlockFlagsVideoAndAudio() {
        let videoArgs = DownloadEngine.downloadArguments(
            url: "https://youtu.be/dQw4w9WgXcQ",
            format: DownloadFormat(kind: .video, sponsorBlock: true),
            range: nil,
            config: baseConfig,
            resultFile: URL(fileURLWithPath: "/w/r.txt"),
            workDir: URL(fileURLWithPath: "/w")
        )
        XCTAssertEqual(value(after: "--sponsorblock-remove", in: videoArgs), "sponsor,selfpromo,interaction")

        let audioArgs = DownloadEngine.downloadArguments(
            url: "https://youtu.be/dQw4w9WgXcQ",
            format: DownloadFormat(kind: .audio, sponsorBlock: true),
            range: nil,
            config: baseConfig,
            resultFile: URL(fileURLWithPath: "/w/r.txt"),
            workDir: URL(fileURLWithPath: "/w")
        )
        XCTAssertEqual(value(after: "--sponsorblock-remove", in: audioArgs), "sponsor,selfpromo,music_offtopic")
    }

    func testSplitChaptersAndLiveFlags() {
        let splitArgs = DownloadEngine.downloadArguments(
            url: "https://youtu.be/dQw4w9WgXcQ",
            format: DownloadFormat(kind: .video, splitChapters: true),
            range: nil,
            config: baseConfig,
            resultFile: URL(fileURLWithPath: "/w/r.txt"),
            workDir: URL(fileURLWithPath: "/w")
        )
        XCTAssertTrue(splitArgs.contains("--split-chapters"))

        let clipArgs = DownloadEngine.downloadArguments(
            url: "https://youtu.be/dQw4w9WgXcQ",
            format: DownloadFormat(kind: .video, splitChapters: true),
            range: ClipRange(start: 10, end: 20),
            config: baseConfig,
            resultFile: URL(fileURLWithPath: "/w/r.txt"),
            workDir: URL(fileURLWithPath: "/w")
        )
        XCTAssertFalse(clipArgs.contains("--split-chapters"))

        let liveArgs = DownloadEngine.downloadArguments(
            url: "https://youtu.be/dQw4w9WgXcQ",
            format: DownloadFormat(kind: .video, liveFromStart: true, waitForVideo: true),
            range: nil,
            config: baseConfig,
            resultFile: URL(fileURLWithPath: "/w/r.txt"),
            workDir: URL(fileURLWithPath: "/w")
        )
        XCTAssertTrue(liveArgs.contains("--live-from-start"))
        XCTAssertEqual(value(after: "--wait-for-video", in: liveArgs), "60")
    }

    func testHDRFPSAudioTrackAndTier1Defaults() {
        var cfg = baseConfig
        cfg.embedMetadata = true
        cfg.embedChapters = true
        cfg.embedThumbnail = true
        cfg.concurrentFragments = 4

        let hdrArgs = DownloadEngine.downloadArguments(
            url: "https://youtu.be/dQw4w9WgXcQ",
            format: DownloadFormat(
                kind: .video,
                videoQuality: .p2160,
                preferHDR: true,
                preferHighFPS: true,
                audioLanguage: "ja"
            ),
            range: nil,
            config: cfg,
            resultFile: URL(fileURLWithPath: "/w/r.txt"),
            workDir: URL(fileURLWithPath: "/w")
        )
        XCTAssertEqual(value(after: "--concurrent-fragments", in: hdrArgs), "4")
        XCTAssertTrue(hdrArgs.contains("--embed-metadata"))
        XCTAssertTrue(hdrArgs.contains("--embed-chapters"))
        XCTAssertTrue(hdrArgs.contains("--embed-thumbnail"))

        let selector = value(after: "-f", in: hdrArgs) ?? ""
        XCTAssertTrue(selector.contains("[dynamic_range!=SDR]"))
        XCTAssertTrue(selector.contains("ba[language^=ja]"))
        let sort = value(after: "-S", in: hdrArgs) ?? ""
        XCTAssertTrue(sort.contains("hdr"))
        XCTAssertTrue(sort.contains("fps"))
        XCTAssertTrue(sort.contains("res:2160"))

        let lowFPSArgs = DownloadEngine.downloadArguments(
            url: "https://youtu.be/dQw4w9WgXcQ",
            format: DownloadFormat(kind: .video, videoQuality: .p1080, preferHighFPS: false),
            range: nil,
            config: baseConfig,
            resultFile: URL(fileURLWithPath: "/w/r.txt"),
            workDir: URL(fileURLWithPath: "/w")
        )
        let lowSelector = value(after: "-f", in: lowFPSArgs) ?? ""
        XCTAssertTrue(lowSelector.contains("[fps<=35]"))

        let multiArgs = DownloadEngine.downloadArguments(
            url: "https://youtu.be/dQw4w9WgXcQ",
            format: DownloadFormat(kind: .video, videoContainer: .mkv, audioLanguage: "all"),
            range: nil,
            config: baseConfig,
            resultFile: URL(fileURLWithPath: "/w/r.txt"),
            workDir: URL(fileURLWithPath: "/w")
        )
        XCTAssertTrue(multiArgs.contains("--audio-multistreams"))
    }

    // MARK: - DownloadRequestDTO

    func testDownloadRequestDecodesContextualFlagsAndRanges() throws {
        let json = """
        {
          "url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
          "kind": "video",
          "quality": "2160",
          "sponsorBlock": true,
          "hdr": true,
          "highFPS": false,
          "splitChapters": true,
          "audioLanguage": "ja",
          "liveFromStart": true,
          "waitForVideo": true,
          "ranges": [{"start": 10, "end": 20}, {"start": 30, "end": 45}]
        }
        """
        let dto = try JSONDecoder().decode(DownloadRequestDTO.self, from: Data(json.utf8))
        let fmt = dto.toFormat(defaults: DownloadFormat(kind: .video))
        XCTAssertEqual(fmt.videoQuality, .p2160)
        XCTAssertTrue(fmt.sponsorBlock)
        XCTAssertTrue(fmt.preferHDR)
        XCTAssertEqual(fmt.preferHighFPS, false)
        XCTAssertTrue(fmt.splitChapters)
        XCTAssertEqual(fmt.audioLanguage, "ja")
        XCTAssertTrue(fmt.liveFromStart)
        XCTAssertTrue(fmt.waitForVideo)
        XCTAssertEqual(dto.resolvedRanges?.count, 2)
    }

    func testExtractFirstTweetOrMediaURLNormalizesTwitterVariantsAndText() {
        XCTAssertEqual(
            MediaLink.extractFirstTweetOrMediaURL(from: "https://twitter.com/user/status/123456"),
            "https://x.com/user/status/123456"
        )
        XCTAssertEqual(
            MediaLink.extractFirstTweetOrMediaURL(from: "http://mobile.twitter.com/user/status/123456?s=20"),
            "https://x.com/user/status/123456?s=20"
        )
        XCTAssertEqual(
            MediaLink.extractFirstTweetOrMediaURL(from: "Liked tweet: https://vxtwitter.com/user/status/999."),
            "https://x.com/user/status/999"
        )
        XCTAssertEqual(
            MediaLink.extractFirstTweetOrMediaURL(from: "https://x.com/user/status/555/video/1"),
            "https://x.com/user/status/555/video/1"
        )
        XCTAssertNil(MediaLink.extractFirstTweetOrMediaURL(from: "hello world without url"))
    }

    func testMetadataDecodesMultiVideoTweetPlaylistEntries() {
        let json = """
        {
          "_type": "playlist",
          "title": "Multi video tweet",
          "uploader": "Handle",
          "extractor": "twitter",
          "entries": [
            {
              "duration": 14.5,
              "thumbnail": "https://pbs.twimg.com/thumb.jpg",
              "formats": [
                {"format_id": "hls-720", "height": 720, "vcodec": "avc1", "acodec": "mp4a.40.2", "filesize": 1200000}
              ]
            }
          ]
        }
        """
        let meta = MediaMetadata.decode(from: Data(json.utf8))
        XCTAssertNotNil(meta)
        XCTAssertEqual(meta?.duration, 14.5)
        XCTAssertEqual(meta?.thumbnailURL, "https://pbs.twimg.com/thumb.jpg")
        XCTAssertEqual(meta?.availableHeights, [720])
    }
}
