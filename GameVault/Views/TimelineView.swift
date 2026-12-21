import SwiftData
import SwiftUI

struct TimelineView: View {
    private struct TimelineEntry: Identifiable {
        let game: GameEntry
        let date: Date
        var id: UUID { game.id }
    }

    private struct TimelineMonthSection: Identifiable {
        let id: Date
        let monthDate: Date
        let title: String
        let yearGutterLabel: String?
        let entries: [TimelineEntry]
    }

    private struct MonthBucket: Identifiable {
        let month: Int
        let count: Int
        let completedCount: Int
        var id: Int { month }
    }

    private struct YearBucket: Identifiable {
        let year: Int
        let count: Int
        let completedCount: Int
        var id: Int { year }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var selectedYear: Int? = Calendar.current.component(.year, from: .now)
    @State private var selectedMonth: Int? = nil

    private var availableYears: [Int] {
        var years = Set<Int>()
        let current = Calendar.current.component(.year, from: .now)
        years.insert(current)
        for game in allGames {
            years.formUnion(game.allActivityYears())
        }
        return years.sorted(by: >)
    }

    private var timelineEntries: [TimelineEntry] {
        let calendar = Calendar.current
        if let year = selectedYear {
            return allGames.compactMap { game in
                guard let date = game.activityDate(inYear: year, calendar: calendar) else { return nil }
                return TimelineEntry(game: game, date: date)
            }
            .sorted { $0.date > $1.date }
        } else {
            return allGames.compactMap { game in
                let date = game.finishedAt ?? game.lastPlayedAt ?? game.startedAt
                guard let date else { return nil }
                return TimelineEntry(game: game, date: date)
            }
            .sorted { $0.date > $1.date }
        }
    }

    private func visibleEntries(from entries: [TimelineEntry]) -> [TimelineEntry] {
        guard let selectedMonth else { return entries }
        let calendar = Calendar.current
        return entries.filter { calendar.component(.month, from: $0.date) == selectedMonth }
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

    private func totalHoursText(for entries: [TimelineEntry]) -> String {
        let calendar = Calendar.current
        let totalSeconds: Int
        if let year = selectedYear {
            let matchingIDs = Set(entries.map(\.game.id))
            totalSeconds = allGames.filter { matchingIDs.contains($0.id) }.reduce(0) { sum, game in
                let sessionSum = (game.sessions ?? [])
                    .filter { calendar.component(.year, from: $0.date) == year }
                    .reduce(0) { $0 + $1.durationSeconds }
                let adjustment = game.manualPlaytimeAdjustmentSeconds
                if let finished = game.finishedAt, calendar.component(.year, from: finished) == year {
                    return sum + max(0, adjustment) + sessionSum
                }
                if game.finishedAt == nil,
                   let activeDate = game.lastPlayedAt ?? game.startedAt,
                   calendar.component(.year, from: activeDate) == year {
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

    private func averageRatingText(for entries: [TimelineEntry]) -> String {
        let ratings = entries.compactMap(\.game.rating)
        guard !ratings.isEmpty else { return "—" }
        let avg = Double(ratings.reduce(0, +)) / Double(ratings.count)
        return String(format: "%.1f", avg)
    }

    private func monthlyBuckets(from entries: [TimelineEntry]) -> [MonthBucket] {
        let calendar = Calendar.current
        return (1...12).map { month in
            let matches = entries.filter { calendar.component(.month, from: $0.date) == month }
            let completed = matches.filter { $0.game.status == .completed }.count
            return MonthBucket(month: month, count: matches.count, completedCount: completed)
        }
    }

    private func yearlyBuckets(from years: [Int]) -> [YearBucket] {
        let calendar = Calendar.current
        let ascendingYears = Array(years.reversed())
        return ascendingYears.map { year in
            let matches = allGames.filter { $0.activityDate(inYear: year, calendar: calendar) != nil }
            let completed = matches.filter {
                $0.status == .completed && $0.finishedAt.map { calendar.component(.year, from: $0) == year } == true
            }.count
            return YearBucket(year: year, count: matches.count, completedCount: completed)
        }
    }

    private func topRatedEntries(from entries: [TimelineEntry]) -> [TimelineEntry] {
        entries
            .filter { $0.game.rating != nil }
            .sorted { lhs, rhs in
                let lRating = lhs.game.rating ?? 0
                let rRating = rhs.game.rating ?? 0
                if lRating != rRating { return lRating > rRating }
                let lCompleted = lhs.game.status == .completed
                let rCompleted = rhs.game.status == .completed
                if lCompleted != rCompleted { return lCompleted }
                return lhs.game.totalPlaytimeSeconds > rhs.game.totalPlaytimeSeconds
            }
            .prefix(8)
            .map { $0 }
    }

    private func groupedByMonth(from entries: [TimelineEntry]) -> [TimelineMonthSection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: visibleEntries(from: entries)) { item -> Date in
            let comps = calendar.dateComponents([.year, .month], from: item.date)
            return calendar.date(from: comps) ?? item.date
        }
        var lastYear: Int?
        return grouped
            .sorted { $0.key > $1.key }
            .map { monthDate, items in
                let year = calendar.component(.year, from: monthDate)
                let showYearLabel = selectedYear == nil && year != lastYear
                lastYear = year
                let title = monthDate.formatted(.dateTime.month(.wide))
                return TimelineMonthSection(
                    id: monthDate,
                    monthDate: monthDate,
                    title: selectedYear == nil ? monthDate.formatted(.dateTime.month(.wide).year()) : title,
                    yearGutterLabel: showYearLabel ? String(year) : nil,
                    entries: items.sorted { $0.date > $1.date }
                )
            }
    }

    var body: some View {
        @Bindable var coordinator = coordinator
        let years = availableYears
        let entries = timelineEntries
        let topRated = topRatedEntries(from: entries)

        AdaptiveGameSplit(selectedGameID: $coordinator.selectedGameID, allGames: allGames) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    yearPicker(years: years)
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 12)

                    summaryStrip(entries: entries)
                        .padding(.horizontal, 20)

                    if entries.isEmpty {
                        ContentUnavailableView(
                            "No Activity Yet",
                            systemImage: "calendar",
                            description: Text("Log a session or complete a game to see it here.")
                        )
                        .padding(.top, 48)
                    } else {
                        activityChartSection(entries: entries, years: years)

                        if selectedMonth == nil && topRated.count >= 2 {
                            highlightsSection(entries: topRated)
                        }

                        timelineSection(entries: entries)
                    }
                }
            }
            .background(Color.gvBackground)
            .gvTabTitle(selectedYear.map(String.init) ?? "All Time")
        }
    }

