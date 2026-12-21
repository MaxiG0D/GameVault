import Foundation

enum CSVParser {
    static func parseRows(_ text: String) -> [[String]] {
        var input = text
        if input.hasPrefix("\u{FEFF}") {
            input.removeFirst()
        }

        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false

        var index = input.startIndex
        while index < input.endIndex {
            let char = input[index]
            let nextIndex = input.index(after: index)

            if inQuotes {
                if char == "\"" {
                    if nextIndex < input.endIndex && input[nextIndex] == "\"" {
                        currentField.append("\"")
                        index = input.index(after: nextIndex)
                        continue
                    } else {
                        inQuotes = false
                    }
                } else if char == "\r\n" || char == "\r" {
                    currentField.append("\n")
                } else {
                    currentField.append(char)
                }
            } else {
                if char == "\"" && currentField.isEmpty {
                    inQuotes = true
                } else if char == "," {
                    currentRow.append(currentField)
                    currentField = ""
                } else if char == "\r\n" || char == "\r" || char == "\n" {
                    currentRow.append(currentField)
                    currentField = ""
                    if !(currentRow.count == 1 && currentRow[0].isEmpty) {
                        rows.append(currentRow)
                    }
                    currentRow = []
                } else {
                    currentField.append(char)
                }
            }

            index = nextIndex
        }

        if inQuotes || !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            if !(currentRow.count == 1 && currentRow[0].isEmpty) {
                rows.append(currentRow)
            }
        }

        return rows
    }

    static func parseRecords(_ text: String) -> [[String: String]] {
        let rows = parseRows(text)
        guard let headerRow = rows.first else { return [] }
        let headers = headerRow.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        return rows.dropFirst().map { row in
            var record: [String: String] = [:]
            record.reserveCapacity(headers.count)
            for (index, header) in headers.enumerated() where !header.isEmpty {
                record[header] = index < row.count ? row[index] : ""
            }
            return record
        }
    }

    static func encode(headers: [String], rows: [[String]]) -> String {
        var lines: [String] = []
        lines.reserveCapacity(rows.count + 1)
        lines.append(headers.map(escape).joined(separator: ","))
        for row in rows {
            lines.append(row.map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    private static func escape(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return field
    }
}
