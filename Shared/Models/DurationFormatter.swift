import Foundation

enum DurationFormatter {
    static func hoursShort(seconds: Int) -> String {
        let hours = Double(max(0, seconds)) / 3600.0
        return String(format: "%.1fh", hours)
    }

    static func hoursCompact(seconds: Int) -> String {
        let total = max(0, seconds)
        let hours = Double(total) / 3600.0
        if abs(hours.rounded() - hours) < 0.05 {
            return "\(Int(hours.rounded()))h"
        }
        return String(format: "%.1fh", hours)
    }

    static func estimatedHours(seconds: Int) -> String {
        // Estimates past 10h don't earn a decimal place.
        let hours = Double(max(0, seconds)) / 3600.0
        return hours >= 10 ? "~\(Int(hours.rounded()))h" : "~\(hoursCompact(seconds: seconds))"
    }

    static func sessionDuration(seconds: Int) -> String {
        let totalMinutes = max(0, seconds / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 {
            return "\(hours)h \(minutes)m"
        } else if hours > 0 {
            return "\(hours)h"
        } else {
            return "\(max(1, minutes))m"
        }
    }

    static func relativeLastPlayed(from date: Date?, now: Date = .now) -> String {
        guard let date else { return "Not started yet" }
        let elapsed = now.timeIntervalSince(date)
        if elapsed < 120 {
            return "Last played just now"
        }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Last played today"
        }
        if calendar.isDateInYesterday(date) {
            return "Last played yesterday"
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days > 1 && days < 14 {
            return "Last played \(days)d ago"
        }
        if days >= 14 && days < 60 {
            let weeks = max(2, days / 7)
            return "Last played \(weeks)w ago"
        }
        let formatted = date.formatted(.dateTime.month(.abbreviated).day())
        return "Last played \(formatted)"
    }

    static func relativeCompact(from date: Date?, now: Date = .now) -> String {
        let full = relativeLastPlayed(from: date, now: now)
        if full.hasPrefix("Last played ") {
            return String(full.dropFirst("Last played ".count))
        }
        return full
    }

    static func releaseMonthYear(from date: Date?) -> String {
        guard let date else { return "TBA" }
        return date.formatted(.dateTime.month(.abbreviated).year())
    }

    static func releaseCountdown(days: Int) -> String {
        days == 1 ? "1 day" : "\(days) days"
    }

    static func shortDay(from date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }
}
