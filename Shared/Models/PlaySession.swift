import Foundation
import SwiftData

@Model
final class PlaySession {
    var id: UUID = UUID()
    var date: Date = Date.now
    var durationSeconds: Int = 0
    var note: String = ""
    var createdAt: Date = Date.now
    var game: GameEntry?

    init(
        id: UUID = UUID(),
        date: Date = .now,
        durationSeconds: Int = 0,
        note: String = "",
        createdAt: Date = .now,
        game: GameEntry? = nil
    ) {
        self.id = id
        self.date = date
        self.durationSeconds = max(0, durationSeconds)
        self.note = note
        self.createdAt = createdAt
        self.game = game
    }
}

/// The sessions of one calendar day, listed as one entry.
struct SessionDay: Identifiable {
    /// The start of the day.
    let id: Date
    var sessions: [PlaySession]

    var durationSeconds: Int { sessions.reduce(0) { $0 + $1.durationSeconds } }

    var notes: String { sessions.map(\.trimmedNote).filter { !$0.isEmpty }.joined(separator: " · ") }
}

extension PlaySession {
    var trimmedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Array where Element == PlaySession {
    /// Groups by day, keeping the order the sessions come in.
    func groupedByDay(calendar: Calendar = .current) -> [SessionDay] {
        var days: [SessionDay] = []
        var indices: [Date: Int] = [:]
        for session in self {
            let day = calendar.startOfDay(for: session.date)
            if let index = indices[day] {
                days[index].sessions.append(session)
            } else {
                indices[day] = days.count
                days.append(SessionDay(id: day, sessions: [session]))
            }
        }
        return days
    }
}
