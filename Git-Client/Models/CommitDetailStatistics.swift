//
//  CommitDetailStatistics.swift
//  Git-Client
//

import Foundation

/// Ein Commit mit Autor und Zeitpunkt in der Ortszeit des Autors.
nonisolated struct CommitRecord: Equatable, Sendable {
    let date: Date
    /// E-Mail (lowercased), bei fehlender E-Mail der Name (lowercased).
    let authorKey: String
    let weekday: Int   // 1=Mo … 7=So (ISO 8601), Ortszeit des Autors
    let hour: Int      // 0–23, Ortszeit des Autors
}

nonisolated struct HeatCell: Identifiable, Equatable, Sendable {
    var id: String { "\(row)|\(column)" }
    let row: String
    let column: Int
    let count: Int
}

/// Matrix für die Heatmap: `rows` in Anzeigereihenfolge (oben → unten).
nonisolated struct HeatmapData: Equatable, Sendable {
    let rows: [String]
    /// Spaltenbeschriftungen; gehören zu den Zellen, damit Daten und Labels nie auseinanderlaufen.
    let columnLabels: [String]
    let cells: [HeatCell]
    /// Summe je Spalte über *alle* Zeilen (auch über solche, die wegen des Limits nicht dargestellt werden).
    let columnTotals: [Int]
    let maxCount: Int
    /// Anzahl Zeilen, die wegen des Limits nicht dargestellt werden.
    let omittedRows: Int

    static let empty = HeatmapData(rows: [], columnLabels: [], cells: [], columnTotals: [], maxCount: 0, omittedRows: 0)
}

nonisolated enum StatisticsPeriod: String, CaseIterable, Identifiable, Sendable {
    case all, last30Days, last3Months, last6Months, last12Months, thisYear, custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all:          return "Gesamt"
        case .last30Days:   return "Letzte 30 Tage"
        case .last3Months:  return "Letzte 3 Monate"
        case .last6Months:  return "Letzte 6 Monate"
        case .last12Months: return "Letzte 12 Monate"
        case .thisYear:     return "Dieses Jahr"
        case .custom:       return "Benutzerdefiniert"
        }
    }

    /// Zeitraum als Datumsbereich; `nil` = keine Einschränkung.
    func range(now: Date, calendar: Calendar, customFrom: Date, customTo: Date) -> ClosedRange<Date>? {
        switch self {
        case .all:
            return nil
        case .last30Days:
            return calendar.date(byAdding: .day, value: -30, to: now).map { $0...now }
        case .last3Months:
            return calendar.date(byAdding: .month, value: -3, to: now).map { $0...now }
        case .last6Months:
            return calendar.date(byAdding: .month, value: -6, to: now).map { $0...now }
        case .last12Months:
            return calendar.date(byAdding: .month, value: -12, to: now).map { $0...now }
        case .thisYear:
            return calendar.dateInterval(of: .year, for: now).map { $0.start...now }
        case .custom:
            let lo = calendar.startOfDay(for: min(customFrom, customTo))
            let hiDay = calendar.startOfDay(for: max(customFrom, customTo))
            let hi = calendar.date(byAdding: .day, value: 1, to: hiDay)?.addingTimeInterval(-1) ?? hiDay
            return lo...hi
        }
    }
}

extension RepositoryStatistics {

    nonisolated static let weekdayLabels = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    nonisolated static let hourLabels = (0..<24).map { String($0) }

    /// Parst `git log --pretty=format:%at%x09%ai%x09%aE%x09%aN`.
    /// Wochentag/Stunde werden aus dem Zeitzonen-Offset des Commits (`%ai`) berechnet.
    nonisolated static func parseCommitRecords(_ output: String) -> [CommitRecord] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt

