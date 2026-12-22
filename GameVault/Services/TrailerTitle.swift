import Foundation

/// Cuts a video's name down to what sets it apart: "Fable - Official Announce Trailer" becomes "Announcement".
enum TrailerTitle {
    static let generic = "Trailer"
    private static let maxLength = 26

    private static var keywords: Regex<Substring> {
        /trailer|teaser|gameplay|cinematic|overview|story/.ignoresCase()
    }
    private static var events: Regex<Substring> {
        /game awards|summer game fest|sgf|showcase|gamescom|state of play|direct|gaming show|spotlight|initiative|indie world|fgs|opening night/
            .ignoresCase()
    }
    /// Says nothing about the trailer itself. Platforms never show in the app.
    private static var filler: Regex<Substring> {
        /\b(?:official|exclusive|new|ps ?[345](?: games)?|playstation(?: [345])?|xbox(?: (?:one|series x|game pass))?|steam|pc|nintendo|switch(?: 2)?|4k|trailer|video)\b/
            .ignoresCase()
    }

    /// The name IGDB gives, for when YouTube's isn't known.
    static func short(igdbName: String) -> String {
        let name = igdbName.replacing(/\btrailer\b/.ignoresCase(), with: "")
        return tidy(name) ?? generic
    }

    static func short(youTubeTitle: String, game: String, igdbName: String) -> String {
        var title = youTubeTitle
            .replacing(/[‘’]/, with: "'")
            .replacing(/[®™“”"]/, with: "")
            .replacing(/\[.*?\]|\(.*?\)|（.*?）/, with: "")
        let words = game.split { !$0.isLetter && !$0.isNumber }.map { NSRegularExpression.escapedPattern(for: String($0)) }
        if !words.isEmpty,
           let range = title.range(of: words.joined(separator: "[^\\p{L}\\p{N}]*"), options: [.regularExpression, .caseInsensitive]) {
            title.replaceSubrange(range, with: "|")
        }

        let parts = title
            .split(separator: #/[|–—]|\s-\s|:\s/#)
            .map { $0.replacing(/\s(from|at)\s.*$/.ignoresCase(), with: "").replacing(/^\s*state of play\s/.ignoresCase(), with: "") }
        let telling = parts.filter { $0.contains(keywords) }
        let candidates = telling.isEmpty ? parts.filter { !$0.contains(events) } : telling
        for candidate in candidates {
            if let short = tidy(String(candidate.replacing(filler, with: " "))), short.count <= maxLength { return short }
        }
        return short(igdbName: igdbName)
    }

    private static func tidy(_ text: String) -> String? {
        let trimmed = text
            .replacing(/\s+/, with: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–—:|,.&/'"))
        guard !trimmed.isEmpty else { return nil }
        if trimmed.allSatisfy(\.isNumber) { return "\(generic) \(trimmed)" }
        guard trimmed.contains(/[A-Za-z]/), !trimmed.lowercased().hasPrefix("and ") else { return nil }
        switch trimmed.lowercased() {
        case "announce", "announcement": return "Announcement"
        case "game": return nil
        default: break
        }
        return trimmed.split(separator: " ").enumerated().map { index, word in
            index == 0 || word.count > 3 ? word.prefix(1).uppercased() + word.dropFirst() : String(word)
        }.joined(separator: " ")
    }
}
