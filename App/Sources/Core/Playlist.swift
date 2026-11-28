// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import Foundation

/// A YouTube playlist and its videos, read without downloading anything.
struct Playlist: Sendable, Equatable, Identifiable {
    /// Presentation identity only (`.sheet(item:)`), not a YouTube identifier:
    /// two reads of the same playlist are two distinct objects.
    let id = UUID()
    var title: String
    var entries: [Entry]

    struct Entry: Sendable, Equatable, Identifiable {
        let id: String          // Video identifier or URL
        var title: String
        var duration: Double?
        var customURL: String? = nil
        var customThumbnail: String? = nil

        var url: String { customURL ?? "https://www.youtube.com/watch?v=\(id)" }
        var thumbnailURL: String {
            if let customThumbnail, !customThumbnail.isEmpty { return customThumbnail }
            if let ytID = YouTubeLink.videoID(from: url) {
                return "https://i.ytimg.com/vi/\(ytID)/mqdefault.jpg"
            }
            return id.count == 11 ? "https://i.ytimg.com/vi/\(id)/mqdefault.jpg" : ""
        }
    }

    /// Decode `yt-dlp --flat-playlist --dump-single-json`.
    ///
    /// "Flat" means we request ONLY the list: yt-dlp extracts none of the
    /// videos. Without it, a fifty-video playlist would require fifty complete
    /// extractions before displaying anything.
    static func decode(from data: Data) -> Playlist? {
        struct RawEntry: Decodable {
            let id: String?
            let title: String?
            let duration: Double?
            let url: String?
            let webpage_url: String?
            let thumbnail: String?
        }
        struct Raw: Decodable {
            let title: String?
            let entries: [RawEntry]?
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data),
              let rawEntries = raw.entries
        else { return nil }

        let entries = rawEntries.enumerated().compactMap { index, entry -> Entry? in
            let rawLink = entry.webpage_url ?? entry.url
            let id = (entry.id?.isEmpty == false ? entry.id : nil)
                ?? (rawLink?.isEmpty == false ? rawLink : nil)
                ?? "item-\(index + 1)"
            // Private or deleted videos appear without usable title: offering
            // them for choice would be pointless.
            let title = (entry.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title != "[Private video]", title != "[Deleted video]"
            else { return nil }
            let customURL: String? = {
                guard let rawLink, rawLink.hasPrefix("http") else { return nil }
                if YouTubeLink.videoID(from: rawLink) != nil && id.count == 11 { return nil }
                return rawLink
            }()
            let thumb = entry.thumbnail?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Entry(
                id: id,
                title: title,
                duration: entry.duration,
                customURL: customURL,
                customThumbnail: thumb?.isEmpty == false ? thumb : nil
            )
        }
        guard !entries.isEmpty else { return nil }

        return Playlist(
            title: raw.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Playlist",
            entries: entries)
    }
}
