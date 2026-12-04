//
//  StatisticsViewModel.swift
//  Git-Client
//

import Foundation
import Observation

enum StatisticsDetailMode: String, CaseIterable, Identifiable {
    case author, hour, weekday

    var id: String { rawValue }

    var label: String {
        switch self {
        case .author:  return "Nach Autor"
        case .hour:    return "Nach Stunde"
        case .weekday: return "Nach Wochentag"
        }
    }
}

@Observable
@MainActor
final class StatisticsViewModel {
    let repository: RepositoryBookmark
    private let service: GitService

    private(set) var statistics: RepositoryStatistics? = nil
    private(set) var isLoading = false
    private(set) var errorMessage: String? = nil

    /// Heatmap der Detailanalyse für die aktuelle Auswahl.
    private(set) var detail: HeatmapData = .empty

    // MARK: Zeitraum

    var period: StatisticsPeriod = .all {
        didSet { if oldValue != period { scheduleRefresh() } }
    }
    var customFrom: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date() {
        didSet { if oldValue != customFrom, period == .custom { scheduleRefresh() } }
    }
    var customTo: Date = Date() {
        didSet { if oldValue != customTo, period == .custom { scheduleRefresh() } }
    }

    // MARK: Detailanalyse

    var detailMode: StatisticsDetailMode = .author {
        didSet { if oldValue != detailMode { scheduleDetailRefresh() } }
    }
    var selectedAuthorKey: String? = nil {
        didSet { if oldValue != selectedAuthorKey { scheduleDetailRefresh() } }
    }
    var selectedHour: Int = 12 {
        didSet { if oldValue != selectedHour { scheduleDetailRefresh() } }
    }
    /// ISO-Wochentag, 1=Mo … 7=So.
    var selectedWeekday: Int = 1 {
        didSet { if oldValue != selectedWeekday { scheduleDetailRefresh() } }
    }

    /// `true`, sobald das Repository überhaupt Commits hat (unabhängig vom Zeitraum).
    var hasCommits: Bool { !allRecords.isEmpty }

    private var allRecords: [CommitRecord] = []
    private var filteredRecords: [CommitRecord] = []
    private var branchCount = 0
    private var tagCount = 0
    private var generation = 0
    private var detailGeneration = 0

    init(repository: RepositoryBookmark) {
        self.repository = repository
        self.service = GitService(repositoryPath: repository.path)
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        do {
            async let rawTask      = service.commitRecordsRaw()
            async let branchesTask = service.loadBranches()
            async let tagsTask     = service.loadTags()

            let (raw, branches, tags) = try await (rawTask, branchesTask, tagsTask)
            let records = await Task.detached { RepositoryStatistics.parseCommitRecords(raw) }.value
            allRecords = records
            branchCount = branches.filter { !$0.isRemote }.count
            tagCount = tags.count
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// Wendet Zeitraumfilter auf die geladenen Records an und berechnet Statistik + Detailanalyse neu.
    func refresh() async {
        generation += 1
        let current = generation
        let range = period.range(now: Date(), calendar: .current, customFrom: customFrom, customTo: customTo)
        let records = allRecords
        let branchCount = branchCount
        let tagCount = tagCount

        // Aggregation läuft auf einer Hintergrund-Task statt auf dem Main-Thread —
        // bei sehr vielen Commits sonst ein spürbarer UI-Freeze.
        let result = await Task.detached {
            let filtered = RepositoryStatistics.filter(records, to: range)
            let authors = RepositoryStatistics.authors(from: filtered)
            let stats = RepositoryStatistics.aggregate(
                records: filtered, authors: authors,
                branchCount: branchCount, tagCount: tagCount
            )
            return (filtered, stats)
        }.value
        guard current == generation else { return }

        filteredRecords = result.0
        statistics = result.1
        // Autor-Auswahl auf den Zeitraum abstimmen (Standard: aktivster Autor).
        let authors = result.1.authors
        if selectedAuthorKey == nil || !authors.contains(where: { $0.id == selectedAuthorKey }) {
            selectedAuthorKey = authors.first?.id
        }
        await refreshDetail()
    }

    func refreshDetail() async {
        detailGeneration += 1
        let current = detailGeneration
        let records = filteredRecords
        let mode = detailMode
        let author = selectedAuthorKey
        let hour = selectedHour
        let weekday = selectedWeekday

        let data = await Task.detached { () -> HeatmapData in
            switch mode {
            case .author:
                guard let author else { return .empty }
                return RepositoryStatistics.authorHeatmap(records, authorKey: author)
            case .hour:
                return RepositoryStatistics.hourHeatmap(records, hour: hour)
            case .weekday:
                return RepositoryStatistics.weekdayHeatmap(records, weekday: weekday)
            }
        }.value
        guard current == detailGeneration else { return }
        detail = data
    }

    // MARK: Test-/Vorschau-Hilfe

    /// Setzt die Rohdaten ohne git-Aufruf und berechnet neu.
    func apply(records: [CommitRecord], branchCount: Int = 0, tagCount: Int = 0) async {
        allRecords = records
        self.branchCount = branchCount
        self.tagCount = tagCount
        await refresh()
    }

    /// Wartet auf die durch Filteränderungen angestoßenen Neuberechnungen.
    func settle() async {
        await pendingRefresh?.value
        await pendingDetailRefresh?.value
    }

    private var pendingRefresh: Task<Void, Never>?
    private var pendingDetailRefresh: Task<Void, Never>?

    private func scheduleRefresh() {
        pendingRefresh = Task { await refresh() }
    }

    private func scheduleDetailRefresh() {
        pendingDetailRefresh = Task { await refreshDetail() }
    }
}
