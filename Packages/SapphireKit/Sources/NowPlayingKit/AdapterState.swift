import Foundation

/// The output of `mediaremote-adapter stream --micros`, folded into the current state.
///
/// Each line is `{"type":"data","diff":Bool,"payload":{…}}`. A diff payload carries only the keys that
/// changed, and a key set to `null` has gone away. An empty full payload means nothing is playing.
struct AdapterState {
    private(set) var payload: [String: Any] = [:]
    /// Decoded once when it changes, not on every update: it's often hundreds of kilobytes of base64.
    private(set) var artworkData: Data?

    mutating func apply(_ line: Data) throws {
        guard let object = try JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "data",
              let update = object["payload"] as? [String: Any]
        else { throw AdapterStateError.unexpectedLine }

        if object["diff"] as? Bool != true {
            payload = [:]
            artworkData = nil
        }
        for (key, value) in update {
            if key == "artworkData" {
                artworkData = (value as? String).flatMap { Data(base64Encoded: $0) }
            } else {
                payload[key] = value is NSNull ? nil : value
            }
        }
    }

    /// `receivedAt` stands in for the sample time when the player doesn't report one.
    /// MediaRemote's SeekToPlaybackPosition command.
    static let seekToPlaybackPositionID = 24

    func snapshot(receivedAt: Date) -> NowPlayingSnapshot? {
        guard let title = string("title") else { return nil }
        let playing = payload["playing"] as? Bool ?? false
        let rate = number("playbackRate").flatMap { $0 > 0 ? $0 : nil } ?? 1
        return NowPlayingSnapshot(
            title: title,
            artist: string("artist"),
            album: string("album"),
            artworkData: artworkData,
            duration: seconds("durationMicros").flatMap { $0 > 0 ? $0 : nil },
            elapsed: seconds("elapsedTimeMicros"),
            sampledAt: seconds("timestampEpochMicros").map(Date.init(timeIntervalSince1970:)) ?? receivedAt,
            playbackRate: playing ? rate : 0,
            // Browsers play through a helper such as com.apple.WebKit.GPU; the parent is the app people know.
            sourceBundleID: string("parentApplicationBundleIdentifier") ?? string("bundleIdentifier"),
            supportedCommands: Set(enabledCommandIDs.compactMap(PlaybackCommand.init(mediaRemoteID:))),
            canSeek: enabledCommandIDs.contains(Self.seekToPlaybackPositionID),
            mediaType: mediaType,
            itemID: string("contentItemIdentifier")
        )
    }

    /// MediaRemote's `kMRMediaRemoteNowPlayingInfoTypeAudio` or `…TypeVideo`, as checked on macOS 27.2.
    private var mediaType: NowPlayingSnapshot.MediaType? {
        switch string("mediaType") {
        case let type? where type.hasSuffix("TypeVideo"): .video
        case let type? where type.hasSuffix("TypeAudio"): .audio
        default: nil
        }
    }

    /// What the player reports, without any values, so it's safe to log.
    var summary: String {
        var fields = payload.keys.sorted()
        if let artworkData { fields.append("artwork (\(artworkData.count / 1024) KB)") }
        let commands = (payload["supportedCommands"] as? [[String: Any]] ?? [])
            .filter { $0["enabled"] as? Bool != false }
            .map { $0["name"] as? String ?? "#\($0["id"] ?? "?")" }
        return "fields: \(fields.joined(separator: ", ")); commands: \(commands.joined(separator: ", "))"
    }

    private var enabledCommandIDs: [Int] {
        (payload["supportedCommands"] as? [[String: Any]] ?? [])
            .filter { $0["enabled"] as? Bool != false }
            .compactMap { $0["id"] as? Int }
    }

    private func string(_ key: String) -> String? {
        guard let value = payload[key] as? String, !value.isEmpty else { return nil }
        return value
    }

    private func number(_ key: String) -> Double? {
        (payload[key] as? NSNumber)?.doubleValue
    }

    private func seconds(_ microsecondsKey: String) -> TimeInterval? {
        number(microsecondsKey).map { $0 / 1_000_000 }
    }
}

enum AdapterStateError: Error {
    case unexpectedLine
}

extension PlaybackCommand {
    /// MediaRemote's `MRCommand` values, which the adapter's `send` takes.
    var mediaRemoteID: Int {
        switch self {
        case .play: 0
        case .pause: 1
        case .togglePlayPause: 2
        case .nextTrack: 4
        case .previousTrack: 5
        }
    }

    init?(mediaRemoteID: Int) {
        guard let command = Self.allCases.first(where: { $0.mediaRemoteID == mediaRemoteID }) else { return nil }
        self = command
    }
}
