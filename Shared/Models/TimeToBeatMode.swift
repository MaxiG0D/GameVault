import Foundation

enum TimeToBeatMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case hastily
    case normally
    case completely

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .hastily: "Hastily"
        case .normally: "Normally"
        case .completely: "100%"
        }
    }
}
