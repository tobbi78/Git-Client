//
//  StatisticsView.swift
//  Git-Client
//

import SwiftUI
import Charts

struct StatisticsView: View {
    @State private var vm: StatisticsViewModel

    init(repository: RepositoryBookmark) {
        _vm = State(wrappedValue: StatisticsViewModel(repository: repository))
    }

    var body: some View {
        Group {
            if vm.isLoading {
                ProgressView("Statistiken werden berechnet…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let msg = vm.errorMessage {
                ContentUnavailableView(
                    "Fehler beim Laden",
                    systemImage: "exclamationmark.triangle",
                    description: Text(msg)
                )
            } else if let stats = vm.statistics, vm.hasCommits {
                VStack(spacing: 0) {
                    periodBar
                    Divider()
                    if stats.totalCommits > 0 {
                        statsContent(stats)
                    } else {
                        ContentUnavailableView(
                            "Keine Commits im Zeitraum",
                            systemImage: "calendar.badge.exclamationmark",
                            description: Text("Wähle einen anderen Zeitraum.")
                        )
                    }
                }
            } else {
                ContentUnavailableView(
                    "Keine Commits",
                    systemImage: "chart.bar.xaxis",
                    description: Text("Das Repository enthält noch keine Commits.")
                )
            }
        }
        .navigationTitle("Statistiken — \(vm.repository.name)")
        .task { await vm.load() }
    }

    // MARK: - Hauptinhalt

    private func statsContent(_ s: RepositoryStatistics) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                overviewSection(s)
                if !s.authors.isEmpty   { authorsSection(s) }
                if !s.monthly.isEmpty   { activitySection(s) }
                rhythmSection(s)
                detailSection(s)
            }
            .padding(28)
        }
    }

    // MARK: - Zeitraum

    private var periodBar: some View {
        HStack(spacing: 12) {
            Text("Zeitraum")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            Picker("Zeitraum", selection: $vm.period) {
                ForEach(StatisticsPeriod.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            if vm.period == .custom {
                DatePicker("Von", selection: $vm.customFrom, displayedComponents: .date)
                DatePicker("Bis", selection: $vm.customTo, displayedComponents: .date)
            }
            Spacer()
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
    }

    // MARK: - Detailanalyse

    private func detailSection(_ s: RepositoryStatistics) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("Detailanalyse")
            Text("Uhrzeiten in der Ortszeit des Autors.")
                .font(.caption)
                .foregroundStyle(Color.secondary)

            HStack(spacing: 16) {
                Picker("Auswertung", selection: $vm.detailMode) {
                    ForEach(StatisticsDetailMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                switch vm.detailMode {
                case .author:
                    Picker("Autor", selection: $vm.selectedAuthorKey) {
                        ForEach(s.authors) { a in
                            Text("\(a.name) (\(a.commitCount))").tag(Optional(a.id))
                        }
                    }
                    .frame(maxWidth: 360)
                case .hour:
                    Picker("Stunde", selection: $vm.selectedHour) {
                        ForEach(0..<24, id: \.self) { Text("\($0) Uhr").tag($0) }
                    }
                    .fixedSize()
                case .weekday:
                    Picker("Wochentag", selection: $vm.selectedWeekday) {
                        ForEach(1...7, id: \.self) { Text(weekdayLabels[$0 - 1]).tag($0) }
                    }
                    .fixedSize()
                }
                Spacer()
            }

            let data = vm.detail
            if data.maxCount == 0 {
                Text("Keine Commits für diese Auswahl.")
                    .foregroundStyle(Color.secondary)
            } else {
                let columnLabels = data.columnLabels
                heatmap(data, columnLabels: columnLabels)
                if data.omittedRows > 0 {
                    Text("+ \(data.omittedRows) weitere Autoren nicht dargestellt")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
                totals(data, columnLabels: columnLabels)
            }
        }
    }

    private func heatmap(_ data: HeatmapData, columnLabels: [String]) -> some View {
        let counts = Dictionary(uniqueKeysWithValues: data.cells.map { ($0.id, $0.count) })
        let labelWidth: CGFloat = data.rows == RepositoryStatistics.weekdayLabels ? 30 : 250
        let sumWidth: CGFloat = 52
        return Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            GridRow {
                Color.clear.frame(width: labelWidth, height: 1)
                ForEach(columnLabels.indices, id: \.self) { c in
                    Text(columnLabels[c])
                        .font(.caption2)
                        .foregroundStyle(Color.secondary)
                        .frame(maxWidth: .infinity)
                }
                Text("Summe")
                    .font(.caption2.bold())
                    .foregroundStyle(Color.secondary)
                    .frame(width: sumWidth)
            }
            ForEach(data.rows, id: \.self) { row in
                GridRow {
                    Text(row)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(width: labelWidth, alignment: .leading)
                    ForEach(columnLabels.indices, id: \.self) { c in
                        let n = counts["\(row)|\(c)"] ?? 0
                        RoundedRectangle(cornerRadius: 3)
                            .fill(heatColor(n, max: data.maxCount))
                            .overlay {
                                if n > 0 {
                                    Text("\(n)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(Color.primary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 24)
                    }
                    Text("\(columnLabels.indices.reduce(0) { $0 + (counts["\(row)|\($1)"] ?? 0) })")
                        .font(.caption.bold().monospacedDigit())
                        .frame(width: sumWidth)
                }
            }
            Divider()
                .gridCellColumns(columnLabels.count + 2)
            GridRow {
                Text("Summe")
                    .font(.caption.bold())
                    .frame(width: labelWidth, alignment: .leading)
                ForEach(columnLabels.indices, id: \.self) { c in
                    Text("\(c < data.columnTotals.count ? data.columnTotals[c] : 0)")
                        .font(.caption.bold().monospacedDigit())
                        .frame(maxWidth: .infinity)
                }
                Text("\(data.columnTotals.reduce(0, +))")
                    .font(.caption.bold().monospacedDigit())
                    .frame(width: sumWidth)
            }
        }
    }

    private func heatColor(_ count: Int, max maxCount: Int) -> Color {
        guard count > 0, maxCount > 0 else { return Color.secondary.opacity(0.06) }
        return Color.accentColor.opacity(0.2 + 0.8 * Double(count) / Double(maxCount))
    }

    /// Summenbalken je Spalte und je Zeile der Heatmap.
    private func totals(_ data: HeatmapData, columnLabels: [String]) -> some View {
        let perColumn = columnLabels.indices.map { c in
            (label: columnLabels[c], total: c < data.columnTotals.count ? data.columnTotals[c] : 0)
        }
        let perRow = data.rows.map { r in
            (label: r, total: data.cells.filter { $0.row == r }.reduce(0) { $0 + $1.count })
        }
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                subHeader(vm.detailMode == .hour ? "Summe pro Wochentag" : "Summe pro Stunde")
                Chart(perColumn, id: \.label) { item in
                    BarMark(x: .value("Spalte", item.label), y: .value("Commits", item.total))
                        .foregroundStyle(Color.accentColor.gradient)
                }
                .chartXScale(domain: columnLabels)
                .frame(height: 110)
            }
            VStack(alignment: .leading, spacing: 8) {
                subHeader(vm.detailMode == .author ? "Summe pro Wochentag" : "Summe pro Autor")
                barRows(
                    perRow.map { ($0.label, $0.total, "\($0.total)") },
                    labelWidth: data.rows == RepositoryStatistics.weekdayLabels ? 30 : 250
                )
            }
        }
    }

    // MARK: - Überblick

    private let kpiColumns = [GridItem(.adaptive(minimum: 160, maximum: 240), spacing: 12)]

    private func overviewSection(_ s: RepositoryStatistics) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            sectionHeader("Überblick")

            // Umfang
            kpiGroup("Umfang") {
                kpiTile("Commits gesamt", value: "\(s.totalCommits)")
                kpiTile("Autoren",        value: "\(s.authorCount)")
                kpiTile("Branches",       value: "\(s.branchCount)")
                kpiTile("Tags",           value: "\(s.tagCount)")
            }

            // Zeit & Frequenz
            kpiGroup("Zeit & Frequenz") {
                kpiTile("Aktiver Zeitraum", value: s.activeSpan)
                kpiTile("Ø Commits/Woche",  value: String(format: "%.1f", s.commitsPerWeekAverage))
                if let first = s.firstCommit {
                    kpiTile("Erster Commit",
                            value: first.formatted(date: .abbreviated, time: .omitted))
                }
                if let last = s.lastCommit {
                    kpiTile("Letzter Commit",
                            value: last.formatted(date: .abbreviated, time: .omitted))
                }
                if s.averageDaysBetweenCommits > 0 {
                    kpiTile("Ø Tage/Commit",
                            value: String(format: "%.1f", s.averageDaysBetweenCommits))
                }
                if s.longestStreakDays > 0 {
                    kpiTile("Längste Streak", value: "\(s.longestStreakDays) Tage")
                }
            }

            // Team
            kpiGroup("Team") {
                if s.busFactor > 0 {
                    kpiTile("Bus Factor", value: "\(s.busFactor)")
                }
                if let m = s.mostActiveMonth {
                    kpiTile("Aktivster Monat",
                            value: m.date.formatted(.dateTime.year().month(.abbreviated)))
                }
                if let wd = s.mostActiveWeekday {
                    kpiTile("Aktivster Wochentag", value: weekdayLabels[wd.weekday - 1])
                }
            }
        }
    }

    private func kpiTile(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title2.bold())
                .foregroundStyle(Color.primary)
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func kpiGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        LazyVGrid(columns: kpiColumns, spacing: 12) {
            content()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .padding(.top, 24)
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        }
        .overlay(alignment: .topLeading) {
            Text(title)
                .font(.callout.bold())
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 6)
                .background(Color(nsColor: .windowBackgroundColor))
                .offset(x: 14, y: -10)
        }
        .padding(.top, 10)
    }

    // MARK: - Autoren

    private func authorsSection(_ s: RepositoryStatistics) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Commits pro Autor")
            let top = Array(s.authors.prefix(15))
            // name = E-Mail, eindeutig nach Gruppierung
            barRows(
                top.map { ($0.name, $0.commitCount, String(format: "%.1f%% (%d)", $0.percentage, $0.commitCount)) },
                labelWidth: 250
            )
        }
    }

    // MARK: - Aktivität über Zeit

    private func activitySection(_ s: RepositoryStatistics) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Aktivität über Zeit")
            Chart(s.monthly) { period in
                AreaMark(
                    x: .value("Monat", period.date),
                    y: .value("Commits", period.count)
                )
                .foregroundStyle(Color.accentColor.opacity(0.2))
                LineMark(
                    x: .value("Monat", period.date),
                    y: .value("Commits", period.count)
                )
                .foregroundStyle(Color.accentColor)
                .interpolationMethod(.catmullRom)
            }
            .frame(height: 180)
        }
    }

    // MARK: - Commit-Rhythmus

    private let weekdayLabels = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    private func rhythmSection(_ s: RepositoryStatistics) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            sectionHeader("Commit-Rhythmus")

            VStack(alignment: .leading, spacing: 8) {
                subHeader("Nach Wochentag")
                Chart(s.weekday) { day in
                    BarMark(
                        x: .value("Wochentag", weekdayLabels[day.weekday - 1]),
                        y: .value("Commits", day.count)
                    )
                    .foregroundStyle(Color.accentColor.gradient)
                }
                .frame(height: 130)
            }

            VStack(alignment: .leading, spacing: 8) {
                subHeader("Nach Tageszeit")
                Chart(s.hourly) { h in
                    BarMark(
                        x: .value("Stunde", h.hour),
                        y: .value("Commits", h.count)
                    )
                    .foregroundStyle(Color.accentColor.gradient)
                }
                .chartXAxis {
                    AxisMarks(values: [0, 3, 6, 9, 12, 15, 18, 21, 23]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let h = value.as(Int.self) {
                                Text("\(h) Uhr")
                                    .font(.caption2)
                            }
                        }
                    }
                }
                .frame(height: 130)
            }
        }
    }

    /// Horizontale Balkenliste (Label links, Balken proportional zum Maximum, Wert rechts).
    /// Eigene Views statt Swift Charts: Charts mit Text-Achse zeichnen hier zu dünne,
    /// versetzte Balken.
    private func barRows(
        _ items: [(label: String, value: Int, detail: String)],
        labelWidth: CGFloat
    ) -> some View {
        let maxValue = Swift.max(items.map(\.value).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.label) { item in
                HStack(spacing: 8) {
                    Text(item.label)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(width: labelWidth, alignment: .leading)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.accentColor.gradient)
                            .frame(width: Swift.max(2, geo.size.width * CGFloat(item.value) / CGFloat(maxValue)))
                    }
                    .frame(height: 16)
                    Text(item.detail)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.secondary)
                        .frame(width: 100, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Hilfselemente

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(Color.primary)
    }

    private func subHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline)
            .foregroundStyle(Color.secondary)
    }
}
