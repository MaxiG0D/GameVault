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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AppCoordinator.self) private var coordinator
    @Query private var allGames: [GameEntry]

    @State private var selectedGameID: UUID?
    @State private var selectedYear: Int? = Calendar.current.component(.year, from: .now)
    @State private var selectedMonth: Int? = nil
    @State private var scrollPosition = ScrollPosition(edge: .top)

    private var isExpandedCanvas: Bool {
        #if os(macOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    /// A game with no time played stays off the Timeline, including its counts and year pills,
    /// unless it was marked Completed.
    private var playedGames: [GameEntry] {
        allGames.filter { $0.totalPlaytimeSeconds > 0 || $0.status == .completed }
    }

    private var availableYears: [Int] {
        var years = Set<Int>()
        let current = Calendar.current.component(.year, from: .now)
        years.insert(current)
        for game in playedGames {
            years.formUnion(game.allActivityYears())
        }
        return years.sorted(by: >)
    }

    private var timelineEntries: [TimelineEntry] {
        let calendar = Calendar.current
        if let year = selectedYear {
            return playedGames.compactMap { game in
                guard let date = game.activityDate(inYear: year, calendar: calendar) else { return nil }
                return TimelineEntry(game: game, date: date)
            }
            .sorted { $0.date > $1.date }
        } else {
            return playedGames.compactMap { game in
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
            return playedGames.filter {
                $0.status == .completed && $0.finishedAt.map { calendar.component(.year, from: $0) == year } == true
            }.count
        }
        return playedGames.filter { $0.status == .completed }.count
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
            let matches = playedGames.filter { $0.activityDate(inYear: year, calendar: calendar) != nil }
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
        let years = availableYears
        let entries = timelineEntries
        let topRated = topRatedEntries(from: entries)
        let horizontalMargin: CGFloat = isExpandedCanvas ? 28 : 20

        AdaptiveCanvasBrowser(
            selectedGameID: $selectedGameID,
            allGames: allGames
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    yearPicker(years: years)
                        .gvHeaderRow()
                        .padding(.horizontal, horizontalMargin)
                        .padding(.top, GVHeaderRow.topInset)
                        .padding(.bottom, 12)

                    summaryStrip(entries: entries)
                        .padding(.horizontal, horizontalMargin)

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
                                .id(selectedYear)
                                .transition(.opacity)
                        }

                        // A game can be in several years. If its row survived the switch, the list would keep that row
                        // still and scroll the page to it, so each year and month gets a list of its own.
                        timelineSection(entries: entries)
                            .id([selectedYear, selectedMonth])
                            .transition(.opacity)
                    }
                }
                // Pinned to the top: centered, the page would drift each time the lazy list corrects its height.
                .frame(maxWidth: isExpandedCanvas ? 860 : .infinity, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .scrollPosition($scrollPosition)
            .gvToolbarFade()
            .background { CanvasCoverWash(urlString: inspectedCoverURLString) }
            .gvTabTitle(selectedYear.map(String.init) ?? "All Time")
        }
    }

    /// Every new period starts at the top, so the page never lands partway down a list the user hasn't seen.
    private func showPeriod(year: Int?, month: Int? = nil) {
        withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
            selectedYear = year
            selectedMonth = month
            scrollPosition.scrollTo(edge: .top)
        }
    }

    private func selectGame(_ id: UUID) {
        if isExpandedCanvas {
            let isOpeningOrClosing = selectedGameID == nil || selectedGameID == id
            let anim = isOpeningOrClosing ? Motion.panel : Motion.fade
            withAnimation(Motion.resolve(anim, reduceMotion: reduceMotion)) {
                selectedGameID = (selectedGameID == id) ? nil : id
            }
        } else {
            selectedGameID = id
        }
    }

    /// Tints the canvas only while a game is open beside the list; an unselected list stays neutral.
    private var inspectedCoverURLString: String? {
        allGames.first { isInspected($0) }?.coverURLString
    }

    private func isInspected(_ game: GameEntry) -> Bool {
        false
    }

    private func yearPicker(years: [Int]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(years, id: \.self) { year in
                    yearPill(label: String(year), isActive: selectedYear == year) {
                        showPeriod(year: year)
                    }
                }
                yearPill(label: "All", isActive: selectedYear == nil) {
                    showPeriod(year: nil)
                }
            }
        }
    }

    private func yearPill(label: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.footnote.weight(isActive ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(isActive ? Color.gvBackground : Color.secondary)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(Capsule().fill(isActive ? Color.primary : Color.gvCardBackground))
                .overlay(Capsule().strokeBorder(isActive ? Color.primary : Color.gvBorder, lineWidth: 0.75))
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
    }

    private func summaryStrip(entries: [TimelineEntry]) -> some View {
        HStack(spacing: 0) {
            metricCell(value: "\(finishedCount)", label: "Finished", valueColor: GameStatus.completed.tintColor)
            summaryDivider
            metricCell(value: "\(entries.count)", label: "Played")
            summaryDivider
            metricCell(value: totalHoursText(for: entries), label: "Hours")
            summaryDivider
            metricCell(value: averageRatingText(for: entries), label: "Avg / 10")
        }
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.gvCardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.gvBorder, lineWidth: 0.5)
        )
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.22 : 0.05),
            radius: 5,
            x: 0,
            y: 2
        )
    }

    private var summaryDivider: some View {
        Rectangle()
            .fill(Color.gvSeparator)
            .frame(width: 0.5, height: 28)
    }

    private func metricCell(value: String, label: String, valueColor: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.weight(.bold))
                .foregroundStyle(valueColor)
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
        }
        .padding(.horizontal, isExpandedCanvas ? 28 : 20)
        .padding(.top, isExpandedCanvas ? 28 : 20)
    }

    private func monthlyActivityChart(entries: [TimelineEntry]) -> some View {
        let buckets = monthlyBuckets(from: entries)
        let maxCount = max(1, buckets.map(\.count).max() ?? 1)
        let activeMonths = buckets.filter { $0.count > 0 }.count
        let symbols = Calendar.current.veryShortMonthSymbols
        let selectedBucketCount = selectedMonth.flatMap { m in buckets.first(where: { $0.month == m })?.count } ?? 0
        let maxBarHeight: CGFloat = isExpandedCanvas ? 64 : 48
        let barWidth: CGFloat = isExpandedCanvas ? 18 : 12

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(
                    selectedMonth.map {
                        "\(monthName(for: $0)) · \(selectedBucketCount) \(selectedBucketCount == 1 ? "game" : "games")"
                    } ?? "Monthly Activity"
                )
                    .font(isExpandedCanvas ? .title3.weight(.bold) : .headline)
                    .foregroundStyle(.primary)
                Spacer()
                if selectedMonth != nil {
                    Button("Show All") {
                        showPeriod(year: selectedYear)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                } else {
                    Text("\(activeMonths) active \(activeMonths == 1 ? "month" : "months")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            VStack(spacing: 0) {
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(buckets) { bucket in
                        let isSelected = selectedMonth == bucket.month
                        let barHeight: CGFloat = bucket.count > 0
                            ? max(8, maxBarHeight * CGFloat(bucket.count) / CGFloat(maxCount))
                            : 3

                        Button {
                            guard bucket.count > 0 else { return }
                            showPeriod(year: selectedYear, month: isSelected ? nil : bucket.month)
                        } label: {
                            UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4, style: .continuous)
                                .fill(monthlyBarColor(bucket: bucket, isSelected: isSelected))
                                .frame(width: barWidth, height: barHeight)
                                .frame(maxWidth: .infinity, minHeight: maxBarHeight, alignment: .bottom)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(monthName(for: bucket.month)), \(bucket.count) \(bucket.count == 1 ? "game" : "games")")
                    }
                }

                Rectangle()
                    .fill(Color.gvSeparator)
                    .frame(height: 0.5)

                HStack(spacing: 5) {
                    ForEach(buckets) { bucket in
                        let isSelected = selectedMonth == bucket.month
                        let symbol = bucket.month - 1 < symbols.count ? symbols[bucket.month - 1] : ""
                        Text(symbol)
                            .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                            .padding(.top, 6)
                            .foregroundStyle(
                                isSelected
                                    ? Color.accentColor
                                    : (bucket.count > 0 ? Color.secondary : Color.primary.opacity(0.28))
                            )
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.bottom, 14)
            .animation(Motion.resolve(Motion.progress, reduceMotion: reduceMotion), value: selectedYear)
            .animation(Motion.resolve(Motion.progress, reduceMotion: reduceMotion), value: selectedMonth)
        }
    }

    private func monthlyBarColor(bucket: MonthBucket, isSelected: Bool) -> Color {
        if isSelected {
            return bucket.completedCount > 0 ? GameStatus.completed.tintColor : GameStatus.playing.tintColor
        }
        if selectedMonth != nil {
            return Color.primary.opacity(bucket.count > 0 ? 0.20 : 0.08)
        }
        if bucket.completedCount > 0 {
            return GameStatus.completed.tintColor
        }
        if bucket.count > 0 {
            return GameStatus.playing.tintColor
        }
        return Color.gvTrack
    }

    private func yearlyActivityChart(years: [Int]) -> some View {
        let buckets = yearlyBuckets(from: years)
        let maxCount = max(1, buckets.map(\.count).max() ?? 1)
        let useShortLabel = buckets.count > 6
        let needsHorizontalScroll = buckets.count > 8
        let maxBarHeight: CGFloat = isExpandedCanvas ? 64 : 48
        let barWidth: CGFloat = isExpandedCanvas ? 20 : 14

        let barsRow = VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(buckets) { bucket in
                    let barHeight: CGFloat = bucket.count > 0
                        ? max(8, maxBarHeight * CGFloat(bucket.count) / CGFloat(maxCount))
                        : 3

                    Button {
                        showPeriod(year: bucket.year)
                    } label: {
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4, style: .continuous)
                            .fill(
                                bucket.completedCount > 0
                                    ? GameStatus.completed.tintColor
                                    : (bucket.count > 0 ? GameStatus.playing.tintColor : Color.gvTrack)
                            )
                            .frame(width: barWidth, height: barHeight)
                            .frame(minWidth: needsHorizontalScroll ? 34 : nil, maxWidth: needsHorizontalScroll ? nil : .infinity, minHeight: maxBarHeight, alignment: .bottom)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(bucket.year), \(bucket.count) \(bucket.count == 1 ? "game" : "games")")
                }
            }

            Rectangle()
                .fill(Color.gvSeparator)
                .frame(height: 0.5)

            HStack(spacing: 8) {
                ForEach(buckets) { bucket in
                    let label = useShortLabel
                        ? String(format: "'%02d", bucket.year % 100)
                        : String(bucket.year)
                    Text(label)
                        .font(.system(size: 10, weight: .regular))
                        .padding(.top, 6)
                        .monospacedDigit()
                        .foregroundStyle(bucket.count > 0 ? Color.secondary : Color.primary.opacity(0.28))
                        .frame(minWidth: needsHorizontalScroll ? 34 : nil, maxWidth: needsHorizontalScroll ? nil : .infinity)
                }
            }
        }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Activity by Year")
                    .font(isExpandedCanvas ? .title3.weight(.bold) : .headline)
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(years.count) \(years.count == 1 ? "year" : "years")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        let horizontalMargin: CGFloat = isExpandedCanvas ? 28 : 20
        let coverWidth: CGFloat = isExpandedCanvas ? 96 : 72
        let coverCornerRadius: CGFloat = isExpandedCanvas ? 10 : 8
        let coverSpacing: CGFloat = isExpandedCanvas ? 16 : 12

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text("Top Rated")
                    .font(isExpandedCanvas ? .title3.weight(.bold) : .headline)
                    .foregroundStyle(.primary)
                Spacer()
                Text("Best of \(selectedYear.map(String.init) ?? "All Time")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, horizontalMargin)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: coverSpacing) {
                    ForEach(entries) { entry in
                        let isSelected = isInspected(entry.game)
                        Button {
                            selectGame(entry.game.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                CoverPosterView(
                                    title: entry.game.title,
                                    urlString: entry.game.coverURLString,
                                    width: coverWidth,
                                    cornerRadius: coverCornerRadius,
                                    elevation: .subtle
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: coverCornerRadius, style: .continuous)
                                        .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                                        .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: isSelected)
                                )
                                .gvGrowSource(entry.game.id, .cover)

                                Text(entry.game.title)
                                    .font((isExpandedCanvas ? Font.caption : Font.caption2).weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)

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
                            .frame(width: coverWidth, alignment: .leading)
                        }
                        .buttonStyle(TactileButtonStyle(pressedScale: 0.96))
                    }
                }
                .padding(.horizontal, horizontalMargin)
            }
            .mask {
                // Fade the shelf's trailing edge so a partial cover reads as "more", not as a clipping bug.
                HStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: horizontalMargin * 1.5)
                }
                .padding(.vertical, -12)
            }
        }
        .padding(.top, isExpandedCanvas ? 14 : 10)
        .padding(.bottom, isExpandedCanvas ? 18 : 12)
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
        .padding(.leading, isExpandedCanvas ? 24 : 16)
        .padding(.trailing, isExpandedCanvas ? 28 : 20)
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
        let isSelected = isInspected(game)
        let dayNumber = Calendar.current.component(.day, from: date)
        let monthAbbrev = date.formatted(.dateTime.month(.abbreviated)).uppercased()
        let meta = rowMeta(for: game)
        let trimmedReview = game.reviewText.trimmingCharacters(in: .whitespacesAndNewlines)
        let motionReduced = reduceMotion
        let coverWidth: CGFloat = isExpandedCanvas ? 66 : 54
        let coverCornerRadius: CGFloat = isExpandedCanvas ? 8 : 7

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
                .accessibilityElement()
                .accessibilityLabel(game.status.displayName)
                .scaleEffect(isSelected && !reduceMotion ? 1.2 : 1.0)
                .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: isSelected)
                .frame(width: 22)
                .padding(.top, 19)

            HStack(alignment: .top, spacing: 11) {
                CoverPosterView(
                    title: game.title,
                    urlString: game.coverURLString,
                    width: coverWidth,
                    cornerRadius: coverCornerRadius,
                    elevation: isExpandedCanvas ? .subtle : .none
                )
                .gvGrowSource(game.id, .cover)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(game.title)
                            .font((isExpandedCanvas ? Font.body : Font.subheadline).weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        if !isExpandedCanvas {
                            statusCue(for: game.status)
                        }
                    }

                    if !meta.isEmpty {
                        Text(meta)
                            .font(isExpandedCanvas ? .subheadline : .caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    if !isExpandedCanvas, let rating = game.rating {
                        HStack(spacing: 5) {
                            ReadOnlyStarsView(rating: rating, starSize: 8.5, spacing: 1)
                            Text("\(rating)/10")
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    if !trimmedReview.isEmpty {
                        Text(trimmedReview)
                            .font(isExpandedCanvas ? .callout : .caption)
                            .foregroundStyle(isExpandedCanvas ? AnyShapeStyle(Color.primary.opacity(0.82)) : AnyShapeStyle(.secondary))
                            .lineSpacing(isExpandedCanvas ? 3.5 : 2.5)
                            .lineLimit(isExpandedCanvas ? 6 : 3)
                            .padding(.leading, isExpandedCanvas ? 11 : 8)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill((game.rating ?? 0) >= 9 ? Color.gvStar.opacity(0.55) : Color.primary.opacity(0.18))
                                    .frame(width: 2)
                            }
                            .padding(.top, isExpandedCanvas ? 5 : 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isExpandedCanvas {
                    VStack(alignment: .trailing, spacing: 4) {
                        if let rating = game.rating {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Image(systemName: "star.fill")
                                    .font(.footnote)
                                    .foregroundStyle(Color.gvStar)
                                Text("\(rating)")
                                    .font(.title3.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Rated \(rating) out of 10")
                        }
                        statusCue(for: game.status)
                    }
                    .fixedSize()
                    .padding(.leading, 16)
                }
            }
            .padding(.vertical, 10)
            .padding(.leading, 9)
            .padding(.trailing, isExpandedCanvas ? 0 : 9)
            .background(
                isSelected ? Color.gvSecondaryBackground : Color.clear,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .animation(Motion.resolve(Motion.fade, reduceMotion: reduceMotion), value: isSelected)
            .padding(.vertical, 4)
            .padding(.leading, 6)
            .scrollTransition(.interactive, axis: .vertical) { content, phase in
                content
                    .opacity(motionReduced || phase.isIdentity ? 1.0 : 0.86)
                    .scaleEffect(motionReduced || phase.isIdentity ? 1.0 : 0.985, anchor: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                selectGame(game.id)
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
                    .fill(status.tintColor)
                    .frame(width: 10, height: 10)
            case .playing:
                ZStack {
                    Circle()
                        .strokeBorder(status.tintColor, lineWidth: 2)
                        .frame(width: 10, height: 10)
                    Circle()
                        .fill(status.tintColor)
                        .frame(width: 4, height: 4)
                }
            case .onHold:
                Circle()
                    .strokeBorder(status.tintColor, lineWidth: 1.75)
                    .frame(width: 10, height: 10)
            case .dropped, .queued:
                Circle()
                    .fill(status.tintColor.opacity(0.75))
                    .frame(width: 8, height: 8)
            }
        }
    }

    @ViewBuilder
    private func statusCue(for status: GameStatus) -> some View {
        switch status {
        case .completed:
            // The filled spine node already marks completion.
            EmptyView()
        case .playing:
            Text("Playing")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(status.tintColor)
        case .onHold:
            Text("On Hold")
                .font(.caption2.weight(.medium))
                .foregroundStyle(status.tintColor)
        case .dropped:
            Text("Dropped")
                .font(.caption2.weight(.medium))
                .foregroundStyle(status.tintColor)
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
        guard game.totalPlaytimeSeconds > 0 else { return "" }
        return DurationFormatter.hoursCompact(seconds: game.totalPlaytimeSeconds)
    }
}