        var records: [CommitRecord] = []
        for line in output.components(separatedBy: "\n") {
            let parts = line.components(separatedBy: "\t")
            guard parts.count >= 3,
                  let ts = TimeInterval(parts[0].trimmingCharacters(in: .whitespaces))
            else { continue }

            let offset = utcOffsetSeconds(fromAuthorDate: parts[1])
            let email = parts[2].trimmingCharacters(in: .whitespaces)
            let name = parts.count > 3 ? parts[3...].joined(separator: "\t").trimmingCharacters(in: .whitespaces) : ""
            let key = (email.isEmpty ? name : email).lowercased()
            guard !key.isEmpty else { continue }

            let date = Date(timeIntervalSince1970: ts)
            let local = date.addingTimeInterval(TimeInterval(offset))
            let slot = weekdayAndHour(of: local, calendar: utc)
            records.append(CommitRecord(date: date, authorKey: key, weekday: slot.weekday, hour: slot.hour))
        }
        return records
    }

    /// Liest den Offset („+0530“, „-0800“) aus dem letzten Token von `%ai`. Fehlt er: 0.
    nonisolated static func utcOffsetSeconds(fromAuthorDate s: String) -> Int {
        guard let token = s.split(separator: " ").last, token.count == 5,
              let sign = token.first, sign == "+" || sign == "-",
              let hh = Int(token.dropFirst().prefix(2)),
              let mm = Int(token.suffix(2))
        else { return 0 }
        let seconds = hh * 3600 + mm * 60
        return sign == "-" ? -seconds : seconds
    }

    /// Autorenliste (absteigend) aus Records – respektiert damit den Zeitraumfilter.
    nonisolated static func authors(from records: [CommitRecord]) -> [AuthorStat] {
        guard !records.isEmpty else { return [] }
        var counts: [String: Int] = [:]
        for r in records { counts[r.authorKey, default: 0] += 1 }
        let total = Double(records.count)
        return counts
            .map { key, count in
                AuthorStat(
                    name: key,
                    email: key.contains("@") ? key : "",
                    commitCount: count,
                    percentage: Double(count) / total * 100
                )
            }
            .sorted { $0.commitCount != $1.commitCount ? $0.commitCount > $1.commitCount : $0.name < $1.name }
    }

    nonisolated static func filter(_ records: [CommitRecord], to range: ClosedRange<Date>?) -> [CommitRecord] {
        guard let range else { return records }
        return records.filter { range.contains($0.date) }
    }

    // MARK: Heatmaps

    /// Ein Autor: Zeilen Mo–So, Spalten Stunde 0–23.
    nonisolated static func authorHeatmap(_ records: [CommitRecord], authorKey: String) -> HeatmapData {
        var grid = [[Int]](repeating: [Int](repeating: 0, count: 24), count: 7)
        for r in records where r.authorKey == authorKey {
            grid[r.weekday - 1][r.hour] += 1
        }
        var cells: [HeatCell] = []
        for (i, label) in weekdayLabels.enumerated() {
            for h in 0..<24 { cells.append(HeatCell(row: label, column: h, count: grid[i][h])) }
        }
        return HeatmapData(rows: weekdayLabels, columnLabels: hourLabels, cells: cells,
                           columnTotals: (0..<24).map { h in grid.reduce(0) { $0 + $1[h] } },
                           maxCount: cells.map(\.count).max() ?? 0, omittedRows: 0)
    }

    /// Eine Stunde: Zeilen Autoren, Spalten Wochentag 1–7.
    nonisolated static func hourHeatmap(_ records: [CommitRecord], hour: Int, maxRows: Int = 15) -> HeatmapData {
        authorMatrix(records.filter { $0.hour == hour }, columnLabels: weekdayLabels, column: { $0.weekday - 1 }, maxRows: maxRows)
    }

    /// Ein Wochentag (1=Mo…7=So): Zeilen Autoren, Spalten Stunde 0–23.
    nonisolated static func weekdayHeatmap(_ records: [CommitRecord], weekday: Int, maxRows: Int = 15) -> HeatmapData {
        authorMatrix(records.filter { $0.weekday == weekday }, columnLabels: hourLabels, column: { $0.hour }, maxRows: maxRows)
    }

    private nonisolated static func authorMatrix(
        _ records: [CommitRecord],
        columnLabels: [String],
        column: (CommitRecord) -> Int,
        maxRows: Int
    ) -> HeatmapData {
        let columns = columnLabels.count
        var perAuthor: [String: [Int]] = [:]
        for r in records {
            perAuthor[r.authorKey, default: [Int](repeating: 0, count: columns)][column(r)] += 1
        }
        let ranked = perAuthor
            .map { (key: $0.key, total: $0.value.reduce(0, +), counts: $0.value) }
            .sorted { $0.total != $1.total ? $0.total > $1.total : $0.key < $1.key }
        let shown = ranked.prefix(maxRows)
        var cells: [HeatCell] = []
        for entry in shown {
            for c in 0..<columns { cells.append(HeatCell(row: entry.key, column: c, count: entry.counts[c])) }
        }
        return HeatmapData(rows: shown.map(\.key), columnLabels: columnLabels, cells: cells,
                           columnTotals: (0..<columns).map { c in perAuthor.values.reduce(0) { $0 + $1[c] } },
                           maxCount: cells.map(\.count).max() ?? 0,
                           omittedRows: max(0, ranked.count - maxRows))
    }
}
