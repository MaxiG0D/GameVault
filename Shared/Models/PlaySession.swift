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
