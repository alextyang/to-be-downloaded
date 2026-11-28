// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import Foundation

/// Validation of accepted links. Off-actor: called from drag-and-drop callbacks,
/// which do not run on the main actor.
enum YouTubeLink {

    /// Allowed hosts — the app downloads only from YouTube.
    static let allowedHosts: Set<String> = [
        "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com",
        "youtu.be", "www.youtu.be",
    ]

    static func isValid(_ string: String) -> Bool {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let host = url.host?.lowercased()
        else { return false }
        return allowedHosts.contains(host)
    }

    /// Video identifier, read directly from the URL.
    ///
    /// Used to display the thumbnail BEFORE any network response: querying
    /// yt-dlp takes several seconds, and the field would stay empty during that
    /// time even though the information is already there, in the pasted link.
    static func videoID(from string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let host = components.host?.lowercased(),
              allowedHosts.contains(host)
        else { return nil }

        // youtu.be/<id>
        if host.hasSuffix("youtu.be") {
            return sanitize(components.path.dropFirst())
        }
        // youtube.com/watch?v=<id>
        if let v = components.queryItems?.first(where: { $0.name == "v" })?.value {
            return sanitize(v)
        }
        // /shorts/<id>, /embed/<id>, /live/<id>, /v/<id>
        let parts = components.path.split(separator: "/")
        if parts.count >= 2, ["shorts", "embed", "live", "v"].contains(String(parts[0])) {
            return sanitize(parts[1])
        }
        return nil
    }

    /// A YouTube identifier is 11 characters of base64-url alphabet. We verify
    /// rather than trust the URL: this string goes into a thumbnail URL next.
    private static func sanitize(_ raw: some StringProtocol) -> String? {
        let id = String(raw)
        let allowed = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        guard id.count == 11, id.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return id
    }

    /// Playlist identifier, if the link designates one.
    ///
    /// A link can carry BOTH: `watch?v=…&list=…` designates a video *inside*
    /// a playlist. This is the ambiguous case — hence the question asked to the
    /// user rather than a choice made for them.
    static func playlistID(from string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let host = components.host?.lowercased(),
              allowedHosts.contains(host),
              let list = components.queryItems?.first(where: { $0.name == "list" })?.value,
              !list.isEmpty
        else { return nil }
        // `RD…` = mix generated on-the-fly by YouTube, without stable content:
        // offering it would give a different list on each opening.
        guard !list.hasPrefix("RD") else { return nil }
        return list
    }

    /// Canonical URL of a playlist, without the current video.
    static func playlistURL(from string: String) -> String? {
        playlistID(from: string).map { "https://www.youtube.com/playlist?list=\($0)" }
    }

    /// Time carried by a link (`?t=220`, `&t=3m40s`, `#t=1:02`), in seconds.
    ///
    /// Someone sharing a link at a timestamp usually means "from here": the
    /// app opens Trim with the start already there.
    static func startTime(from string: String) -> Double? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let host = components.host?.lowercased(),
              allowedHosts.contains(host)
        else { return nil }
        let fromQuery = components.queryItems?
            .first(where: { $0.name == "t" || $0.name == "start" })?.value
        let fromFragment = components.fragment.flatMap { fragment -> String? in
            guard fragment.hasPrefix("t=") else { return nil }
            return String(fragment.dropFirst(2))
        }
        guard let raw = fromQuery ?? fromFragment,
              let seconds = ClipRange.parseTime(raw), seconds > 0
        else { return nil }
        return seconds
    }

    /// Official thumbnail of a video, deducible without any network call.
    /// `mqdefault` (320×180) is plenty for the sizes we display it at.
    static func thumbnailURL(for string: String) -> String? {
        videoID(from: string).map { "https://i.ytimg.com/vi/\($0)/mqdefault.jpg" }
    }
}

/// Universal link & query validation for `yt-dlp` (any supported site, multi-line
/// batch URLs, or `ytsearch:` queries), while delegating YouTube-specific fast
/// paths (oEmbed, instant thumbnails, playlists, `?t=`) to `YouTubeLink`.
enum MediaLink {

    /// Split pasted input into non-empty trimmed lines (batch URLs or queries).
    static func extractInputs(from string: String) -> [String] {
        string
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// True if a single trimmed item is an `http(s)://` URL with a host or a
    /// `ytsearch[N|date]:query` specifier.
    static func isSingleInput(_ string: String) -> Bool {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("ytsearch"), let colon = trimmed.firstIndex(of: ":") {
            let prefix = lower[..<colon]
            let validPrefix = prefix == "ytsearch"
                || prefix == "ytsearchdate"
                || (prefix.hasPrefix("ytsearch")
                    && prefix.count > 8
                    && prefix.dropFirst(8).allSatisfy(\.isNumber))
            let query = trimmed[trimmed.index(after: colon)...]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return validPrefix && !query.isEmpty
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty
        else { return false }
        return true
    }

    /// True when the input holds one or more valid URLs or a `ytsearch:` query.
    static func isSupported(_ string: String) -> Bool {
        let items = extractInputs(from: string)
        guard !items.isEmpty else { return false }
        return items.allSatisfy(isSingleInput)
    }

    /// True for multi-line batch inputs, YouTube playlists, `list=` URLs,
    /// channel tabs, SoundCloud sets/albums, or `ytsearch<N>:` (N > 1).
    static func isPlaylistLike(_ string: String) -> Bool {
        let items = extractInputs(from: string)
        if items.count > 1 { return true }
        guard let single = items.first else { return false }
        if YouTubeLink.playlistURL(from: single) != nil { return true }
        let lower = single.lowercased()
        if lower.hasPrefix("ytsearch"), let colon = lower.firstIndex(of: ":") {
            let suffix = lower[lower.index(lower.startIndex, offsetBy: 8)..<colon]
            if let count = Int(suffix), count > 1 { return true }
            return false
        }
        guard let components = URLComponents(string: single) else { return false }
        if let list = components.queryItems?.first(where: { $0.name == "list" })?.value,
           !list.isEmpty, !list.hasPrefix("RD") {
            return true
        }
        let path = components.path.lowercased()
        return path.contains("/playlist")
            || path.contains("/sets/")
            || path.contains("/album/")
            || path.hasSuffix("/videos")
            || path.hasSuffix("/shorts")
            || path.hasSuffix("/streams")
    }

    /// Extracts and normalizes the first tweet/media URL from a webhook payload string,
    /// rewriting alternative Twitter/X frontends (`twitter.com`, `vxtwitter.com`, etc.) to `https://x.com/...`.
    static func extractFirstTweetOrMediaURL(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pattern = #"https?://[^\s"<>]+"#
        var candidate = trimmed
        if let range = trimmed.range(of: pattern, options: .regularExpression) {
            candidate = String(trimmed[range])
        }
        while let last = candidate.last, ".,)]\"'".contains(last) {
            candidate.removeLast()
        }
        guard var components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(),
              !host.isEmpty
        else { return nil }

        let xAliases: Set<String> = [
            "twitter.com", "www.twitter.com", "mobile.twitter.com",
            "fxtwitter.com", "vxtwitter.com", "fixupx.com", "fixvx.com",
        ]
        if xAliases.contains(host) {
            components.scheme = "https"
            components.host = "x.com"
        }
        guard let normalized = components.url?.absoluteString, isSingleInput(normalized) else {
            return nil
        }
        return normalized
    }
}
