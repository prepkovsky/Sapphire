import Foundation

/// Lyrics with a start time for each line.
public struct SyncedLyrics: Hashable, Sendable {
    public struct Line: Hashable, Sendable {
        public var time: TimeInterval
        /// Empty during instrumental parts.
        public var text: String

        public init(time: TimeInterval, text: String) {
            self.time = time
            self.text = text
        }
    }

    public let lines: [Line]

    public init?(lines: [Line]) {
        guard !lines.isEmpty else { return nil }
        self.lines = lines.sorted { $0.time < $1.time }
    }

    /// Reads LRC text: `[mm:ss.xx] words`. A line can carry several timestamps; other tags, such as `[ar:…]`,
    /// are ignored. `nil` if there are no timed lines.
    public init?(lrc: String) {
        var lines: [Line] = []
        for rawLine in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(rawLine)
            var times: [TimeInterval] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let parts = rest[rest.index(after: rest.startIndex)..<close].split(separator: ":")
                if parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) {
                    times.append(minutes * 60 + seconds)
                }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { Line(time: $0, text: text) }
        }
        self.init(lines: lines)
    }

    /// The line being sung at `position`; `nil` before the first one.
    public func index(at position: TimeInterval) -> Int? {
        lines.lastIndex { $0.time <= position }
    }
}

/// Finds synced lyrics for a track.
public protocol LyricsSource: Sendable {
    /// `nil` when there are none.
    func lyrics(title: String, artist: String?, album: String?, duration: TimeInterval?) async throws -> SyncedLyrics?
}

/// [LRCLIB](https://lrclib.net): free, open, and without an account. Each lookup sends the track's title, artist,
/// album and length to LRCLIB, which is why lyrics are something people turn on.
public struct LRCLibLyricsSource: LyricsSource {
    private let userAgent: String
    private let session: URLSession

    /// LRCLIB asks apps to name themselves in `userAgent`, with a version and a link.
    public init(userAgent: String, session: URLSession = .shared) {
        self.userAgent = userAgent
        self.session = session
    }

    public func lyrics(title: String, artist: String?, album: String?, duration: TimeInterval?) async throws -> SyncedLyrics? {
        var query = [URLQueryItem(name: "track_name", value: title)]
        if let artist { query.append(URLQueryItem(name: "artist_name", value: artist)) }
        // The exact match needs all four; otherwise, or if it finds nothing, search.
        if artist != nil, let album, let duration {
            let exact = query + [URLQueryItem(name: "album_name", value: album),
                                 URLQueryItem(name: "duration", value: String(Int(duration.rounded())))]
            if let track: Track = try await request("get", exact), let lrc = track.syncedLyrics,
               let lyrics = SyncedLyrics(lrc: lrc) {
                return lyrics
            }
        }
        let results: [Track] = try await request("search", query) ?? []
        return results.lazy.compactMap { $0.syncedLyrics.flatMap(SyncedLyrics.init(lrc:)) }.first
    }

    private struct Track: Decodable {
        let syncedLyrics: String?
    }

    private func request<Result: Decodable>(_ endpoint: String, _ query: [URLQueryItem]) async throws -> Result? {
        var components = URLComponents(string: "https://lrclib.net/api/\(endpoint)")
        components?.queryItems = query
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }
        return try JSONDecoder().decode(Result.self, from: data)
    }
}
