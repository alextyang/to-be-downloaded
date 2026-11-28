// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import Foundation

/// Browsers yt-dlp can borrow a YouTube session from
/// (`--cookies-from-browser`). Off by default, and chosen by the person:
/// the session is theirs, and so is the decision.
///
/// Three things come with it, and the interface says them before they
/// happen, not after:
/// - Safari keeps its cookies in a folder macOS protects. Reading it needs
///   Full Disk Access, granted to TBD (yt-dlp runs as TBD's child, so the
///   permission is TBD's to ask for).
/// - Chrome and the browsers built on it encrypt their cookies with a key in
///   the login keychain. macOS asks for the password, in the name of
///   `yt-dlp`, the first time.
/// - yt-dlp's own advice: use an account you can afford to lose. Reusing an
///   active session can rotate its tokens and sign the browser out.
/// Explicit cookie source passed to yt-dlp for metadata, playlists, and downloads.
enum CookieSource: Equatable, Sendable, Hashable {
    case none
    case cookieFile(URL)
    case browser(CookieBrowser)

    var arguments: [String] {
        switch self {
        case .none:
            return []
        case .cookieFile(let url):
            return ["--cookies", url.path]
        case .browser(let browser):
            return ["--cookies-from-browser", browser.ytDlpName]
        }
    }

    var label: String {
        switch self {
        case .none: return "Off"
        case .cookieFile: return "cookies.txt"
        case .browser(let browser): return browser.label
        }
    }

    var usesBrowserCookies: Bool {
        if case .browser = self { return true }
        return false
    }
}

enum CookieBrowser: String, CaseIterable, Identifiable, Sendable, Codable {
    case safari, chrome, firefox, brave, edge, chromium, opera, vivaldi

    var id: String { rawValue }

    /// The name yt-dlp expects after `--cookies-from-browser`.
    var ytDlpName: String { rawValue }

    var label: String {
        switch self {
        case .safari:   return "Safari"
        case .chrome:   return "Google Chrome"
        case .firefox:  return "Firefox"
        case .brave:    return "Brave"
        case .edge:     return "Microsoft Edge"
        case .chromium: return "Chromium"
        case .opera:    return "Opera"
        case .vivaldi:  return "Vivaldi"
        }
    }

    /// Bundle identifiers that mean "this browser is installed".
    var bundleIdentifiers: [String] {
        switch self {
        case .safari:   return ["com.apple.Safari"]
        case .chrome:   return ["com.google.Chrome"]
        case .firefox:  return ["org.mozilla.firefox"]
        case .brave:    return ["com.brave.Browser"]
        case .edge:     return ["com.microsoft.edgemac"]
        case .chromium: return ["org.chromium.Chromium"]
        case .opera:    return ["com.operasoftware.Opera"]
        case .vivaldi:  return ["com.vivaldi.Vivaldi"]
        }
    }

    /// Cookies encrypted with a key from the login keychain: macOS asks for
    /// the password the first time yt-dlp reads them.
    var usesKeychain: Bool {
        switch self {
        case .safari, .firefox: return false
        default: return true
        }
    }

    /// Name of the keychain item macOS will mention in its prompt.
    var keychainItem: String? {
        switch self {
        case .chrome:   return "Chrome Safe Storage"
        case .brave:    return "Brave Safe Storage"
        case .edge:     return "Microsoft Edge Safe Storage"
        case .chromium: return "Chromium Safe Storage"
        case .opera:    return "Opera Safe Storage"
        case .vivaldi:  return "Vivaldi Safe Storage"
        case .safari, .firefox: return nil
        }
    }

    var needsFullDiskAccess: Bool { self == .safari }

    /// The browsers installed on this Mac, in the order above.
    static func installed(isInstalled: (String) -> Bool) -> [CookieBrowser] {
        allCases.filter { $0.bundleIdentifiers.contains(where: isInstalled) }
    }

