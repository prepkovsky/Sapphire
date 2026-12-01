/// How much a widget reveals on the lock screen, where anyone at the Mac can see it.
public enum PrivacyLevel: String, Codable, CaseIterable, Sendable {
    case full
    /// A summary without personal details, such as "3 events today".
    case redacted
    case hidden
}