    private func yearPicker(years: [Int]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(years, id: \.self) { year in
                    yearPill(label: String(year), isActive: selectedYear == year) {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            selectedYear = year
                            selectedMonth = nil
                        }
                    }
                }
                yearPill(label: "All", isActive: selectedYear == nil) {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        selectedYear = nil
                        selectedMonth = nil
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

    private func summaryStrip(entries: [TimelineEntry]) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                metricCell(value: "\(finishedCount)", label: "Finished")
                metricCell(value: "\(entries.count)", label: "Played")
                metricCell(value: totalHoursText(for: entries), label: "Hours")
                metricCell(value: averageRatingText(for: entries), label: "Avg / 10")
            }
            .padding(.vertical, 14)
            Divider()
        }
    }

    private func metricCell(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func activityChartSection(entries: [TimelineEntry], years: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if selectedYear != nil {
                monthlyActivityChart(entries: entries)
            } else {
                yearlyActivityChart(years: years)
            }
            Divider()
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    private func monthlyActivityChart(entries: [TimelineEntry]) -> some View {
        let buckets = monthlyBuckets(from: entries)
        let maxCount = max(1, buckets.map(\.count).max() ?? 1)
        let activeMonths = buckets.filter { $0.count > 0 }.count
        let symbols = Calendar.current.veryShortMonthSymbols

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(selectedMonth.map(monthName(for:)) ?? "Monthly Activity")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if selectedMonth != nil {
                    Button("Show All") {
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            selectedMonth = nil
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                } else {
                    Text("\(activeMonths) active \(activeMonths == 1 ? "month" : "months")")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }

            HStack(alignment: .bottom, spacing: 5) {
                ForEach(buckets) { bucket in
                    let isSelected = selectedMonth == bucket.month
                    let barHeight: CGFloat = bucket.count > 0
                        ? max(8, 40 * CGFloat(bucket.count) / CGFloat(maxCount))
                        : 3
                    let symbol = bucket.month - 1 < symbols.count ? symbols[bucket.month - 1] : ""

                    Button {
                        guard bucket.count > 0 else { return }
                        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                            selectedMonth = isSelected ? nil : bucket.month
                        }
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(monthlyBarColor(bucket: bucket, isSelected: isSelected))
                                .frame(width: 12, height: barHeight)
                                .frame(maxWidth: .infinity, minHeight: 40, alignment: .bottom)

                            Text(symbol)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(
                                    isSelected
                                        ? Color.accentColor
                                        : (bucket.count > 0 ? Color.secondary : Color.primary.opacity(0.28))
                                )
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(monthName(for: bucket.month)), \(bucket.count) \(bucket.count == 1 ? "game" : "games")")
                }
            }
            .padding(.bottom, 14)
            .animation(Motion.resolve(Motion.progress, reduceMotion: reduceMotion), value: selectedYear)
            .animation(Motion.resolve(Motion.progress, reduceMotion: reduceMotion), value: selectedMonth)
        }
    }

    private func monthlyBarColor(bucket: MonthBucket, isSelected: Bool) -> Color {
        if isSelected {
            return Color.accentColor
        }
        if selectedMonth != nil {
            return Color.primary.opacity(bucket.count > 0 ? 0.20 : 0.08)
        }
        if bucket.completedCount > 0 {
            return Color.accentColor
        }
        if bucket.count > 0 {
            return Color.primary.opacity(0.45)
        }
        return Color.gvTrack
    }

    private func yearlyActivityChart(years: [Int]) -> some View {
        let buckets = yearlyBuckets(from: years)
        let maxCount = max(1, buckets.map(\.count).max() ?? 1)
        let useShortLabel = buckets.count > 6
        let needsHorizontalScroll = buckets.count > 8

        let barsRow = HStack(alignment: .bottom, spacing: 8) {
            ForEach(buckets) { bucket in
                let barHeight: CGFloat = bucket.count > 0
                    ? max(8, 40 * CGFloat(bucket.count) / CGFloat(maxCount))
                    : 3
                let label = useShortLabel
                    ? String(format: "'%02d", bucket.year % 100)
                    : String(bucket.year)

                Button {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                        selectedYear = bucket.year
                        selectedMonth = nil
                    }
                } label: {
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(
                                bucket.completedCount > 0
                                    ? Color.accentColor
                                    : (bucket.count > 0 ? Color.primary.opacity(0.45) : Color.gvTrack)
                            )
                            .frame(width: 14, height: barHeight)
                            .frame(maxWidth: needsHorizontalScroll ? nil : .infinity, minHeight: 40, alignment: .bottom)

                        Text(label)
                            .font(.system(size: 10, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(bucket.count > 0 ? Color.secondary : Color.primary.opacity(0.28))
                    }
                    .frame(minWidth: needsHorizontalScroll ? 34 : nil)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(bucket.year), \(bucket.count) \(bucket.count == 1 ? "game" : "games")")
            }
        }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Activity by Year")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(years.count) \(years.count == 1 ? "year" : "years")")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }

            if needsHorizontalScroll {
                ScrollView(.horizontal, showsIndicators: false) {
                    barsRow
                }
                .defaultScrollAnchor(.trailing)
                .padding(.bottom, 14)
            } else {
                barsRow
                    .padding(.bottom, 14)
            }
        }
    }

    private func highlightsSection(entries: [TimelineEntry]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text("Top Rated")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Best of \(selectedYear.map(String.init) ?? "All Time")")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(entries) { entry in
                        let isSelected = coordinator.selectedGameID == entry.game.id
                        Button {
                            coordinator.selectedGameID = entry.game.id
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                CoverPosterView(
                                    title: entry.game.title,
                                    urlString: entry.game.coverURLString,
                                    width: 68,
                                    cornerRadius: 7
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                                )

                                Text(entry.game.title)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                if let rating = entry.game.rating {
                                    HStack(spacing: 3) {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 8.5))
                                            .foregroundStyle(Color.gvStar)
                                        Text("\(rating)/10")
                                            .font(.caption2.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .frame(width: 68, alignment: .leading)
                        }
                        .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
                    }
                }
                .padding(.horizontal, 20)
            }

            Divider()
                .padding(.horizontal, 20)
                .padding(.top, 3)
        }
        .padding(.top, 16)
    }

    private func timelineSection(entries: [TimelineEntry]) -> some View {
        let sections = groupedByMonth(from: entries)
        let lastSectionID = sections.last?.id
        let lastEntryID = sections.last?.entries.last?.id

        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(sections) { section in
                monthMilestoneRow(
                    section: section,
                    isFirstSection: section.id == sections.first?.id
                )

                ForEach(section.entries) { entry in
                    timelineEventRow(
                        game: entry.game,
                        date: entry.date,
                        isVeryLastEntry: section.id == lastSectionID && entry.id == lastEntryID
                    )
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 32)
    }

    private func monthMilestoneRow(section: TimelineMonthSection, isFirstSection: Bool) -> some View {
        HStack(alignment: .center, spacing: 0) {
            Group {
                if let yearLabel = section.yearGutterLabel {
                    Text(yearLabel)
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                } else {
                    Color.clear
                }
            }
            .frame(width: 34, alignment: .trailing)

            ZStack {
                Circle()
                    .fill(Color.gvBackground)
                    .frame(width: 11, height: 11)
                Circle()
                    .strokeBorder(Color.primary.opacity(0.55), lineWidth: 2)
                    .frame(width: 11, height: 11)
            }
            .frame(width: 22)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(section.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                Text(monthSummary(for: section.entries))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.leading, 8)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(alignment: .leading) {
            VStack(spacing: 0) {
                (isFirstSection ? Color.clear : Color.gvSeparator.opacity(0.55))
                    .frame(width: 2)
                Color.gvSeparator.opacity(0.55)
                    .frame(width: 2)
            }
            .padding(.leading, 44)
        }
    }

    private func timelineEventRow(game: GameEntry, date: Date, isVeryLastEntry: Bool) -> some View {
        let isSelected = coordinator.selectedGameID == game.id
        let dayNumber = Calendar.current.component(.day, from: date)
        let monthAbbrev = date.formatted(.dateTime.month(.abbreviated)).uppercased()
        let meta = rowMeta(for: game)
        let trimmedReview = game.reviewText.trimmingCharacters(in: .whitespacesAndNewlines)
        let motionReduced = reduceMotion

        return HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(dayNumber)")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(monthAbbrev)
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 34, alignment: .trailing)
            .padding(.top, 14)

            statusNode(for: game.status)
                .scaleEffect(isSelected && !reduceMotion ? 1.2 : 1.0)
                .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: isSelected)
                .frame(width: 22)
                .padding(.top, 19)

            HStack(alignment: .top, spacing: 11) {
                CoverPosterView(title: game.title, urlString: game.coverURLString, width: 54, cornerRadius: 7)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(game.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        statusCue(for: game.status)
                    }

                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    if let rating = game.rating {
                        HStack(spacing: 5) {
                            ReadOnlyStarsView(rating: rating, starSize: 9, spacing: 1.5)
                            Text("\(rating)/10")
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !trimmedReview.isEmpty {
                        Text(trimmedReview)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineSpacing(2.5)
                            .lineLimit(3)
                            .padding(.leading, 8)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.18))
                                    .frame(width: 2)
                            }
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 9)
            .background(
                isSelected ? Color.gvSecondaryBackground : Color.clear,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .padding(.vertical, 4)
            .padding(.leading, 6)
            .scrollTransition(.interactive, axis: .vertical) { content, phase in
                content
                    .opacity(motionReduced || phase.isIdentity ? 1.0 : 0.86)
                    .scaleEffect(motionReduced || phase.isIdentity ? 1.0 : 0.985, anchor: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                coordinator.selectedGameID = game.id
            }
        }
        .background(alignment: .leading) {
            VStack(spacing: 0) {
                Color.gvSeparator.opacity(0.55)
                    .frame(width: 2, height: 26)
                (isVeryLastEntry ? Color.clear : Color.gvSeparator.opacity(0.55))
                    .frame(width: 2)
            }
            .padding(.leading, 44)
        }
    }

    private func statusNode(for status: GameStatus) -> some View {
        ZStack {
            Circle()
                .fill(Color.gvBackground)
                .frame(width: 14, height: 14)

            switch status {
            case .completed:
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 10, height: 10)
            case .playing:
                ZStack {
                    Circle()
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .frame(width: 10, height: 10)
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 4, height: 4)
                }
            case .onHold:
                Circle()
                    .strokeBorder(Color.secondary, lineWidth: 1.75)
                    .frame(width: 10, height: 10)
            case .dropped, .queued:
                Circle()
                    .fill(Color.secondary.opacity(0.5))
                    .frame(width: 8, height: 8)
            }
        }
    }

    @ViewBuilder
    private func statusCue(for status: GameStatus) -> some View {
        switch status {
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel("Completed")
        case .playing:
            Text("Playing")
                .font(.caption2.weight(.medium))
                .foregroundStyle(Color.accentColor)
        case .onHold:
            Text("On Hold")
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .dropped:
            Text("Dropped")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        case .queued:
            EmptyView()
        }
    }

    private func monthSummary(for entries: [TimelineEntry]) -> String {
        let finished = entries.filter { $0.game.status == .completed }.count
        let totalSeconds = entries.reduce(0) { $0 + $1.game.totalPlaytimeSeconds }
        var parts: [String] = []
        if finished > 0 {
            parts.append("\(finished) finished")
        } else {
            parts.append(entries.count == 1 ? "1 game" : "\(entries.count) games")
        }
        if totalSeconds > 0 {
            parts.append(DurationFormatter.hoursCompact(seconds: totalSeconds))
        }
        return parts.joined(separator: " · ")
    }

    private func monthName(for month: Int) -> String {
        let symbols = Calendar.current.monthSymbols
        guard month >= 1 && month <= symbols.count else { return "" }
        return symbols[month - 1]
    }

    private func rowMeta(for game: GameEntry) -> String {
        var parts: [String] = []
        if !game.platform.isEmpty { parts.append(game.platform) }
        if game.totalPlaytimeSeconds > 0 {
            parts.append(DurationFormatter.hoursCompact(seconds: game.totalPlaytimeSeconds))
        }
        return parts.joined(separator: " · ")
    }
}
