import Foundation

enum GameStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case playing
    case queued
    case onHold
    case completed
    case dropped

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .playing: "Playing"
        case .queued: "Queued"
        case .onHold: "On Hold"
        case .completed: "Completed"
        case .dropped: "Dropped"
        }
    }

    var systemImage: String {
        switch self {
        case .playing: "play.fill"
        case .queued: "list.bullet"
        case .onHold: "pause.fill"
        case .completed: "checkmark"
        case .dropped: "xmark"
        }
    }

    var sortPriority: Int {
        switch self {
        case .playing: 0
        case .queued: 1
        case .onHold: 2
        case .completed: 3
        case .dropped: 4
        }
    }
}
