import Foundation

/// Utilities for constructing GitHub web URLs from git remote URLs.
public enum GitHubURL {
    /// Converts a git remote URL (SSH or HTTPS) to a github.com repository base URL.
    /// Returns nil if the remote is not hosted on github.com.
    ///
    /// Handles:
    /// - `https://github.com/owner/repo.git` → `https://github.com/owner/repo`
    /// - `https://github.com/owner/repo`     → `https://github.com/owner/repo`
    /// - `git@github.com:owner/repo.git`     → `https://github.com/owner/repo`
    public static func repoWebURL(from remoteURL: String) -> URL? {
        let s = remoteURL.trimmingCharacters(in: .whitespacesAndNewlines)

        // SSH format: git@<host>:owner/repo.git
        // Accept any host ending in "github.com" (e.g. personal.github.com SSH aliases).
        if s.hasPrefix("git@"), let colonIdx = s.firstIndex(of: ":") {
            let host = String(s[s.index(s.startIndex, offsetBy: 4)..<colonIdx])
            guard host == "github.com" || host.hasSuffix(".github.com") else { return nil }
            var path = String(s[s.index(after: colonIdx)...])
            if path.hasSuffix(".git") { path = String(path.dropLast(4)) }
            return URL(string: "https://github.com/\(path)")
        }

        // HTTPS format: https://<host>/owner/repo[.git]
        // Accept any host ending in "github.com".
        guard var components = URLComponents(string: s),
              let host = components.host,
              host == "github.com" || host.hasSuffix(".github.com") else { return nil }

        var path = components.path
        if path.hasSuffix(".git") { path = String(path.dropLast(4)) }
        components.path = path
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// Returns the commit page URL: `<repoWebURL>/commit/<fullSHA>`
    public static func commitURL(repoWebURL: URL, sha: String) -> URL {
        repoWebURL.appendingPathComponent("commit").appendingPathComponent(sha)
    }
}
