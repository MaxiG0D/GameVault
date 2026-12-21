import SwiftData
import SwiftUI

struct TimelineView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var selectedYear: Int? = Calendar.current.component(.year, from: .now)

    private var availableYears: [Int] {
        var years = Set<Int>()
        let current = Calendar.current.component(.year, from: .now)
        years.insert(current)
        for game in allGames {
            years.formUnion(game.allActivityYears())
        }
        return years.sorted(by: >)
    }

    private var timelineEntries: [(game: GameEntry, date: Date)] {
        let calendar = Calendar.current
        if let year = selectedYear {
            return allGames.compactMap { game in
                guard let date = game.activityDate(inYear: year, calendar: calendar) else { return nil }
                return (game, date)
            }
            .sorted { $0.date > $1.date }
        } else {
            return allGames.compactMap { game in
                let date = game.finishedAt ?? game.lastPlayedAt ?? game.startedAt
                guard let date else { return nil }
                return (game, date)
            }
            .sorted { $0.date > $1.date }
        }
    }

    private var finishedCount: Int {
        let calendar = Calendar.current
        if let year = selectedYear {
            return allGames.filter {
                $0.status == .completed && $0.finishedAt.map { calendar.component(.year, from: $0) == year } == true
            }.count
        }
        return allGames.filter { $0.status == .completed }.count
    }

    private var playedCount: Int {
        timelineEntries.count
    }

    private var totalHoursText: String {
        let calendar = Calendar.current
        let totalSeconds: Int
        if let year = selectedYear {
            let matchingIDs = Set(timelineEntries.map(\.game.id))
            totalSeconds = allGames.filter { matchingIDs.contains($0.id) }.reduce(0) { sum, game in
                let sessionSum = (game.sessions ?? [])
                    .filter { calendar.component(.year, from: $0.date) == year }
                    .reduce(0) { $0 + $1.durationSeconds }
                let adjustment = game.manualPlaytimeAdjustmentSeconds
                if let finished = game.finishedAt, calendar.component(.year, from: finished) == year {
                    return sum + max(0, adjustment) + sessionSum
                }
                if game.sessions?.isEmpty == true,
                   let started = game.startedAt,
                   calendar.component(.year, from: started) == year {
                    return sum + game.totalPlaytimeSeconds
                }
                return sum + sessionSum
            }
        } else {
            totalSeconds = allGames.reduce(0) { $0 + $1.totalPlaytimeSeconds }
        }
        return DurationFormatter.hoursCompact(seconds: totalSeconds)
    }

    private var averageRatingText: String {
        let ratings = timelineEntries.compactMap(\.game.rating)
        guard !ratings.isEmpty else { return "—" }
        let avg = Double(ratings.reduce(0, +)) / Double(ratings.count)
        return String(format: "%.1f", avg)
    }

    private var groupedByMonth: [(key: String, entries: [(game: GameEntry, date: Date)])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: timelineEntries) { item -> Date in
            let comps = calendar.dateComponents([.year, .month], from: item.date)
            return calendar.date(from: comps) ?? item.date
        }
        return grouped
            .sorted { $0.key > $1.key }
            .map { monthDate, items in
                let title: String
                if selectedYear == nil {
                    title = monthDate.formatted(.dateTime.month(.wide).year())
                } else {
                    title = monthDate.formatted(.dateTime.month(.wide))
                }
                return (key: title, entries: items.sorted { $0.date > $1.date })
            }
    }

    var body: some View {
        @Bindable var coordinator = coordinator

        AdaptiveGameSplit(selectedGameID: $coordinator.selectedGameID, allGames: allGames) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    yearPicker
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 12)

                    summaryStrip
                        .padding(.horizontal, 20)

                    if groupedByMonth.isEmpty {
                        ContentUnavailableView(
                            "No Activity Yet",
                            systemImage: "calendar",
                            description: Text("Log a session or complete a game to see it here.")
                        )
                        .padding(.top, 48)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(groupedByMonth, id: \.key) { section in
                                Text(section.key)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 20)
                                    .padding(.top, 18)
                                    .padding(.bottom, 6)

                                ForEach(section.entries, id: \.game.id) { entry in
                                    timelineRow(game: entry.game, date: entry.date)
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            coordinator.selectedGameID = entry.game.id
                                        }

                                    if entry.game.id != section.entries.last?.game.id {
                                        Divider()
                                            .padding(.leading, 72)
                                    }
                                }
                            }
                        }
                        .padding(.bottom, 28)
                    }
                }
            }
            .background(Color.gvBackground)
            .navigationTitle(selectedYear.map(String.init) ?? "All Time")
        }
    }

    private var yearPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(availableYears, id: \.self) { year in
                    yearPill(label: String(year), isActive: selectedYear == year) {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            selectedYear = year
                        }
                    }
                }
                yearPill(label: "All", isActive: selectedYear == nil) {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        selectedYear = nil
                    }
                }
            }
        }
    }

    private func yearPill(label: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(isActive ? Color.gvBackground : Color.secondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Capsule().fill(isActive ? Color.primary : Color.clear))
                .overlay(Capsule().strokeBorder(isActive ? Color.primary : Color.gvBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var summaryStrip: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                metricCell(value: "\(finishedCount)", label: "Finished")
                metricCell(value: "\(playedCount)", label: "Played")
                metricCell(value: totalHoursText, label: "Hours")
                metricCell(value: averageRatingText, label: "Avg / 10")
            }
            .padding(.vertical, 12)
            Divider()
        }
    }

    private func metricCell(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func timelineRow(game: GameEntry, date: Date) -> some View {
        let isSelected = coordinator.selectedGameID == game.id
        return HStack(alignment: .top, spacing: 12) {
            CoverPosterView(title: game.title, urlString: game.coverURLString, width: 40, cornerRadius: 5)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(game.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    if let rating = game.rating {
                        Text("\(rating) / 10")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                }

                Text(rowSubtitle(for: game, date: date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                if !game.reviewText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(game.reviewText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 20)
        .background(isSelected ? Color.gvSecondaryBackground : Color.clear)
    }

    private func rowSubtitle(for game: GameEntry, date: Date) -> String {
        var parts: [String] = []
        if !game.platform.isEmpty { parts.append(game.platform) }
        if game.totalPlaytimeSeconds > 0 {
            parts.append(DurationFormatter.hoursCompact(seconds: game.totalPlaytimeSeconds))
        }
        parts.append(DurationFormatter.shortDay(from: date))
        return parts.joined(separator: " · ")
    }
}