    /// Headless Netscape cookie file managed under `AppConfig.supportDirectory`.
    static var cookieFileURL: URL {
        AppConfig.supportDirectory.appendingPathComponent("cookies.txt")
    }

    static var hasCookieFile: Bool {
        FileManager.default.fileExists(atPath: cookieFileURL.path)
    }

    /// Arguments for yt-dlp; nothing when the option is off.
    static func arguments(for browser: CookieBrowser?) -> [String] {
        browser.map { ["--cookies-from-browser", $0.ytDlpName] } ?? []
    }

    /// Arguments honoring headless `cookies.txt` first when enabled and present.
    static func arguments(for browser: CookieBrowser?, useCookieFile: Bool) -> [String] {
        if useCookieFile, hasCookieFile {
            return ["--cookies", cookieFileURL.path]
        }
        return arguments(for: browser)
    }

    // MARK: - Safari and Full Disk Access

    /// Where Safari keeps its cookies (sandboxed Safari, macOS 10.14+).
    static var safariCookiesFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies")
    }

    /// Can this process read Safari's cookies? Opening the file is the test:
    /// without Full Disk Access it fails with "Operation not permitted", and
    /// macOS shows no prompt for it.
    static func canReadSafariCookies() -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: safariCookiesFile) else { return false }
        try? handle.close()
        return true
    }

    /// Opens System Settings at Full Disk Access.
    static let fullDiskAccessSettings = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    // MARK: - Errors

    /// Turns yt-dlp's cookie failures into a sentence that says what to do.
    /// Without this, a missing permission reads as a download that failed
    /// for no reason. Returns `nil` when the message is about something else.
    static func explain(_ message: String) -> String? {
        let lower = message.lowercased()
        let aboutCookies = lower.contains("cookie") || lower.contains("safe storage")
            || lower.contains("keychain")
        guard aboutCookies else { return nil }

        // yt-dlp's own wording, not loose words: a video title or a file
        // path can say "cookie" in a failure that has nothing to do with them.
        // Without Full Disk Access, Safari's file is either refused or not
        // even seen ("could not find safari cookies database").
        if lower.contains("binarycookies") || lower.contains("safari cookies database") {
            return "TBD can't read Safari's cookies. Give TBD Full Disk Access in "
                + "System Settings > Privacy & Security, or turn off browser cookies in Settings."
        }
        if lower.contains("safe storage") || lower.contains("keychain")
            || lower.contains("decrypt") {
            return "TBD can't read the browser's cookies: the keychain password was not given. "
                + "Try again and choose Allow, or turn off browser cookies in Settings."
        }
        if lower.contains("cookies database") {
            return "TBD found no cookies for this browser. Open it once and sign in to the site, "
                + "or choose another browser in Settings."
        }
        return nil
    }

    // MARK: - Verification & Automatic Fallback

    enum VerificationState: Equatable, Sendable {
        case verified(cookieCount: Int)
        case ready(String)
        case needsFullDiskAccess
        case needsKeychainApproval(item: String)
        case noDatabase
        case verifying
        case failed(String)

        var isVerified: Bool {
            if case .verified = self { return true }
            return false
        }

        var verifiedCookieCount: Int? {
            if case .verified(let count) = self { return count }
            return nil
        }

        var statusCode: String {
            switch self {
            case .verified: return "verified"
            case .ready: return "ready"
            case .needsFullDiskAccess: return "needs_full_disk_access"
            case .needsKeychainApproval: return "needs_keychain_approval"
            case .noDatabase: return "no_database"
            case .verifying: return "verifying"
            case .failed: return "failed"
            }
        }

        func detail(for browser: CookieBrowser) -> String {
            switch self {
            case .verified(let count):
                let access = browser == .safari
                    ? "Full Disk Access granted"
                    : (browser.usesKeychain ? "Keychain access granted" : "Cookie store readable")
                let cookiesText = count == 0 ? "0 cookies saved yet" : "\(count) cookies readable"
                return "Verified · \(access) · \(cookiesText)"
            case .ready(let info):
                return info
            case .needsFullDiskAccess:
                return "Needs Full Disk Access. Allow TBD in System Settings > Privacy & Security > Full Disk Access, then click Verify."
            case .needsKeychainApproval(let item):
                return "Uses “\(item)” in your login keychain. Click Verify and choose Always Allow."
            case .noDatabase:
                return "No cookies found yet. Open \(browser.label) once first."
            case .verifying:
                return "Verifying cookie access…"
            case .failed(let err):
                return err
            }
        }
    }

    /// True if a cookie store file exists on disk for the browser.
    static func hasCookieDatabase(
        for browser: CookieBrowser,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        let fm = FileManager.default
        let appSupport = homeDirectory.appendingPathComponent("Library/Application Support", isDirectory: true)
        switch browser {
        case .safari:
            return fm.fileExists(atPath: homeDirectory
                .appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies").path)
        case .firefox:
            let profiles = appSupport.appendingPathComponent("Firefox/Profiles", isDirectory: true)
            guard let dirs = try? fm.contentsOfDirectory(at: profiles, includingPropertiesForKeys: nil) else {
                return false
            }
            return dirs.contains { fm.fileExists(atPath: $0.appendingPathComponent("cookies.sqlite").path) }
        case .chrome:
            return chromiumCookieDBExists(in: appSupport.appendingPathComponent("Google/Chrome", isDirectory: true))
        case .brave:
            return chromiumCookieDBExists(in: appSupport.appendingPathComponent("BraveSoftware/Brave-Browser", isDirectory: true))
        case .edge:
            return chromiumCookieDBExists(in: appSupport.appendingPathComponent("Microsoft Edge", isDirectory: true))
        case .chromium:
            return chromiumCookieDBExists(in: appSupport.appendingPathComponent("Chromium", isDirectory: true))
        case .opera:
            let opera = appSupport.appendingPathComponent("com.operasoftware.Opera", isDirectory: true)
            return fm.fileExists(atPath: opera.appendingPathComponent("Cookies").path)
                || chromiumCookieDBExists(in: opera)
        case .vivaldi:
            return chromiumCookieDBExists(in: appSupport.appendingPathComponent("Vivaldi", isDirectory: true))
        }
    }

    private static func chromiumCookieDBExists(in base: URL) -> Bool {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) else {
            return false
        }
        return entries.contains { dir in
            let name = dir.lastPathComponent
            guard name == "Default" || name.hasPrefix("Profile ") else { return false }
            return fm.fileExists(atPath: dir.appendingPathComponent("Cookies").path)
                || fm.fileExists(atPath: dir.appendingPathComponent("Network/Cookies").path)
        }
    }

    /// Passive permission assessment that never triggers Keychain or TCC prompts.
    static func passiveState(
        for browser: CookieBrowser,
        verifiedBrowsers: Set<CookieBrowser>,
        verifiedCounts: [CookieBrowser: Int],
        canReadSafari: Bool = canReadSafariCookies(),
        hasDatabase: (CookieBrowser) -> Bool = { hasCookieDatabase(for: $0) }
    ) -> VerificationState {
        if browser == .safari {
            guard canReadSafari else { return .needsFullDiskAccess }
            if verifiedBrowsers.contains(.safari), let count = verifiedCounts[.safari] {
                return .verified(cookieCount: count)
            }
            return .ready("Full Disk Access granted. Click Verify to check cookie extraction.")
        }
        guard hasDatabase(browser) else { return .noDatabase }
        if verifiedBrowsers.contains(browser), let count = verifiedCounts[browser] {
            return .verified(cookieCount: count)
        }
        if let item = browser.keychainItem {
            return .needsKeychainApproval(item: item)
        }
        return .ready("Cookie store readable without Keychain prompt. Click Verify to check.")
    }

    /// Parses stdout/stderr from a `yt-dlp --cookies-from-browser ... --simulate cookies://probe` run.
    static func parseVerificationOutput(
        stdout: String, stderr: String, browser: CookieBrowser
    ) -> VerificationState {
        let combined = [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
        if let range = combined.range(of: #"Extracted\s+(\d+)\s+cookies?"#, options: .regularExpression) {
            let match = String(combined[range])
            let digits = match.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
            if let count = Int(digits) {
                return .verified(cookieCount: count)
            }
        }
        if let explained = explain(combined) {
            return .failed(explained)
        }
        let lines = combined.split(separator: "\n").map(String.init)
        if let errLine = lines.first(where: {
            $0.contains("ERROR:") && !$0.contains("Unsupported url scheme")
        }) {
            let cleaned = errLine
                .replacingOccurrences(of: "ERROR: ", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return .failed(cleaned)
        }
        return .failed("Could not verify cookies for \(browser.label).")
    }

    /// Runs an offline `yt-dlp` cookie-extraction probe for `browser`.
    static func verify(browser: CookieBrowser, ytDlp: URL) async -> VerificationState {
        if browser == .safari && !canReadSafariCookies() {
            return .needsFullDiskAccess
        }
        guard hasCookieDatabase(for: browser) else {
            return .noDatabase
        }
        do {
            let result = try await ProcessRunner.run(
                executable: ytDlp,
                arguments: ["--cookies-from-browser", browser.ytDlpName, "--simulate", "cookies://probe"],
                timeout: 30
            )
            return parseVerificationOutput(stdout: result.stdout, stderr: result.stderr, browser: browser)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Ordered cookie sources to try: preferred first, then verified/prompt-free browsers, then `.none`.
    static func fallbackChain(
        preferred: CookieBrowser?,
        useCookieFile: Bool,
        hasCookieFile: Bool = hasCookieFile,
        cookieFileURL: URL = cookieFileURL,
        installed: [CookieBrowser],
        verified: Set<CookieBrowser>,
        canReadSafari: Bool = canReadSafariCookies(),
        hasDatabase: (CookieBrowser) -> Bool = { hasCookieDatabase(for: $0) }
    ) -> [CookieSource] {
        var chain: [CookieSource] = []
        func appendUnique(_ source: CookieSource) {
            if !chain.contains(source) { chain.append(source) }
        }

        // 1. User-configured primary source
        if useCookieFile && hasCookieFile {
            appendUnique(.cookieFile(cookieFileURL))
        } else if let preferred {
            if preferred != .safari || canReadSafari {
                appendUnique(.browser(preferred))
            }
        } else {
            appendUnique(.none)
        }

        // 2. cookies.txt if present on disk even when not primary
        if hasCookieFile {
            appendUnique(.cookieFile(cookieFileURL))
        }

        // 3. Installed browsers that are verified or readable without blocking on unexpected prompts
        for browser in installed where hasDatabase(browser) {
            if browser == .safari {
                if canReadSafari { appendUnique(.browser(browser)) }
            } else if browser == .firefox || verified.contains(browser) {
                appendUnique(.browser(browser))
            }
        }

        // 4. Unverified Chromium fallback browsers (only those with cookie DBs on disk)
        for browser in installed where hasDatabase(browser) {
            if browser == .safari && !canReadSafari { continue }
            appendUnique(.browser(browser))
        }

        // 5. Plain unauthenticated retry as last resort
        appendUnique(.none)
        return chain
    }

    /// True when an error looks like missing/invalid cookies, permissions, or site authentication/age gating.
    static func shouldFallback(forError message: String) -> Bool {
        if explain(message) != nil { return true }
        let lower = message.lowercased()
        let markers = [
            "cookie", "binarycookies", "safe storage", "keychain", "decrypt",
            "operation not permitted", "sign in", "login", "logged-in",
            "age-restricted", "confirm your age", "nsfw", "sensitive",
            "members-only", "members only", "private", "registered users",
            "authentication", "http error 401", "http error 403",
            "guest token", "no video could be found", "this tweet",
            "protected", "not authorized", "subscribers",
        ]
        return markers.contains { lower.contains($0) }
    }
}
