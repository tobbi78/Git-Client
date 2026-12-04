//
//  Git_ClientTests.swift
//  Git-ClientTests
//

import Testing
import Foundation
import SwiftUI
@testable import Git_Client

// MARK: - Helpers

private func makeCommit(
    sha: String,
    parents: [String] = [],
    subject: String = "Test commit"
) -> Commit {
    Commit(
        sha: sha,
        shortSha: String(sha.prefix(8)),
        parents: parents,
        author: "Alice",
        authorEmail: "alice@example.com",
        date: Date(timeIntervalSince1970: 0),
        subject: subject,
        body: "",
        refNames: []
    )
}

private func makeSeparatedRecord(
    sha: String = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    shortSha: String = "aaaaaaaa",
    parents: String = "",
    author: String = "Alice",
    email: String = "alice@example.com",
    date: String = "2024-01-15T12:00:00+00:00",
    refs: String = "",
    subject: String = "Initial commit",
    body: String = ""
) -> String {
    let fs = "\u{1f}"
    let rs = "\u{1e}"
    return "\(sha)\(fs)\(shortSha)\(fs)\(parents)\(fs)\(author)\(fs)\(email)\(fs)\(date)\(fs)\(refs)\(fs)\(subject)\(fs)\(body)\(rs)"
}

/// Führt `body` mit einer frischen, isolierten `UserDefaults`-Suite aus und entfernt
/// sie danach vollständig wieder.
///
/// Das Testtarget läuft per `TEST_HOST` in Git-Client.app und teilt sich damit
/// dieselbe `UserDefaults.standard`-Domain (Bundle-ID) wie die echte App. Über eine
/// eigene Suite berührt `AppSettings` hier nie die realen, vom Nutzer gespeicherten
/// Werte (z.B. JIRA-Konfiguration) — strukturell, nicht nur per Wiederherstellung.
private func withIsolatedSettings<T>(_ body: (AppSettings) throws -> T) rethrows -> T {
    let suiteName = "Git-Client.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }
    return try body(AppSettings(defaults: defaults))
}

// MARK: - GitLogParser

@Suite("GitLogParser")
struct GitLogParserTests {

    @Test("Leere Ausgabe ergibt leeres Array")
    func emptyOutput() {
        let result = GitLogParser.parse("")
        #expect(result.isEmpty)
    }

    @Test("Nur Whitespace ergibt leeres Array")
    func whitespaceOutput() {
        let result = GitLogParser.parse("  \n\n  ")
        #expect(result.isEmpty)
    }

    @Test("Einzelner Commit wird korrekt geparst")
    func singleCommit() {
        let input = makeSeparatedRecord(
            sha: "abc123abc123abc123abc123abc123abc123abc1",
            shortSha: "abc123ab",
            subject: "Fix bug"
        )
        let commits = GitLogParser.parse(input)
        #expect(commits.count == 1)
        #expect(commits[0].sha == "abc123abc123abc123abc123abc123abc123abc1")
        #expect(commits[0].shortSha == "abc123ab")
        #expect(commits[0].subject == "Fix bug")
        #expect(commits[0].author == "Alice")
        #expect(commits[0].authorEmail == "alice@example.com")
        #expect(commits[0].parents.isEmpty)
    }

    @Test("Commit mit einem Parent")
    func commitWithOneParent() {
        let input = makeSeparatedRecord(
            sha: "bbb0000000000000000000000000000000000000",
            parents: "aaa0000000000000000000000000000000000000"
        )
        let commits = GitLogParser.parse(input)
        #expect(commits[0].parents == ["aaa0000000000000000000000000000000000000"])
    }

    @Test("Merge-Commit mit zwei Parents")
    func mergeCommit() {
        let input = makeSeparatedRecord(
            sha: "ccc0000000000000000000000000000000000000",
            parents: "aaa0000000000000000000000000000000000000 bbb0000000000000000000000000000000000000"
        )
        let commits = GitLogParser.parse(input)
        #expect(commits[0].parents.count == 2)
        #expect(commits[0].parents[0] == "aaa0000000000000000000000000000000000000")
        #expect(commits[0].parents[1] == "bbb0000000000000000000000000000000000000")
    }

    @Test("Mehrere Commits")
    func multipleCommits() {
        let r1 = makeSeparatedRecord(sha: "111" + String(repeating: "0", count: 37), subject: "First")
        let r2 = makeSeparatedRecord(sha: "222" + String(repeating: "0", count: 37), subject: "Second")
        let commits = GitLogParser.parse(r1 + r2)
        #expect(commits.count == 2)
        #expect(commits[0].subject == "First")
        #expect(commits[1].subject == "Second")
    }

    @Test("Ref-Namen werden korrekt aufgeteilt")
    func refNames() {
        let input = makeSeparatedRecord(refs: "HEAD -> main, origin/main, tag: v1.0")
        let commits = GitLogParser.parse(input)
        #expect(commits[0].refNames == ["HEAD -> main", "origin/main", "tag: v1.0"])
    }

    @Test("Leere Ref-Namen ergeben leeres Array")
    func emptyRefNames() {
        let input = makeSeparatedRecord(refs: "")
        let commits = GitLogParser.parse(input)
        #expect(commits[0].refNames.isEmpty)
    }

    @Test("Datum wird korrekt geparst")
    func dateParsingValid() {
        let input = makeSeparatedRecord(date: "2024-06-15T10:30:00+00:00")
        let commits = GitLogParser.parse(input)
        let cal = Calendar(identifier: .gregorian)
        let components = cal.dateComponents([.year, .month, .day], from: commits[0].date)
        #expect(components.year == 2024)
        #expect(components.month == 6)
        #expect(components.day == 15)
    }

    @Test("Ungültiges Datum ergibt Date.distantPast")
    func dateParsingInvalid() {
        let input = makeSeparatedRecord(date: "not-a-date")
        let commits = GitLogParser.parse(input)
        #expect(commits[0].date == Date.distantPast)
    }

    @Test("Record mit zu wenigen Feldern wird übersprungen")
    func recordTooFewFields() {
        // Nur 3 Felder statt 9
        let bad = "sha\u{1f}short\u{1f}parent\u{1e}"
        let commits = GitLogParser.parse(bad)
        #expect(commits.isEmpty)
    }

    @Test("Record mit leerem SHA wird übersprungen")
    func recordEmptySha() {
        let input = makeSeparatedRecord(sha: "", shortSha: "")
        let commits = GitLogParser.parse(input)
        #expect(commits.isEmpty)
    }
}

// MARK: - DiffParser

@Suite("DiffParser")
struct DiffParserTests {

    private let sha = "abc123"

    @Test("Leere Ausgabe ergibt leere Dateiliste")
    func emptyDiff() {
        let diff = DiffParser.parse("", sha: sha)
        #expect(diff.sha == sha)
        #expect(diff.files.isEmpty)
    }

    @Test("Ausgabe ohne diff-Zeile ergibt leere Dateiliste")
    func noDiffLine() {
        let diff = DiffParser.parse("some random output\nwithout diff header\n", sha: sha)
        #expect(diff.files.isEmpty)
    }

    @Test("Einfacher Diff wird geparst")
    func simpleDiff() {
        let input = """
        diff --git a/Foo.swift b/Foo.swift
        index abc..def 100644
        --- a/Foo.swift
        +++ b/Foo.swift
        @@ -1,3 +1,4 @@
         context
        -old line
        +new line
        +added line
        """
        let diff = DiffParser.parse(input, sha: sha)
        #expect(diff.files.count == 1)
        let file = diff.files[0]
        #expect(file.oldPath == "Foo.swift")
        #expect(file.newPath == "Foo.swift")
        #expect(file.displayName == "Foo.swift")
        #expect(file.hunks.count == 1)
        let hunk = file.hunks[0]
        #expect(hunk.header == "@@ -1,3 +1,4 @@")
        #expect(hunk.lines.count == 4)
        #expect(hunk.lines[0].type == .context)
        #expect(hunk.lines[1].type == .deletion)
        #expect(hunk.lines[2].type == .addition)
        #expect(hunk.lines[3].type == .addition)
    }

    @Test("Neue Datei wird als isNew erkannt")
    func newFile() {
        let input = """
        diff --git a/New.swift b/New.swift
        new file mode 100644
        --- /dev/null
        +++ b/New.swift
        @@ -0,0 +1,2 @@
        +line1
        +line2
        """
        let diff = DiffParser.parse(input, sha: sha)
        #expect(diff.files.count == 1)
        #expect(diff.files[0].isNew)
        #expect(!diff.files[0].isDeleted)
    }

    @Test("Gelöschte Datei wird als isDeleted erkannt")
    func deletedFile() {
        let input = """
        diff --git a/Old.swift b/Old.swift
        deleted file mode 100644
        --- a/Old.swift
        +++ /dev/null
        @@ -1,1 +0,0 @@
        -gone
        """
        let diff = DiffParser.parse(input, sha: sha)
        #expect(diff.files.count == 1)
        #expect(diff.files[0].isDeleted)
        #expect(!diff.files[0].isNew)
    }

    @Test("Umbenannte Datei hat unterschiedliche old/new Pfade")
    func renamedFile() {
        let input = """
        diff --git a/Old.swift b/New.swift
        similarity index 100%
        rename from Old.swift
        rename to New.swift
        --- a/Old.swift
        +++ b/New.swift
        """
        let diff = DiffParser.parse(input, sha: sha)
        #expect(diff.files.count == 1)
        #expect(diff.files[0].oldPath == "Old.swift")
        #expect(diff.files[0].newPath == "New.swift")
        #expect(diff.files[0].displayName == "Old.swift → New.swift")
    }

    @Test("Mehrere Dateien werden alle geparst")
    func multipleFiles() {
        let input = """
        diff --git a/A.swift b/A.swift
        --- a/A.swift
        +++ b/A.swift
        @@ -1,1 +1,1 @@
        -old
        +new
        diff --git a/B.swift b/B.swift
        --- a/B.swift
        +++ b/B.swift
        @@ -1,1 +1,1 @@
        -x
        +y
        """
        let diff = DiffParser.parse(input, sha: sha)
        #expect(diff.files.count == 2)
        #expect(diff.files[0].oldPath == "A.swift")
        #expect(diff.files[1].oldPath == "B.swift")
    }

    @Test("Mehrere Hunks in einer Datei")
    func multipleHunks() {
        let input = """
        diff --git a/Foo.swift b/Foo.swift
        --- a/Foo.swift
        +++ b/Foo.swift
        @@ -1,2 +1,2 @@
        -line1
        +lineA
        @@ -10,2 +10,2 @@
        -line10
        +lineB
        """
        let diff = DiffParser.parse(input, sha: sha)
        #expect(diff.files[0].hunks.count == 2)
    }

    @Test("Zeilennummern im Hunk sind aufsteigend")
    func hunkLineIds() {
        let input = """
        diff --git a/Foo.swift b/Foo.swift
        --- a/Foo.swift
        +++ b/Foo.swift
        @@ -1,3 +1,3 @@
         ctx
        -del
        +add
        """
        let diff = DiffParser.parse(input, sha: sha)
        let lines = diff.files[0].hunks[0].lines
        #expect(lines[0].id == 0)
        #expect(lines[1].id == 1)
        #expect(lines[2].id == 2)
    }

    @Test("Datei-IDs sind aufsteigend")
    func fileIds() {
        let input = """
        diff --git a/A.swift b/A.swift
        --- a/A.swift
        +++ b/A.swift
        diff --git a/B.swift b/B.swift
        --- a/B.swift
        +++ b/B.swift
        """
        let diff = DiffParser.parse(input, sha: sha)
        #expect(diff.files[0].id == 0)
        #expect(diff.files[1].id == 1)
    }
}

// MARK: - CommitGraphBuilder

@Suite("CommitGraphBuilder")
struct CommitGraphBuilderTests {

    @Test("Leere Commit-Liste ergibt leeres Array")
    func emptyCommits() {
        let rows = CommitGraphBuilder.build(from: [])
        #expect(rows.isEmpty)
    }

    @Test("Einzelner Commit ohne Parents")
    func singleRootCommit() {
        let c = makeCommit(sha: "aaa" + String(repeating: "0", count: 37))
        let rows = CommitGraphBuilder.build(from: [c])
        #expect(rows.count == 1)
        #expect(rows[0].lane == 0)
        #expect(rows[0].laneCount >= 1)
        #expect(rows[0].incoming.isEmpty)
        #expect(rows[0].outgoing.isEmpty)
    }

    @Test("Lineare Historie: Lane bleibt konstant")
    func linearHistory() {
        let shaA = "aaa" + String(repeating: "0", count: 37)
        let shaB = "bbb" + String(repeating: "0", count: 37)
        let shaC = "ccc" + String(repeating: "0", count: 37)
        let c = makeCommit(sha: shaC, parents: [shaB])
        let b = makeCommit(sha: shaB, parents: [shaA])
        let a = makeCommit(sha: shaA, parents: [])
        let rows = CommitGraphBuilder.build(from: [c, b, a])
        #expect(rows[0].lane == 0) // C
        #expect(rows[1].lane == 0) // B
        #expect(rows[2].lane == 0) // A
    }

    @Test("Lineare Historie: Kanten verbinden benachbarte Zeilen")
    func linearEdges() {
        let shaA = "aaa" + String(repeating: "0", count: 37)
        let shaB = "bbb" + String(repeating: "0", count: 37)
        let b = makeCommit(sha: shaB, parents: [shaA])
        let a = makeCommit(sha: shaA, parents: [])
        let rows = CommitGraphBuilder.build(from: [b, a])
        // B outgoing: Kante von Lane 0 nach Lane 0
        #expect(rows[0].outgoing.count == 1)
        #expect(rows[0].outgoing[0].fromLane == 0)
        #expect(rows[0].outgoing[0].toLane == 0)
        // A incoming: Kante von Lane 0 nach Lane 0
        #expect(rows[1].incoming.count == 1)
        #expect(rows[1].incoming[0].fromLane == 0)
        #expect(rows[1].incoming[0].toLane == 0)
        // A hat keine outgoing (Wurzel)
        #expect(rows[1].outgoing.isEmpty)
    }

    @Test("Merge-Commit: outgoing hat zwei Kanten")
    func mergeCommitOutgoing() {
        let shaA = "aaa" + String(repeating: "0", count: 37)
        let shaB = "bbb" + String(repeating: "0", count: 37)
        let shaM = "mmm" + String(repeating: "0", count: 37)
        let m = makeCommit(sha: shaM, parents: [shaB, shaA]) // merge
        let b = makeCommit(sha: shaB, parents: [shaA])
        let a = makeCommit(sha: shaA, parents: [])
        let rows = CommitGraphBuilder.build(from: [m, b, a])
        // Merge-Commit öffnet 2 Lanes nach unten
        #expect(rows[0].outgoing.count == 2)
    }

    @Test("Merge-Commit: laneCount wächst durch zweiten Parent")
    func mergeIncreasesLaneCount() {
        let shaA = "aaa" + String(repeating: "0", count: 37)
        let shaB = "bbb" + String(repeating: "0", count: 37)
        let shaM = "mmm" + String(repeating: "0", count: 37)
        let m = makeCommit(sha: shaM, parents: [shaB, shaA])
        let b = makeCommit(sha: shaB, parents: [shaA])
        let a = makeCommit(sha: shaA, parents: [])
        let rows = CommitGraphBuilder.build(from: [m, b, a])
        // Ab M gibt es mindestens 2 Lanes
        #expect(rows[0].laneCount >= 2)
    }

    @Test("Passthrough-Lane hat incoming und outgoing in derselben Lane")
    func passthroughLane() {
        let shaA = "aaa" + String(repeating: "0", count: 37)
        let shaB = "bbb" + String(repeating: "0", count: 37)
        let shaM = "mmm" + String(repeating: "0", count: 37)
        let m = makeCommit(sha: shaM, parents: [shaB, shaA])
        let b = makeCommit(sha: shaB, parents: [shaA])
        let a = makeCommit(sha: shaA, parents: [])
        let rows = CommitGraphBuilder.build(from: [m, b, a])
        // B (rows[1]) liegt auf Lane 0; Lane 1 (für shaA) muss als Passthrough vorhanden sein
        let bRow = rows[1]
        let passthroughIncoming = bRow.incoming.filter { $0.fromLane == $0.toLane && $0.fromLane != bRow.lane }
        let passthroughOutgoing = bRow.outgoing.filter { $0.fromLane == $0.toLane && $0.fromLane != bRow.lane }
        #expect(!passthroughIncoming.isEmpty)
        #expect(!passthroughOutgoing.isEmpty)
    }

    @Test("Konvergenz: Beide Lanes laufen in B's outgoing zusammen")
    func convergenceInBOutgoing() {
        let shaA = "aaa" + String(repeating: "0", count: 37)
        let shaB = "bbb" + String(repeating: "0", count: 37)
        let shaM = "mmm" + String(repeating: "0", count: 37)
        let m = makeCommit(sha: shaM, parents: [shaB, shaA])
        let b = makeCommit(sha: shaB, parents: [shaA])
        let a = makeCommit(sha: shaA, parents: [])
        let rows = CommitGraphBuilder.build(from: [m, b, a])
        // B (rows[1]) konvergiert Lane 0 → Lane 1 in outgoing, weil shaA schon in Lane 1 liegt
        let bRow = rows[1]
        let convergingEdge = bRow.outgoing.first { $0.fromLane != $0.toLane }
        #expect(convergingEdge != nil)
        // A (rows[2]) hat genau eine einlaufende Kante (Lane 1 — Lane 0 ist bereits frei)
        let aRow = rows[2]
        #expect(aRow.incoming.count == 1)
    }

    @Test("Keine laneColors out-of-bounds (viele Lanes)")
    func manyLanesNocrash() {
        // Erstellt einen Merge mit 4 Eltern → 5 Lanes
        let parents = (0..<4).map { "p\($0)" + String(repeating: "0", count: 38) }
        let merge = makeCommit(sha: "mmm" + String(repeating: "0", count: 37), parents: parents)
        let roots = parents.map { makeCommit(sha: $0) }
        let commits = [merge] + roots
        let rows = CommitGraphBuilder.build(from: commits)
        #expect(rows.count == commits.count)
    }
}

// MARK: - BookmarkNode / [BookmarkNode]

@Suite("BookmarkNode")
struct BookmarkNodeTests {

    private func makeRepo(name: String = "Repo") -> RepositoryBookmark {
        RepositoryBookmark(name: name, path: URL(fileURLWithPath: "/tmp/\(name)"))
    }

    @Test("displayName für Ordner und Repository")
    func displayName() {
        let folder = BookmarkNode.folder(BookmarkFolder(name: "Work"))
        let repo = BookmarkNode.repository(makeRepo(name: "MyRepo"))
        #expect(folder.displayName == "Work")
        #expect(repo.displayName == "MyRepo")
    }

    @Test("isFolder erkennt Ordner korrekt")
    func isFolder() {
        let folder = BookmarkNode.folder(BookmarkFolder(name: "F"))
        let repo = BookmarkNode.repository(makeRepo())
        #expect(folder.isFolder)
        #expect(!repo.isFolder)
    }

    @Test("children gibt Kinder eines Ordners zurück")
    func children() {
        let child = BookmarkNode.repository(makeRepo())
        let folder = BookmarkNode.folder(BookmarkFolder(name: "F", children: [child]))
        #expect(folder.children?.count == 1)
        #expect(BookmarkNode.repository(makeRepo()).children == nil)
    }

    @Test("allFolders findet Ordner rekursiv")
    func allFolders() {
        let inner = BookmarkFolder(name: "Inner")
        let outer = BookmarkFolder(name: "Outer", children: [.folder(inner)])
        let tree: [BookmarkNode] = [.folder(outer), .repository(makeRepo())]
        let folders = tree.allFolders()
        #expect(folders.count == 2)
        #expect(folders.map(\.name).contains("Outer"))
        #expect(folders.map(\.name).contains("Inner"))
    }

    @Test("allFolders auf leerem Baum")
    func allFoldersEmpty() {
        let tree: [BookmarkNode] = []
        #expect(tree.allFolders().isEmpty)
    }

    @Test("findRepository findet Repo auf Root-Ebene")
    func findRepositoryRoot() {
        let repo = makeRepo()
        let tree: [BookmarkNode] = [.repository(repo)]
        let found = tree.findRepository(id: repo.id)
        #expect(found?.id == repo.id)
    }

    @Test("findRepository findet Repo in verschachteltem Ordner")
    func findRepositoryNested() {
        let repo = makeRepo()
        let folder = BookmarkFolder(name: "F", children: [.repository(repo)])
        let tree: [BookmarkNode] = [.folder(folder)]
        let found = tree.findRepository(id: repo.id)
        #expect(found?.id == repo.id)
    }

    @Test("findRepository gibt nil zurück wenn nicht vorhanden")
    func findRepositoryMissing() {
        let tree: [BookmarkNode] = [.repository(makeRepo())]
        let found = tree.findRepository(id: UUID())
        #expect(found == nil)
    }

    @Test("remove löscht Knoten auf Root-Ebene")
    func removeFromRoot() {
        let repo = makeRepo()
        var tree: [BookmarkNode] = [.repository(repo)]
        let removed = tree.remove(id: repo.id)
        #expect(removed != nil)
        #expect(tree.isEmpty)
    }

    @Test("remove löscht Knoten aus Ordner")
    func removeFromFolder() {
        let repo = makeRepo()
        let folder = BookmarkFolder(name: "F", children: [.repository(repo)])
        var tree: [BookmarkNode] = [.folder(folder)]
        tree.remove(id: repo.id)
        #expect(tree[0].children?.isEmpty == true)
    }

    @Test("remove gibt nil zurück wenn nicht vorhanden")
    func removeMissing() {
        var tree: [BookmarkNode] = [.repository(makeRepo())]
        let removed = tree.remove(id: UUID())
        #expect(removed == nil)
        #expect(tree.count == 1)
    }

    @Test("rename ändert Namen eines Repositories")
    func renameRepository() {
        let repo = makeRepo(name: "Old")
        var tree: [BookmarkNode] = [.repository(repo)]
        tree.rename(id: repo.id, to: "New")
        #expect(tree[0].displayName == "New")
    }

    @Test("rename ändert Namen eines Ordners")
    func renameFolder() {
        let folder = BookmarkFolder(name: "OldFolder")
        var tree: [BookmarkNode] = [.folder(folder)]
        tree.rename(id: folder.id, to: "NewFolder")
        #expect(tree[0].displayName == "NewFolder")
    }

    @Test("rename ändert Namen in verschachteltem Ordner")
    func renameNested() {
        let repo = makeRepo(name: "Deep")
        let inner = BookmarkFolder(name: "Inner", children: [.repository(repo)])
        let outer = BookmarkFolder(name: "Outer", children: [.folder(inner)])
        var tree: [BookmarkNode] = [.folder(outer)]
        tree.rename(id: repo.id, to: "Renamed")
        let found = tree.findRepository(id: repo.id)
        #expect(found?.name == "Renamed")
    }

    @Test("move verschiebt Knoten in Ordner")
    func moveToFolder() {
        let repo = makeRepo()
        let targetFolder = BookmarkFolder(name: "Target")
        var tree: [BookmarkNode] = [.repository(repo), .folder(targetFolder)]
        tree.move(id: repo.id, toFolder: targetFolder.id)
        #expect(tree.count == 1)
        #expect(tree[0].children?.count == 1)
    }

    @Test("move auf Root-Ebene (targetFolderID = nil)")
    func moveToRoot() {
        let repo = makeRepo()
        let folder = BookmarkFolder(name: "F", children: [.repository(repo)])
        var tree: [BookmarkNode] = [.folder(folder)]
        tree.move(id: repo.id, toFolder: nil)
        #expect(tree.count == 2)
        #expect(tree[0].children?.isEmpty == true)
    }

    @Test("updateRepositoryPath aktualisiert Pfad")
    func updatePath() {
        let repo = makeRepo()
        let newURL = URL(fileURLWithPath: "/new/path")
        var tree: [BookmarkNode] = [.repository(repo)]
        tree.updateRepositoryPath(id: repo.id, newPath: newURL)
        let updated = tree.findRepository(id: repo.id)
        #expect(updated?.path == newURL)
    }

    @Test("updateRepositoryPath in verschachteltem Ordner")
    func updatePathNested() {
        let repo = makeRepo()
        let newURL = URL(fileURLWithPath: "/deep/path")
        let folder = BookmarkFolder(name: "F", children: [.repository(repo)])
        var tree: [BookmarkNode] = [.folder(folder)]
        tree.updateRepositoryPath(id: repo.id, newPath: newURL)
        let found = tree.findRepository(id: repo.id)
        #expect(found?.path == newURL)
    }

    @Test("Kein Endlosrekursion bei append (Regressionstest)")
    func noInfiniteRecursionOnAppend() {
        // Testet, dass [BookmarkNode].append(_:) nicht auf sich selbst zeigt.
        var tree: [BookmarkNode] = []
        let repo = BookmarkNode.repository(makeRepo())
        // Würde bei dem alten Bug einen Stack Overflow verursachen
        tree.append(repo)
        #expect(tree.count == 1)
    }

    // MARK: Umsortieren / Verschachteln

    private func ids(_ nodes: [BookmarkNode]) -> [UUID] { nodes.map(\.id) }

    @Test("move vor/nach: Umsortieren auf Root-Ebene in beide Richtungen")
    func reorderRoot() {
        let a = makeRepo(name: "A"), b = makeRepo(name: "B"), c = makeRepo(name: "C")
        var tree: [BookmarkNode] = [.repository(a), .repository(b), .repository(c)]
        let moved1 = tree.move(id: a.id, to: .after(c.id))
        #expect(moved1)
        #expect(ids(tree) == [b.id, c.id, a.id])
        let moved2 = tree.move(id: a.id, to: .before(b.id))
        #expect(moved2)
        #expect(ids(tree) == [a.id, b.id, c.id])
        let moved3 = tree.move(id: c.id, to: .before(a.id))
        #expect(moved3)
        #expect(ids(tree) == [c.id, a.id, b.id])
    }

    @Test("move vor/nach innerhalb eines verschachtelten Ordners")
    func reorderNested() {
        let a = makeRepo(name: "A"), b = makeRepo(name: "B")
        let inner = BookmarkFolder(name: "Inner", children: [.repository(a), .repository(b)])
        var tree: [BookmarkNode] = [.folder(BookmarkFolder(name: "Outer", children: [.folder(inner)]))]
        let moved4 = tree.move(id: b.id, to: .before(a.id))
        #expect(moved4)
        #expect(ids(tree.folder(id: inner.id)?.children ?? []) == [b.id, a.id])
    }

    @Test("move zieht Element aus Ordner neben einen Root-Knoten")
    func moveOutOfFolderBeforeRoot() {
        let repo = makeRepo(name: "R"), other = makeRepo(name: "O")
        let folder = BookmarkFolder(name: "F", children: [.repository(repo)])
        var tree: [BookmarkNode] = [.folder(folder), .repository(other)]
        let moved5 = tree.move(id: repo.id, to: .before(other.id))
        #expect(moved5)
        #expect(ids(tree) == [folder.id, repo.id, other.id])
    }

    @Test("move verschachtelt einen Ordner in einen anderen samt Inhalt")
    func moveFolderIntoFolder() {
        let repo = makeRepo()
        let child = BookmarkFolder(name: "Child", children: [.repository(repo)])
        let target = BookmarkFolder(name: "Target")
        var tree: [BookmarkNode] = [.folder(child), .folder(target)]
        let moved6 = tree.move(id: child.id, to: .into(target.id))
        #expect(moved6)
        #expect(tree.count == 1)
        #expect(tree.folder(id: target.id)?.children.first?.id == child.id)
        #expect(tree.findRepository(id: repo.id) != nil)
    }

    @Test("move ans Ende der Root-Ebene")
    func moveRootEnd() {
        let repo = makeRepo(), other = makeRepo(name: "O")
        let folder = BookmarkFolder(name: "F", children: [.repository(repo)])
        var tree: [BookmarkNode] = [.folder(folder), .repository(other)]
        let moved7 = tree.move(id: repo.id, to: .rootEnd)
        #expect(moved7)
        #expect(ids(tree) == [folder.id, other.id, repo.id])
    }

    @Test("move: Ordner in sich selbst oder eigenen Unterordner wird abgelehnt, nichts geht verloren")
    func moveFolderIntoOwnSubtree() {
        let repo = makeRepo()
        let inner = BookmarkFolder(name: "Inner", children: [.repository(repo)])
        let outer = BookmarkFolder(name: "Outer", children: [.folder(inner)])
        var tree: [BookmarkNode] = [.folder(outer)]
        let before = tree
        let moved8 = tree.move(id: outer.id, to: .into(outer.id))
        #expect(!moved8)
        let moved9 = tree.move(id: outer.id, to: .into(inner.id))
        #expect(!moved9)
        let moved10 = tree.move(id: outer.id, to: .before(repo.id))
        #expect(!moved10)
        let moved11 = tree.move(id: outer.id, to: .after(outer.id))
        #expect(!moved11)
        #expect(tree == before)
    }

    @Test("move mit unbekannter ID ändert nichts")
    func moveUnknown() {
        var tree: [BookmarkNode] = [.repository(makeRepo())]
        let before = tree
        let moved12 = tree.move(id: UUID(), to: .rootEnd)
        #expect(!moved12)
        #expect(tree == before)
    }

    @Test("move mit unbekanntem Ziel verliert den Knoten nicht")
    func moveUnknownTarget() {
        let repo = makeRepo()
        var tree: [BookmarkNode] = [.repository(repo)]
        let moved13 = tree.move(id: repo.id, to: .into(UUID()))
        #expect(moved13)
        #expect(tree.findRepository(id: repo.id) != nil)
    }

    @Test("addFolder legt Unterordner an und isDescendant/folderTree liefern Tiefen")
    func addSubfolder() {
        let parent = BookmarkFolder(name: "P")
        let sub = BookmarkFolder(name: "S")
        let subsub = BookmarkFolder(name: "SS")
        var tree: [BookmarkNode] = [.folder(parent)]
        tree.addFolder(sub, inFolder: parent.id)
        tree.addFolder(subsub, inFolder: sub.id)
        tree.addFolder(BookmarkFolder(name: "Root"), inFolder: nil)
        #expect(tree.count == 2)
        #expect(tree.isDescendant(subsub.id, of: parent.id))
        #expect(!tree.isDescendant(parent.id, of: parent.id))
        #expect(!tree.isDescendant(parent.id, of: sub.id))
        let depths = tree.folderTree().map { "\($0.folder.name)\($0.depth)" }
        #expect(depths == ["P0", "S1", "SS2", "Root0"])
    }
}

// MARK: - BookmarkStore

@Suite("BookmarkStore")
struct BookmarkStoreTests {

    private func tempStore() -> (BookmarkStore, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("json")
        return (BookmarkStore(fileURL: url), url)
    }

    @Test("Laden wenn Datei fehlt ergibt leeres Array")
    func loadMissingFile() {
        let (store, _) = tempStore()
        let nodes = store.load()
        #expect(nodes.isEmpty)
    }

    @Test("Laden einer korrupten Datei ergibt leeres Array")
    func loadCorruptFile() throws {
        let (store, url) = tempStore()
        try "this is not json".data(using: .utf8)!.write(to: url)
        let nodes = store.load()
        #expect(nodes.isEmpty)
    }

    @Test("Speichern und Laden: Round-Trip")
    func roundTrip() {
        let (store, _) = tempStore()
        let repo = RepositoryBookmark(name: "TestRepo", path: URL(fileURLWithPath: "/tmp/repo"))
        let folder = BookmarkFolder(name: "Work", children: [.repository(repo)])
        let original: [BookmarkNode] = [.folder(folder), .repository(repo)]
        store.save(original)
        let loaded = store.load()
        #expect(loaded.count == 2)
        #expect(loaded[0].displayName == "Work")
        #expect(loaded[1].displayName == "TestRepo")
    }

    @Test("Speichern überschreibt vorhandene Datei")
    func saveOverwrites() {
        let (store, _) = tempStore()
        let r1 = RepositoryBookmark(name: "First", path: URL(fileURLWithPath: "/a"))
        let r2 = RepositoryBookmark(name: "Second", path: URL(fileURLWithPath: "/b"))
        store.save([.repository(r1)])
        store.save([.repository(r2)])
        let loaded = store.load()
        #expect(loaded.count == 1)
        #expect(loaded[0].displayName == "Second")
    }

    @Test("Tief verschachtelter Baum überlebt Round-Trip")
    func deepNestedRoundTrip() {
        let (store, _) = tempStore()
        let repo = RepositoryBookmark(name: "Deep", path: URL(fileURLWithPath: "/d"))
        let inner = BookmarkFolder(name: "Inner", children: [.repository(repo)])
        let outer = BookmarkFolder(name: "Outer", children: [.folder(inner)])
        store.save([.folder(outer)])
        let loaded = store.load()
        let found = loaded.findRepository(id: repo.id)
        #expect(found?.name == "Deep")
    }
}

// MARK: - GitError

@Suite("GitError")
struct GitErrorTests {

    @Test("gitNotFound hat nicht-leere Fehlermeldung")
    func gitNotFoundDescription() {
        #expect(GitError.gitNotFound.errorDescription?.isEmpty == false)
    }

    @Test("nonZeroExit enthält Exit-Code in der Meldung")
    func nonZeroExitCode() {
        let err = GitError.nonZeroExit(code: 128, stderr: "")
        #expect(err.errorDescription?.contains("128") == true)
    }

    @Test("nonZeroExit enthält Stderr in der Meldung")
    func nonZeroExitStderr() {
        let err = GitError.nonZeroExit(code: 1, stderr: "fatal: not a git repository")
        #expect(err.errorDescription?.contains("fatal: not a git repository") == true)
    }
}

// MARK: - GitRunner — Nebenläufigkeit

@Suite("GitRunner — Nebenläufigkeit")
struct GitRunnerConcurrencyTests {

    @Test("N gleichzeitige Aufrufe sind deutlich schneller als N serielle Aufrufe")
    func concurrentCallsAreFasterThanSerial() async throws {
        let count = 5

        let serialStart = Date()
        for _ in 0..<count {
            _ = try await GitRunner.shared.run(["--version"])
        }
        let serialDuration = Date().timeIntervalSince(serialStart)

        let concurrentStart = Date()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<count {
                group.addTask { _ = try? await GitRunner.shared.run(["--version"]) }
            }
        }
        let concurrentDuration = Date().timeIntervalSince(concurrentStart)

        // Bei einer (fehlerhaften) Serialisierung durch den Actor-Executor wäre die
        // parallele Variante nicht schneller als die serielle. Großzügiger Spielraum
        // gegen CI-Schwankungen, erkennt aber echte Serialisierung zuverlässig.
        #expect(concurrentDuration < serialDuration * 0.6)
    }
}

@Suite("GitRunner — PATH-Ergänzung für GUI-Start")
struct GitRunnerAugmentedPathTests {

    @Test("Fehlende Homebrew-/Standardpfade werden vorangestellt")
    func addsMissingPaths() {
        let result = GitRunner.augmentedPath(current: "/usr/bin:/bin")
        #expect(result == "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin")
    }

    @Test("Bereits vorhandene Pfade werden nicht doppelt hinzugefügt")
    func doesNotDuplicateExistingPaths() {
        let result = GitRunner.augmentedPath(current: "/opt/homebrew/bin:/usr/bin:/bin")
        #expect(result == "/opt/homebrew/sbin:/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin")
    }

    @Test("Sind alle Pfade schon vorhanden, bleibt der String unverändert")
    func unchangedWhenAllPathsPresent() {
        let current = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin"
        #expect(GitRunner.augmentedPath(current: current) == current)
    }

    @Test("nil ergibt den Standard-Fallback plus Homebrew-Pfade")
    func nilYieldsFallbackPlusExtras() {
        let result = GitRunner.augmentedPath(current: nil)
        #expect(result == "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin")
    }
}

// MARK: - GitService Integration

private func sh(_ args: String...) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = args
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
}

@Suite("GitService Integration")
@MainActor
struct GitServiceIntegrationTests {
    let repoURL: URL

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("git-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init")
        try sh("git", "-C", repoURL.path, "config", "user.email", "test@example.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "Tester")
        let readme = repoURL.appendingPathComponent("README.md")
        try "# Test\n".write(to: readme, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Initial commit")
    }

    @Test("loadCommits liefert Initial-Commit")
    func loadCommitsNonEmpty() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let commits = try await svc.loadCommits()
        #expect(!commits.isEmpty)
        #expect(commits[0].subject == "Initial commit")
        #expect(commits[0].sha.count == 40)
    }

    @Test("loadBranches liefert aktuellen Branch")
    func loadBranchesHasCurrentBranch() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let branches = try await svc.loadBranches()
        let hasCurrent = branches.contains { $0.isCurrent }
        #expect(!branches.isEmpty)
        #expect(hasCurrent)
    }

    @Test("loadBranches: tipSha ist 40-stellig")
    func branchTipShaIsFullLength() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let branches = try await svc.loadBranches()
        let allFull = branches.allSatisfy { $0.tipSha.count == 40 }
        #expect(allFull)
    }

    @Test("loadBranches: lastCommitDate entspricht dem Datum des Spitzen-Commits")
    func branchLastCommitDateMatchesTipCommit() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let commits = try await svc.loadCommits()
        let branches = try await svc.loadBranches()
        for branch in branches {
            let date = try #require(branch.lastCommitDate)
            let tip = try #require(commits.first { $0.sha == branch.tipSha })
            // Commit.date ist das Autor-Datum, lastCommitDate das Committer-Datum —
            // bei Test-Commits ohne Rebase/Amend liegen beide praktisch gleichauf.
            #expect(abs(date.timeIntervalSince(tip.date)) < 5)
        }
    }

    @Test("Branch-tipSha stimmt mit Commit-SHA überein")
    func branchTipMatchesCommit() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let commits = try await svc.loadCommits()
        let branches = try await svc.loadBranches()
        let commitSHAs = Set(commits.map { $0.sha })
        for branch in branches where !branch.isRemote {
            let tipSha = branch.tipSha
            #expect(commitSHAs.contains(tipSha))
        }
    }

    @Test("loadTags gibt leeres Array für Repo ohne Tags")
    func loadTagsEmpty() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let tags = try await svc.loadTags()
        #expect(tags.isEmpty)
    }

    @Test("loadTags liefert annotierten Tag")
    func loadTagsWithAnnotated() async throws {
        try sh("git", "-C", repoURL.path, "tag", "-a", "v1.0", "-m", "Release 1.0")
        let svc = GitService(repositoryPath: repoURL)
        let tags = try await svc.loadTags()
        let hasV1 = tags.contains { $0.name == "v1.0" }
        #expect(hasV1)
    }

    @Test("loadDiff liefert CommitDiff für bekannten SHA")
    func loadDiffForCommit() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let commits = try await svc.loadCommits()
        guard let firstSha = commits.first?.sha else { Issue.record("Kein Commit"); return }
        let diff = try await svc.loadDiff(sha: firstSha)
        let diffSha = diff.sha
        #expect(diffSha == firstSha)
    }

    @Test("hasRemote gibt false zurück ohne konfigurierten Remote")
    func hasRemoteFalse() async {
        let svc = GitService(repositoryPath: repoURL)
        let result = await svc.hasRemote()
        #expect(!result)
    }

    @Test("remoteName gibt nil zurück ohne konfigurierten Remote")
    func remoteNameNil() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let name = try await svc.remoteName()
        #expect(name == nil)
    }

    @Test("aheadBehind gibt nil zurück ohne Upstream")
    func aheadBehindNoUpstream() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let result = try await svc.aheadBehind()
        #expect(result == nil)
    }

    @Test("loadSingleCommit liefert Commit für bekannten SHA")
    func loadSingleCommitBySha() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let commits = try await svc.loadCommits()
        guard let first = commits.first else { Issue.record("Kein Commit"); return }
        let firstSha = first.sha
        let firstSubject = first.subject
        let single = await svc.loadSingleCommit(sha: firstSha)
        let singleSha = single?.sha
        let singleSubject = single?.subject
        #expect(singleSha == firstSha)
        #expect(singleSubject == firstSubject)
    }

    @Test("loadSingleCommit gibt nil für unbekannten SHA")
    func loadSingleCommitUnknownSha() async {
        let svc = GitService(repositoryPath: repoURL)
        let result = await svc.loadSingleCommit(sha: String(repeating: "0", count: 40))
        #expect(result == nil)
    }

    @Test("loadCommits(shas:) lädt mehrere Commits in einem Aufruf")
    func loadCommitsBySHAsMultiple() async throws {
        let f = repoURL.appendingPathComponent("second.txt")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Second commit")

        let svc = GitService(repositoryPath: repoURL)
        let all = try await svc.loadCommits()
        #expect(all.count == 2)

        let shas = all.map(\.sha)
        let loaded = try await svc.loadCommits(shas: shas)
        #expect(Set(loaded.map(\.sha)) == Set(shas))
    }

    @Test("loadCommits(shas:) toleriert doppelte SHAs")
    func loadCommitsBySHAsDuplicates() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let first = try await svc.loadCommits().first!
        let loaded = try await svc.loadCommits(shas: [first.sha, first.sha])
        #expect(loaded.allSatisfy { $0.sha == first.sha })
    }

    @Test("loadCommits(shas:) mit leerem Array gibt leeres Ergebnis ohne git-Aufruf")
    func loadCommitsBySHAsEmpty() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let loaded = try await svc.loadCommits(shas: [])
        #expect(loaded.isEmpty)
    }
}

// MARK: - RepositoryViewModel

@Suite("RepositoryViewModel")
@MainActor
struct RepositoryViewModelTests {

    private func makeBookmark() -> RepositoryBookmark {
        RepositoryBookmark(name: "test", path: URL(fileURLWithPath: "/tmp/nonexistent"))
    }

    @Test("selectedCommit ist nil ohne Auswahl")
    func selectedCommitNilInitially() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        #expect(vm.selectedCommitID == nil)
        #expect(vm.selectedCommit == nil)
    }

    @Test("selectCommit(bySha:) wählt Commit per vollem SHA aus")
    func selectByFullSha() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        let sha = "abc123abc123abc123abc123abc123abc123abc1"
        vm.commits = [makeCommit(sha: sha)]
        vm.selectCommit(bySha: sha)
        #expect(vm.selectedCommitID == sha)
    }

    @Test("selectCommit(bySha:) wählt Commit per Kurzform-SHA aus")
    func selectByShortSha() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        let sha = "abc123abc123abc123abc123abc123abc123abc1"
        vm.commits = [makeCommit(sha: sha)]
        vm.selectCommit(bySha: "abc123ab")
        #expect(vm.selectedCommitID == sha)
    }

    @Test("selectCommit(bySha:) setzt scrollTargetID auf den gefundenen Commit")
    func selectSetsScrollTarget() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        let sha = "abc123abc123abc123abc123abc123abc123abc1"
        vm.commits = [makeCommit(sha: sha)]
        vm.selectCommit(bySha: sha)
        #expect(vm.scrollTargetID == sha)
    }

    @Test("selectCommit(bySha:) erhöht scrollRequestToken")
    func selectIncrementsToken() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        let sha = "abc123abc123abc123abc123abc123abc123abc1"
        vm.commits = [makeCommit(sha: sha)]
        vm.selectCommit(bySha: sha)
        #expect(vm.scrollRequestToken == 1)
    }

    @Test("selectCommit(bySha:) erhöht Token bei wiederholtem Klick auf denselben Commit")
    func selectSameShaIncrementsTokenTwice() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        let sha = "abc123abc123abc123abc123abc123abc123abc1"
        vm.commits = [makeCommit(sha: sha)]
        vm.selectCommit(bySha: sha)
        vm.selectCommit(bySha: sha)
        #expect(vm.scrollRequestToken == 2)
    }

    @Test("selectCommit(bySha:) setzt branchJumpMessage für fehlenden Commit")
    func selectMissingCommitSetsMessage() async throws {
        let vm = RepositoryViewModel(repository: makeBookmark())
        vm.commits = []
        vm.selectCommit(bySha: "deadbeefdeadbeefdeadbeefdeadbeefdeadbee1")
        // Die Suche nach dem Commit läuft asynchron (Hinweis „wird gesucht…" bzw. Ergebnis)
        for _ in 0..<100 {
            if vm.branchJumpMessage != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(vm.branchJumpMessage != nil)
        #expect(vm.selectedCommitID == nil)
        #expect(vm.scrollRequestToken == 0)
    }

    @Test("selectCommit(bySha:) setzt keine Meldung während isLoading")
    func selectMissingDuringLoadingNoMessage() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        vm.commits = []
        vm.isLoading = true
        vm.selectCommit(bySha: "deadbeefdeadbeefdeadbeefdeadbeefdeadbee1")
        #expect(vm.branchJumpMessage == nil)
        #expect(vm.selectedCommitID == nil)
    }

    @Test("selectedCommit gibt richtigen Commit nach selectCommit zurück")
    func selectedCommitAfterSelect() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        let sha = "abc123abc123abc123abc123abc123abc123abc1"
        vm.commits = [makeCommit(sha: sha, subject: "Wichtiger Fix")]
        vm.selectCommit(bySha: sha)
        #expect(vm.selectedCommit?.sha == sha)
        #expect(vm.selectedCommit?.subject == "Wichtiger Fix")
    }

    @Test("Präfix-Matching bevorzugt exakten Treffer bei Ambiguität")
    func exactMatchPreferredOverPrefix() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        let sha1 = "abc1230000000000000000000000000000000001"
        let sha2 = "abc123abc123abc123abc123abc123abc123abc1"
        vm.commits = [makeCommit(sha: sha1), makeCommit(sha: sha2)]
        vm.selectCommit(bySha: sha2) // exakter Treffer
        #expect(vm.selectedCommitID == sha2)
    }
}


// MARK: - AppSettings

@Suite("AppSettings")
struct AppSettingsTests {

    @Test("Standardwert ist 2000")
    func defaultBatchSize() {
        withIsolatedSettings { settings in
            #expect(settings.commitBatchSize == AppSettings.defaultCommitBatchSize)
        }
    }

    @Test("Gespeicherter Wert wird korrekt gelesen")
    func storedValueIsRead() {
        withIsolatedSettings { settings in
            settings.defaults.set(500, forKey: AppSettings.commitBatchSizeKey)
            #expect(settings.commitBatchSize == 500)
        }
    }

    @Test("Minimumwert wird durchgesetzt")
    func minimumEnforced() {
        withIsolatedSettings { settings in
            // commitBatchSize gibt mindestens minimumCommitBatchSize zurück
            settings.defaults.set(1, forKey: AppSettings.commitBatchSizeKey)
            #expect(settings.commitBatchSize == AppSettings.minimumCommitBatchSize)
        }
    }

    @Test("Wert 0 (nie gesetzt) ergibt Default")
    func zeroYieldsDefault() {
        withIsolatedSettings { settings in
            settings.defaults.set(0, forKey: AppSettings.commitBatchSizeKey)
            #expect(settings.commitBatchSize == AppSettings.defaultCommitBatchSize)
        }
    }
}

// MARK: - GitService Paging (Integration)

@Suite("GitService Paging")
@MainActor
struct GitServicePagingTests {

    let repoURL: URL

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("git-paging-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init")
        try sh("git", "-C", repoURL.path, "config", "user.email", "test@example.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "Tester")
        // 8 Commits erstellen
        for i in 1...8 {
            let file = repoURL.appendingPathComponent("file\(i).txt")
            try "content\(i)".write(to: file, atomically: true, encoding: .utf8)
            try sh("git", "-C", repoURL.path, "add", ".")
            try sh("git", "-C", repoURL.path, "commit", "-m", "Commit \(i)")
        }
    }

    @Test("loadCommits(limit:skip:0) liefert erste Seite")
    func firstPage() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let page = try await svc.loadCommits(limit: 3, skip: 0)
        #expect(page.count == 3)
    }

    @Test("loadCommits mit skip überspringt erste N Commits")
    func secondPage() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let page1 = try await svc.loadCommits(limit: 3, skip: 0)
        let page2 = try await svc.loadCommits(limit: 3, skip: 3)
        // Kein Commit darf in beiden Seiten vorkommen
        let shas1 = Set(page1.map(\.sha))
        let shas2 = Set(page2.map(\.sha))
        #expect(shas1.isDisjoint(with: shas2))
    }

    @Test("Letzte Seite liefert weniger als limit (Ende erkannt)")
    func lastPageSmallerThanLimit() async throws {
        let svc = GitService(repositoryPath: repoURL)
        // 8 Commits, skip 6 → noch 2 übrig
        let lastPage = try await svc.loadCommits(limit: 5, skip: 6)
        #expect(lastPage.count == 2)
        #expect(lastPage.count < 5)
    }

    @Test("skip jenseits aller Commits ergibt leeres Array")
    func skipBeyondEnd() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let page = try await svc.loadCommits(limit: 10, skip: 100)
        #expect(page.isEmpty)
    }

    @Test("Alle Seiten zusammen ergeben alle Commits ohne Duplikate")
    func allPagesNoOverlap() async throws {
        let svc = GitService(repositoryPath: repoURL)
        var all: [Commit] = []
        var skip = 0
        let pageSize = 3
        while true {
            let page = try await svc.loadCommits(limit: pageSize, skip: skip)
            all.append(contentsOf: page)
            skip += page.count
            if page.count < pageSize { break }
        }
        let unique = Set(all.map(\.sha))
        #expect(unique.count == all.count)   // keine Duplikate
        #expect(all.count == 8)              // alle 8 Commits
    }
}

// MARK: - RepositoryViewModel Paging

@Suite("RepositoryViewModel Paging")
@MainActor
struct RepositoryViewModelPagingTests {

    private func makeBookmark() -> RepositoryBookmark {
        RepositoryBookmark(name: "test", path: URL(fileURLWithPath: "/tmp/nonexistent"))
    }

    @Test("canLoadMore ist initial true")
    func canLoadMoreInitial() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        #expect(vm.canLoadMore)
    }

    @Test("isLoadingMore ist initial false")
    func isLoadingMoreInitial() {
        let vm = RepositoryViewModel(repository: makeBookmark())
        #expect(!vm.isLoadingMore)
    }

    @Test("loadMore() tut nichts wenn isLoading=true")
    func loadMoreBlockedDuringLoad() async {
        let vm = RepositoryViewModel(repository: makeBookmark())
        vm.isLoading = true
        // Sollte keine Exception werfen und isLoadingMore false lassen
        await vm.loadMore()
        #expect(!vm.isLoadingMore)
    }

    @Test("loadMore() tut nichts wenn canLoadMore=false")
    func loadMoreBlockedWhenNoMore() async {
        let vm = RepositoryViewModel(repository: makeBookmark())
        vm.canLoadMore = false
        await vm.loadMore()
        #expect(!vm.isLoadingMore)
    }
}

// MARK: - RepositoryViewModel Integration (load / loadMore)

@Suite("RepositoryViewModel Integration")
@MainActor
struct RepositoryViewModelIntegrationTests {

    let repoURL: URL
    let bookmark: RepositoryBookmark

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vm-integration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init")
        try sh("git", "-C", repoURL.path, "config", "user.email", "test@example.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "Tester")
        for i in 1...3 {
            let file = repoURL.appendingPathComponent("f\(i).txt")
            try "x".write(to: file, atomically: true, encoding: .utf8)
            try sh("git", "-C", repoURL.path, "add", ".")
            try sh("git", "-C", repoURL.path, "commit", "-m", "Commit \(i)")
        }
        bookmark = RepositoryBookmark(name: "Test", path: repoURL)
    }

    @Test("load() füllt commits, branches, tags")
    func loadFillsData() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        #expect(!vm.commits.isEmpty)
        #expect(!vm.branches.isEmpty)
        #expect(vm.isLoading == false)
        #expect(vm.errorMessage == nil)
    }

    @Test("load() baut graphRows auf")
    func loadBuildsGraph() async {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        #expect(vm.graphRows.count == vm.commits.count)
    }

    @Test("load() setzt canLoadMore=false für kleines Repo")
    func loadSetsCanLoadMoreFalse() async {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        // 3 Commits < pageSize (min 100) → kein weiteres Laden
        #expect(vm.canLoadMore == false)
    }

    @Test("loadMore() mit canLoadMore=true läuft ohne Fehler durch")
    func loadMoreFullPath() async {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        // Manuell zurücksetzen, damit der Guard passiert
        vm.canLoadMore = true
        await vm.loadMore()
        // Nächste Seite ist leer → canLoadMore wird false gesetzt
        #expect(vm.canLoadMore == false)
        #expect(vm.isLoadingMore == false)
    }
}

// MARK: - RepositoryViewModel — Branch-Checkout (Integration)

@Suite("RepositoryViewModel — Branch-Checkout")
@MainActor
struct RepositoryViewModelCheckoutTests {

    let repoURL: URL
    let bookmark: RepositoryBookmark

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vm-checkout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init", "-b", "main")
        try sh("git", "-C", repoURL.path, "config", "user.email", "test@example.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "Tester")
        let f = repoURL.appendingPathComponent("shared.txt")
        try "main-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Initial commit")
        try sh("git", "-C", repoURL.path, "checkout", "-b", "feature")
        try "feature-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "commit", "-am", "feature change")
        try sh("git", "-C", repoURL.path, "checkout", "main")
        bookmark = RepositoryBookmark(name: "Test", path: repoURL)
    }

    @Test("requestCheckout wechselt direkt bei sauberem Arbeitsverzeichnis")
    func requestCheckoutSwitchesDirectlyWhenClean() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { $0.name == "feature" })

        await vm.requestCheckout(feature)

        #expect(vm.pendingCheckoutBranch == nil)
        #expect(vm.checkoutErrorMessage == nil)
        let svc = GitService(repositoryPath: repoURL)
        #expect(await svc.currentBranch() == "feature")
    }

    @Test("requestCheckout löst bei kollidierenden Änderungen den Warndialog aus")
    func requestCheckoutSetsPendingBranchWhenDirty() async throws {
        let f = repoURL.appendingPathComponent("shared.txt")
        try "local-uncommitted".write(to: f, atomically: true, encoding: .utf8)

        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { $0.name == "feature" })

        await vm.requestCheckout(feature)

        #expect(vm.pendingCheckoutBranch?.name == "feature")
        let svc = GitService(repositoryPath: repoURL)
        #expect(await svc.currentBranch() == "main")
    }

    @Test("confirmCheckoutDiscardingChanges verwirft Änderungen und wechselt")
    func confirmCheckoutDiscardsAndSwitches() async throws {
        let f = repoURL.appendingPathComponent("shared.txt")
        try "local-uncommitted".write(to: f, atomically: true, encoding: .utf8)

        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { $0.name == "feature" })
        await vm.requestCheckout(feature)
        let pending = try #require(vm.pendingCheckoutBranch)
        // Simuliert den SwiftUI-Dismiss-Handler, der vor dem Confirm-Task läuft.
        vm.cancelPendingCheckout()

        await vm.confirmCheckoutDiscardingChanges(pending)

        #expect(vm.pendingCheckoutBranch == nil)
        #expect(vm.checkoutErrorMessage == nil)
        let svc = GitService(repositoryPath: repoURL)
        #expect(await svc.currentBranch() == "feature")
        let content = try String(contentsOf: f, encoding: .utf8)
        #expect(content == "feature-content")
    }

    @Test("cancelPendingCheckout lässt den aktuellen Branch unverändert")
    func cancelPendingCheckoutLeavesBranchUnchanged() async throws {
        let f = repoURL.appendingPathComponent("shared.txt")
        try "local-uncommitted".write(to: f, atomically: true, encoding: .utf8)

        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { $0.name == "feature" })
        await vm.requestCheckout(feature)

        vm.cancelPendingCheckout()

        #expect(vm.pendingCheckoutBranch == nil)
        let svc = GitService(repositoryPath: repoURL)
        #expect(await svc.currentBranch() == "main")
    }
}

// MARK: - RepositoryViewModel — Remote-Branch-Checkout (Integration)

@Suite("RepositoryViewModel — Remote-Branch-Checkout")
@MainActor
struct RepositoryViewModelRemoteCheckoutTests {

    let repoURL: URL
    let bookmark: RepositoryBookmark

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vm-remote-checkout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init", "-b", "main")
        try sh("git", "-C", repoURL.path, "config", "user.email", "test@example.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "Tester")
        let f = repoURL.appendingPathComponent("shared.txt")
        try "main-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Initial commit")
        try sh("git", "-C", repoURL.path, "checkout", "-b", "feature")
        try "feature-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "commit", "-am", "feature change")
        try sh("git", "-C", repoURL.path, "checkout", "main")
        // "feature" existiert nur noch als Remote-Tracking-Ref — simuliert einen
        // Branch, der nur auf dem Server existiert, nicht lokal.
        try sh("git", "-C", repoURL.path, "update-ref", "refs/remotes/origin/feature", "feature")
        try sh("git", "-C", repoURL.path, "branch", "-D", "feature")
        bookmark = RepositoryBookmark(name: "Test", path: repoURL)
    }

    @Test("requestCheckout legt bei Remote-Branch einen lokalen Tracking-Branch an und wechselt")
    func requestCheckoutOnRemoteBranchCreatesLocalBranch() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let remoteFeature = try #require(vm.branches.first { $0.isRemote && $0.shortName == "feature" })

        await vm.requestCheckout(remoteFeature)

        #expect(vm.pendingCheckoutBranch == nil)
        #expect(vm.checkoutErrorMessage == nil)
        let svc = GitService(repositoryPath: repoURL)
        #expect(await svc.currentBranch() == "feature")
    }
}

// MARK: - RepositoryViewModel — Branch-Löschen (Integration)

@Suite("RepositoryViewModel — Branch-Löschen")
@MainActor
struct RepositoryViewModelBranchDeleteTests {

    let repoURL: URL
    let bookmark: RepositoryBookmark

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vm-branch-delete-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init", "-b", "main")
        try sh("git", "-C", repoURL.path, "config", "user.email", "test@example.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "Tester")
        let f = repoURL.appendingPathComponent("shared.txt")
        try "main-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Initial commit")
        try sh("git", "-C", repoURL.path, "branch", "feature")
        bookmark = RepositoryBookmark(name: "Test", path: repoURL)
    }

    @Test("requestDeleteBranch löst bei gemergtem Branch die normale Lösch-Abfrage aus")
    func requestDeleteSetsConfirmSafeForMergedBranch() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { !$0.isRemote && $0.shortName == "feature" })

        await vm.requestDeleteBranch(feature)

        #expect(vm.pendingBranchDeletion == .confirmSafe(feature))
        #expect(vm.branches.contains { !$0.isRemote && $0.shortName == "feature" })
    }

    @Test("requestDeleteBranch löst bei nicht gemergtem Branch direkt die Force-Abfrage aus")
    func requestDeleteSetsConfirmForceForUnmergedBranch() async throws {
        try sh("git", "-C", repoURL.path, "checkout", "feature")
        let f = repoURL.appendingPathComponent("feature-only.txt")
        try "feature-only".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Nur auf feature")
        try sh("git", "-C", repoURL.path, "checkout", "main")

        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { !$0.isRemote && $0.shortName == "feature" })

        await vm.requestDeleteBranch(feature)

        #expect(vm.pendingBranchDeletion == .confirmForce(feature))
        #expect(vm.branches.contains { !$0.isRemote && $0.shortName == "feature" })
    }

    @Test("performPendingBranchDeletion löscht einen gemergten Branch ohne Nachfrage")
    func performPendingDeletionRemovesMergedBranch() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { !$0.isRemote && $0.shortName == "feature" })
        await vm.requestDeleteBranch(feature)
        let pending = try #require(vm.pendingBranchDeletion)

        await vm.performPendingBranchDeletion(pending)

        #expect(vm.pendingBranchDeletion == nil)
        #expect(vm.deleteBranchErrorMessage == nil)
        #expect(vm.branches.contains { !$0.isRemote && $0.shortName == "feature" } == false)
    }

    @Test("performPendingBranchDeletion löscht einen nicht gemergten Branch mit force")
    func performPendingDeletionForceRemovesUnmergedBranch() async throws {
        try sh("git", "-C", repoURL.path, "checkout", "feature")
        let f = repoURL.appendingPathComponent("feature-only.txt")
        try "feature-only".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Nur auf feature")
        try sh("git", "-C", repoURL.path, "checkout", "main")

        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { !$0.isRemote && $0.shortName == "feature" })
        await vm.requestDeleteBranch(feature)
        #expect(vm.pendingBranchDeletion == .confirmForce(feature))
        let pending = try #require(vm.pendingBranchDeletion)

        await vm.performPendingBranchDeletion(pending)

        #expect(vm.pendingBranchDeletion == nil)
        #expect(vm.deleteBranchErrorMessage == nil)
        #expect(vm.branches.contains { !$0.isRemote && $0.shortName == "feature" } == false)
    }

    @Test("performPendingBranchDeletion löscht trotzdem, wenn pendingBranchDeletion zwischenzeitlich schon zurückgesetzt wurde")
    func performPendingDeletionSucceedsAfterDismissClearedState() async throws {
        // Regressionstest für den gemeldeten Bug: SwiftUI setzt beim Antippen EINES
        // BELIEBIGEN confirmationDialog-Buttons die isPresented-Bindung synchron auf
        // false (→ cancelPendingBranchDeletion()), BEVOR der aus dem Button-Callback
        // per Task gestartete performPendingBranchDeletion-Aufruf läuft. Simuliert hier
        // durch expliziten cancelPendingBranchDeletion() VOR dem eigentlichen Aufruf —
        // der Branch muss trotzdem gelöscht werden, weil der Zustand als Parameter
        // übergeben wird statt erneut aus der (dann schon genullten) Property gelesen.
        try sh("git", "-C", repoURL.path, "checkout", "feature")
        let f = repoURL.appendingPathComponent("feature-only.txt")
        try "feature-only".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Nur auf feature")
        try sh("git", "-C", repoURL.path, "checkout", "main")

        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { !$0.isRemote && $0.shortName == "feature" })
        await vm.requestDeleteBranch(feature)
        let pending = try #require(vm.pendingBranchDeletion)
        vm.cancelPendingBranchDeletion()
        #expect(vm.pendingBranchDeletion == nil)

        await vm.performPendingBranchDeletion(pending)

        #expect(vm.deleteBranchErrorMessage == nil)
        #expect(vm.branches.contains { !$0.isRemote && $0.shortName == "feature" } == false)
    }

    @Test("Fehlschlag beim tatsächlichen Löschen zeigt immer eine Fehlermeldung")
    func failedDeleteAlwaysShowsErrorMessage() async throws {
        // Race-Simulation: zwischen Vorab-Prüfung und Bestätigung wird der Branch
        // von außen bereits gelöscht — der eigentliche `git branch -d` schlägt dann fehl,
        // obwohl die Vorab-Prüfung noch "gemerged" ergeben hatte.
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { !$0.isRemote && $0.shortName == "feature" })
        await vm.requestDeleteBranch(feature)
        let pending = try #require(vm.pendingBranchDeletion)
        #expect(pending == .confirmSafe(feature))
        try sh("git", "-C", repoURL.path, "branch", "-D", "feature")

        await vm.performPendingBranchDeletion(pending)

        #expect(vm.pendingBranchDeletion == nil)
        #expect(vm.deleteBranchErrorMessage != nil)
    }

    @Test("cancelPendingBranchDeletion lässt den Branch bestehen")
    func cancelPendingBranchDeletionLeavesBranch() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let feature = try #require(vm.branches.first { !$0.isRemote && $0.shortName == "feature" })
        await vm.requestDeleteBranch(feature)

        vm.cancelPendingBranchDeletion()

        #expect(vm.pendingBranchDeletion == nil)
        #expect(vm.branches.contains { !$0.isRemote && $0.shortName == "feature" })
    }

    @Test("requestDeleteBranch ignoriert den aktuellen Branch")
    func requestDeleteIgnoresCurrentBranch() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        let main = try #require(vm.branches.first { !$0.isRemote && $0.shortName == "main" })

        await vm.requestDeleteBranch(main)

        #expect(vm.pendingBranchDeletion == nil)
        #expect(vm.branches.contains { !$0.isRemote && $0.shortName == "main" })
    }

    @Test("requestDeleteBranch löscht nie den letzten verbleibenden lokalen Branch")
    func requestDeleteNeverRemovesLastLocalBranch() async throws {
        // "feature" per Hand löschen, damit nur noch "main" lokal existiert
        try sh("git", "-C", repoURL.path, "branch", "-D", "feature")
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        #expect(vm.branches.filter { !$0.isRemote }.count == 1)
        let main = try #require(vm.branches.first { !$0.isRemote })

        await vm.requestDeleteBranch(main)

        #expect(vm.pendingBranchDeletion == nil)
        #expect(vm.branches.filter { !$0.isRemote }.count == 1)
    }
}

// MARK: - RepositoryViewModel — Hard-Reset-Fallback bei pull()

@Suite("RepositoryViewModel — Hard-Reset-Fallback")
@MainActor
struct RepositoryViewModelHardResetTests {

    let bareURL: URL
    let localURL: URL
    let bookmark: RepositoryBookmark

    init() throws {
        let base = FileManager.default.temporaryDirectory
        bareURL = base.appendingPathComponent("bare-\(UUID().uuidString).git", isDirectory: true)
        localURL = base.appendingPathComponent("local-\(UUID().uuidString)", isDirectory: true)

        try sh("git", "init", "--bare", bareURL.path)
        try sh("git", "clone", bareURL.path, localURL.path)
        try sh("git", "-C", localURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", localURL.path, "config", "user.name", "T")

        let f = localURL.appendingPathComponent("shared.txt")
        try "server-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", localURL.path, "add", ".")
        try sh("git", "-C", localURL.path, "commit", "-m", "Init")
        try sh("git", "-C", localURL.path, "push", "-u", "origin", "HEAD")

        bookmark = RepositoryBookmark(name: "Test", path: localURL)
    }

    /// Simuliert einen fremden Push auf dieselbe Datei, von dem `localURL` noch nichts
    /// weiß — danach kollidiert ein lokaler, unkommittierter Stand mit dem Server.
    private func pushConflictingServerChange() throws {
        let otherURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("other-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: otherURL) }
        try sh("git", "clone", bareURL.path, otherURL.path)
        try sh("git", "-C", otherURL.path, "config", "user.email", "o@o.com")
        try sh("git", "-C", otherURL.path, "config", "user.name", "O")
        let f = otherURL.appendingPathComponent("shared.txt")
        try "server-content-updated".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", otherURL.path, "commit", "-am", "Server-Update")
        try sh("git", "-C", otherURL.path, "push")
    }

    @Test("pull() löst bei fehlgeschlagenem Fast-Forward den Warndialog aus, statt nur einen Fehler zu zeigen")
    func pullSetsPendingHardResetOnFastForwardFailure() async throws {
        try pushConflictingServerChange()
        let f = localURL.appendingPathComponent("shared.txt")
        try "local-uncommitted".write(to: f, atomically: true, encoding: .utf8)

        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        try await GitService(repositoryPath: localURL).fetch(remoteURL: nil, username: nil, password: nil)

        await vm.pull()

        #expect(vm.pendingHardReset)
        #expect(vm.remoteStatusMessage == nil)
        // Lokaler Stand bleibt bis zur Bestätigung unverändert.
        let content = try String(contentsOf: f, encoding: .utf8)
        #expect(content == "local-uncommitted")
    }

    @Test("confirmHardResetToUpstream verwirft den lokalen Stand und synchronisiert hart")
    func confirmHardResetDiscardsAndSyncs() async throws {
        try pushConflictingServerChange()
        let f = localURL.appendingPathComponent("shared.txt")
        try "local-uncommitted".write(to: f, atomically: true, encoding: .utf8)

        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        try await GitService(repositoryPath: localURL).fetch(remoteURL: nil, username: nil, password: nil)
        await vm.pull()
        #expect(vm.pendingHardReset)

        await vm.confirmHardResetToUpstream()

        #expect(!vm.pendingHardReset)
        #expect(vm.remoteStatusMessage == nil)
        let content = try String(contentsOf: f, encoding: .utf8)
        #expect(content == "server-content-updated")
    }

    @Test("cancelPendingHardReset lässt den lokalen Stand unverändert")
    func cancelPendingHardResetLeavesLocalStateUnchanged() async throws {
        try pushConflictingServerChange()
        let f = localURL.appendingPathComponent("shared.txt")
        try "local-uncommitted".write(to: f, atomically: true, encoding: .utf8)

        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        try await GitService(repositoryPath: localURL).fetch(remoteURL: nil, username: nil, password: nil)
        await vm.pull()
        #expect(vm.pendingHardReset)

        vm.cancelPendingHardReset()

        #expect(!vm.pendingHardReset)
        let content = try String(contentsOf: f, encoding: .utf8)
        #expect(content == "local-uncommitted")
    }
}

// MARK: - KeychainStore

@Suite("KeychainStore")
struct KeychainStoreTests {

    @Test("save und load liefern denselben Wert")
    func saveAndLoad() {
        let id = UUID()
        defer { KeychainStore.delete(for: id) }
        KeychainStore.save("test-secret", for: id)
        #expect(KeychainStore.load(for: id) == "test-secret")
    }

    @Test("load ohne vorherigen save gibt nil")
    func loadMissing() {
        let id = UUID()
        KeychainStore.delete(for: id)   // sicherstellen, dass nichts vorhanden
        #expect(KeychainStore.load(for: id) == nil)
    }

    @Test("delete entfernt gespeicherten Wert")
    func deleteRemovesValue() {
        let id = UUID()
        KeychainStore.save("secret", for: id)
        KeychainStore.delete(for: id)
        #expect(KeychainStore.load(for: id) == nil)
    }

    @Test("save überschreibt vorhandenen Eintrag")
    func saveOverwrites() {
        let id = UUID()
        defer { KeychainStore.delete(for: id) }
        KeychainStore.save("first", for: id)
        KeychainStore.save("second", for: id)
        #expect(KeychainStore.load(for: id) == "second")
    }

    @Test("Verschiedene IDs sind unabhängig")
    func differentIDsAreIndependent() {
        let id1 = UUID()
        let id2 = UUID()
        defer {
            KeychainStore.delete(for: id1)
            KeychainStore.delete(for: id2)
        }
        KeychainStore.save("only-for-id1", for: id1)
        #expect(KeychainStore.load(for: id2) == nil)
    }
}

// MARK: - AppModel

@Suite("AppModel")
@MainActor
struct AppModelTests {

    func makeModel() -> (AppModel, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("appmodel-\(UUID().uuidString).json")
        let store = BookmarkStore(fileURL: url)
        return (AppModel(store: store), url)
    }

    @Test("addRepository fügt Knoten hinzu")
    func addRepositoryAddsNode() {
        let (model, _) = makeModel()
        model.addRepository(name: "Repo", path: URL(fileURLWithPath: "/tmp/r"))
        #expect(model.bookmarkNodes.count == 1)
    }

    @Test("addRepository persistiert Daten")
    func addRepositoryPersists() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("appmodel-persist-\(UUID().uuidString).json")
        let store = BookmarkStore(fileURL: url)
        let model = AppModel(store: store)
        model.addRepository(name: "Repo", path: URL(fileURLWithPath: "/tmp/r"))
        let model2 = AppModel(store: BookmarkStore(fileURL: url))
        #expect(model2.bookmarkNodes.count == 1)
    }

    @Test("addFolder fügt Ordner hinzu")
    func addFolderAddsFolder() {
        let (model, _) = makeModel()
        model.addFolder(name: "Ordner")
        #expect(model.bookmarkNodes.count == 1)
        #expect(model.bookmarkNodes[0].isFolder)
    }

    @Test("rename ändert den Namen")
    func renameChangesName() {
        let (model, _) = makeModel()
        model.addRepository(name: "Alt", path: URL(fileURLWithPath: "/tmp/r"))
        let id = model.bookmarkNodes[0].id
        model.rename(id: id, to: "Neu")
        #expect(model.bookmarkNodes[0].displayName == "Neu")
    }

    @Test("delete entfernt Knoten")
    func deleteRemovesNode() {
        let (model, _) = makeModel()
        model.addRepository(name: "Repo", path: URL(fileURLWithPath: "/tmp/r"))
        let id = model.bookmarkNodes[0].id
        model.delete(id: id)
        #expect(model.bookmarkNodes.isEmpty)
    }

    @Test("move verschiebt Repository in Ordner")
    func moveToFolder() {
        let (model, _) = makeModel()
        model.addFolder(name: "Ordner")
        model.addRepository(name: "Repo", path: URL(fileURLWithPath: "/tmp/r"))
        let folderID = model.bookmarkNodes[0].id
        let repoID = model.bookmarkNodes[1].id
        model.move(id: repoID, toFolder: folderID)
        #expect(model.bookmarkNodes.count == 1)           // nur noch Ordner auf Root-Ebene
        #expect(model.bookmarkNodes[0].children?.count == 1)
    }

    @Test("updateRepositoryPath aktualisiert den Pfad")
    func updatePathWorks() {
        let (model, _) = makeModel()
        model.addRepository(name: "Repo", path: URL(fileURLWithPath: "/tmp/alt"))
        let id = model.bookmarkNodes[0].id
        let newPath = URL(fileURLWithPath: "/tmp/neu")
        model.updateRepositoryPath(id: id, newPath: newPath)
        let found = model.bookmarkNodes.findRepository(id: id)
        #expect(found?.path == newPath)
    }

    @Test("closeRepository setzt openedRepository und repositoryViewModel zurück")
    func closeResetsState() {
        let (model, _) = makeModel()
        model.openedRepository = RepositoryBookmark(name: "R", path: URL(fileURLWithPath: "/tmp/r"))
        model.closeRepository()
        #expect(model.openedRepository == nil)
        #expect(model.repositoryViewModel == nil)
    }

    @Test("openRepository setzt State wenn Pfad existiert")
    func openRepositoryWithExistingPath() throws {
        let (model, _) = makeModel()
        // Temporäres Verzeichnis existiert sicher
        let dir = FileManager.default.temporaryDirectory
        let bm = RepositoryBookmark(name: "Test", path: dir)
        model.openRepository(bm)
        #expect(model.openedRepository?.id == bm.id)
        #expect(model.repositoryViewModel != nil)
    }

    @Test("openRepository ignoriert nicht-existierenden Pfad")
    func openRepositoryWithMissingPath() {
        let (model, _) = makeModel()
        let bm = RepositoryBookmark(
            name: "Ghost",
            path: URL(fileURLWithPath: "/tmp/path-that-does-not-exist-\(UUID().uuidString)")
        )
        model.openRepository(bm)
        #expect(model.openedRepository == nil)
    }
}

// MARK: - GitService aheadBehind (mit lokalem Upstream)

@Suite("GitService aheadBehind")
@MainActor
struct GitServiceAheadBehindTests {

    let localURL: URL

    init() throws {
        let base = FileManager.default.temporaryDirectory
        let bareURL = base.appendingPathComponent("bare-\(UUID().uuidString).git", isDirectory: true)
        localURL = base.appendingPathComponent("local-\(UUID().uuidString)", isDirectory: true)

        // Bare-Repo als "Remote"
        try sh("git", "init", "--bare", bareURL.path)

        // Lokales Repo klonen (damit tracking-Branch konfiguriert ist)
        try sh("git", "clone", bareURL.path, localURL.path)
        try sh("git", "-C", localURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", localURL.path, "config", "user.name", "T")

        // Ersten Commit pushen → Remote-Tracking-Branch existiert
        let initFile = localURL.appendingPathComponent("init.txt")
        try "x".write(to: initFile, atomically: true, encoding: .utf8)
        try sh("git", "-C", localURL.path, "add", ".")
        try sh("git", "-C", localURL.path, "commit", "-m", "Init")
        try sh("git", "-C", localURL.path, "push", "-u", "origin", "HEAD")

        // Lokalen Commit erzeugen, der noch nicht gepusht ist (ahead: 1)
        let aheadFile = localURL.appendingPathComponent("ahead.txt")
        try "y".write(to: aheadFile, atomically: true, encoding: .utf8)
        try sh("git", "-C", localURL.path, "add", ".")
        try sh("git", "-C", localURL.path, "commit", "-m", "Ahead commit")
    }

    @Test("aheadBehind liefert ahead=1, behind=0")
    func aheadBehindAheadOne() async throws {
        let svc = GitService(repositoryPath: localURL)
        let counts = try await svc.aheadBehind()
        #expect(counts != nil)
        #expect(counts?.ahead == 1)
        #expect(counts?.behind == 0)
    }

    @Test("localStatusSnapshot liefert Upstream mit ahead=1, behind=0")
    func localStatusSnapshotAheadOne() async throws {
        let svc = GitService(repositoryPath: localURL)
        let snapshot = await svc.localStatusSnapshot()
        #expect(snapshot?.hasUpstream == true)
        #expect(snapshot?.aheadCount == 1)
        #expect(snapshot?.behindCount == 0)
    }

    @Test("aheadBehind gibt nil für Repo ohne Upstream zurück")
    func aheadBehindNoUpstreamReturnsNil() async throws {
        let noUpstreamURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("no-upstream-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: noUpstreamURL, withIntermediateDirectories: true)
        try sh("git", "-C", noUpstreamURL.path, "init")
        try sh("git", "-C", noUpstreamURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", noUpstreamURL.path, "config", "user.name", "T")
        let f = noUpstreamURL.appendingPathComponent("f.txt")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", noUpstreamURL.path, "add", ".")
        try sh("git", "-C", noUpstreamURL.path, "commit", "-m", "Init")

        let svc = GitService(repositoryPath: noUpstreamURL)
        let counts = try await svc.aheadBehind()
        #expect(counts == nil)
    }
}

// MARK: - GitService — hardResetToUpstream (Integration)

@Suite("GitService — hardResetToUpstream")
struct GitServiceHardResetTests {

    let bareURL: URL
    let localURL: URL

    init() throws {
        let base = FileManager.default.temporaryDirectory
        bareURL = base.appendingPathComponent("bare-\(UUID().uuidString).git", isDirectory: true)
        localURL = base.appendingPathComponent("local-\(UUID().uuidString)", isDirectory: true)

        try sh("git", "init", "--bare", bareURL.path)
        try sh("git", "clone", bareURL.path, localURL.path)
        try sh("git", "-C", localURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", localURL.path, "config", "user.name", "T")

        let f = localURL.appendingPathComponent("shared.txt")
        try "server-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", localURL.path, "add", ".")
        try sh("git", "-C", localURL.path, "commit", "-m", "Init")
        try sh("git", "-C", localURL.path, "push", "-u", "origin", "HEAD")
    }

    @Test("hardResetToUpstream verwirft unkommittierte Änderungen")
    func discardsUncommittedChanges() async throws {
        let f = localURL.appendingPathComponent("shared.txt")
        try "local-uncommitted".write(to: f, atomically: true, encoding: .utf8)

        let svc = GitService(repositoryPath: localURL)
        try await svc.hardResetToUpstream()

        let content = try String(contentsOf: f, encoding: .utf8)
        #expect(content == "server-content")
        #expect(await svc.hasUncommittedChanges() == false)
    }

    @Test("hardResetToUpstream verwirft lokale Commits, die nicht auf dem Server sind")
    func discardsLocalOnlyCommits() async throws {
        let f = localURL.appendingPathComponent("local-only.txt")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", localURL.path, "add", ".")
        try sh("git", "-C", localURL.path, "commit", "-m", "Lokaler Commit, nie gepusht")

        let svc = GitService(repositoryPath: localURL)
        let before = try await svc.aheadBehind()
        #expect(before?.ahead == 1)

        try await svc.hardResetToUpstream()

        let after = try await svc.aheadBehind()
        #expect(after?.ahead == 0)
        #expect(after?.behind == 0)
        #expect(!FileManager.default.fileExists(atPath: f.path))
    }

    @Test("hardResetToUpstream nach fehlgeschlagenem Fast-Forward führt zum selben Stand wie der Server")
    func matchesServerAfterFailedFastForward() async throws {
        // Zweiter, unabhängiger Klon simuliert einen fremden Push auf dieselbe Datei.
        let otherURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("other-\(UUID().uuidString)", isDirectory: true)
        try sh("git", "clone", bareURL.path, otherURL.path)
        try sh("git", "-C", otherURL.path, "config", "user.email", "o@o.com")
        try sh("git", "-C", otherURL.path, "config", "user.name", "O")
        let otherFile = otherURL.appendingPathComponent("shared.txt")
        try "server-content-updated".write(to: otherFile, atomically: true, encoding: .utf8)
        try sh("git", "-C", otherURL.path, "commit", "-am", "Server-Update")
        try sh("git", "-C", otherURL.path, "push")
        defer { try? FileManager.default.removeItem(at: otherURL) }

        // Lokal kollidierende unkommittierte Änderung an derselben Datei.
        let f = localURL.appendingPathComponent("shared.txt")
        try "local-uncommitted".write(to: f, atomically: true, encoding: .utf8)

        let svc = GitService(repositoryPath: localURL)
        try await svc.fetch(remoteURL: nil, username: nil, password: nil)

        await #expect(throws: (any Error).self) {
            try await svc.fastForward()
        }

        try await svc.hardResetToUpstream()
        let content = try String(contentsOf: f, encoding: .utf8)
        #expect(content == "server-content-updated")
        #expect(await svc.hasUncommittedChanges() == false)
    }
}

// MARK: - Index-Sperre (index.lock)

private let indexLockMessage =
    "git beendete mit Code 128: fatal: Unable to create '/tmp/repo/.git/index.lock': File exists."

@Suite("GitError — index.lock-Erkennung")
struct GitErrorIndexLockTests {

    @Test("Typische index.lock-Meldung wird erkannt")
    func detectsIndexLockMessage() {
        #expect(GitError.isIndexLockMessage(indexLockMessage))
    }

    @Test("Andere Fehlermeldungen werden nicht als index.lock erkannt")
    func ignoresOtherMessages() {
        #expect(!GitError.isIndexLockMessage("git beendete mit Code 128: fatal: not a git repository"))
        #expect(!GitError.isIndexLockMessage("fatal: Unable to create 'x/HEAD.lock': File exists."))
        #expect(!GitError.isIndexLockMessage("index.lock: Permission denied"))
    }

    @Test("indexLockInUse hat eine nicht-leere Fehlermeldung")
    func indexLockInUseDescription() {
        #expect(GitError.indexLockInUse.errorDescription?.isEmpty == false)
    }
}

@Suite("GitRunner — Umgebung")
struct GitRunnerEnvironmentTests {

    @Test("GIT_OPTIONAL_LOCKS=0 wird an git-Prozesse weitergegeben")
    func optionalLocksDisabled() async throws {
        let result = try await GitRunner.shared.run(
            ["-c", "alias.showlocks=!printenv GIT_OPTIONAL_LOCKS", "showlocks"]
        )
        #expect(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "0")
    }
}

@Suite("GitService — removeStaleIndexLock")
struct GitServiceIndexLockTests {

    let repoURL: URL
    var lockURL: URL { repoURL.appendingPathComponent(".git/index.lock") }

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lock-\(UUID().uuidString)", isDirectory: true)
        try sh("git", "init", repoURL.path)
    }

    @Test("Ohne Sperrdatei wird nichts gelöscht und false geliefert")
    func noLockReturnsFalse() async throws {
        let removed = try await GitService(repositoryPath: repoURL).removeStaleIndexLock()
        #expect(removed == false)
    }

    @Test("Verwaiste Sperrdatei wird gelöscht")
    func removesStaleLock() async throws {
        try Data().write(to: lockURL)

        let removed = try await GitService(repositoryPath: repoURL).removeStaleIndexLock()

        #expect(removed)
        #expect(!FileManager.default.fileExists(atPath: lockURL.path))
    }

    @Test("Von einem Prozess gehaltene Sperrdatei wird nicht gelöscht")
    func keepsLockInUse() async throws {
        try Data().write(to: lockURL)
        // Hält die Datei offen wie ein laufender git-Prozess.
        let handle = try FileHandle(forReadingFrom: lockURL)
        defer { try? handle.close() }

        await #expect(throws: GitError.self) {
            _ = try await GitService(repositoryPath: repoURL).removeStaleIndexLock()
        }
        #expect(FileManager.default.fileExists(atPath: lockURL.path))
    }

    @Test("Danach funktioniert ein schreibender git-Befehl wieder")
    func gitWorksAfterRemoval() async throws {
        try Data().write(to: lockURL)
        let before = try await GitRunner.shared.run(["add", "-A"], workingDirectory: repoURL)
        #expect(before.exitCode != 0)

        _ = try await GitService(repositoryPath: repoURL).removeStaleIndexLock()

        let after = try await GitRunner.shared.run(["add", "-A"], workingDirectory: repoURL)
        #expect(after.exitCode == 0)
    }
}

@Suite("RepositoryViewModel — Index-Sperre")
@MainActor
struct RepositoryViewModelIndexLockTests {

    let repoURL: URL
    let bookmark: RepositoryBookmark
    var lockURL: URL { repoURL.appendingPathComponent(".git/index.lock") }

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vmlock-\(UUID().uuidString)", isDirectory: true)
        try sh("git", "init", repoURL.path)
        bookmark = RepositoryBookmark(name: "Test", path: repoURL)
    }

    @Test("hasIndexLockConflict ist nur bei index.lock-Meldung true")
    func conflictFlag() {
        let vm = RepositoryViewModel(repository: bookmark)
        #expect(!vm.hasIndexLockConflict)

        vm.remoteStatusMessage = "git beendete mit Code 1: fatal: etwas anderes"
        #expect(!vm.hasIndexLockConflict)

        vm.remoteStatusMessage = indexLockMessage
        #expect(vm.hasIndexLockConflict)
    }

    @Test("removeIndexLock löscht die Sperre und räumt die Fehlermeldung weg")
    func removeClearsMessage() async throws {
        try Data().write(to: lockURL)
        let vm = RepositoryViewModel(repository: bookmark)
        vm.remoteStatusMessage = indexLockMessage

        await vm.removeIndexLock()

        #expect(vm.remoteStatusMessage == nil)
        #expect(!vm.hasIndexLockConflict)
        #expect(!FileManager.default.fileExists(atPath: lockURL.path))
    }

    @Test("removeIndexLock zeigt eine Meldung, wenn die Sperre noch gehalten wird")
    func removeReportsLockInUse() async throws {
        try Data().write(to: lockURL)
        let handle = try FileHandle(forReadingFrom: lockURL)
        defer { try? handle.close() }
        let vm = RepositoryViewModel(repository: bookmark)
        vm.remoteStatusMessage = indexLockMessage

        await vm.removeIndexLock()

        #expect(vm.remoteStatusMessage == GitError.indexLockInUse.errorDescription)
        #expect(FileManager.default.fileExists(atPath: lockURL.path))
    }
}

// MARK: - CommitSearchCriteriaTests

@Suite("CommitSearchCriteria")
struct CommitSearchCriteriaTests {

    @Test("isActive ist false bei leeren Kriterien")
    func emptyIsNotActive() {
        #expect(!CommitSearchCriteria().isActive)
    }

    @Test("isActive ist true wenn Nachricht gesetzt")
    func messageActivates() {
        var c = CommitSearchCriteria(); c.message = "fix"
        #expect(c.isActive)
    }

    @Test("isActive ist true wenn Autor gesetzt")
    func authorActivates() {
        var c = CommitSearchCriteria(); c.author = "alice"
        #expect(c.isActive)
    }

    @Test("isActive ist true wenn SHA gesetzt")
    func shaActivates() {
        var c = CommitSearchCriteria(); c.sha = "abc123"
        #expect(c.isActive)
    }

    @Test("isActive ist true wenn since gesetzt")
    func sinceActivates() {
        var c = CommitSearchCriteria(); c.since = Date()
        #expect(c.isActive)
    }

    @Test("isActive ist true wenn until gesetzt")
    func untilActivates() {
        var c = CommitSearchCriteria(); c.until = Date()
        #expect(c.isActive)
    }

    @Test("Nur Leerzeichen gilt als inaktiv")
    func whitespaceIsInactive() {
        var c = CommitSearchCriteria(); c.message = "   "; c.author = "  "
        #expect(!c.isActive)
    }
}

// MARK: - GitServiceSearchTests

@Suite("GitService – Commit-Suche")
struct GitServiceSearchTests {

    // Hilfsfunktion: temporäres Repo mit N Commits
    private func makeSearchRepo() throws -> URL {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("searchRepo-\(UUID())")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        func sh(_ args: String...) throws {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = args; try p.run(); p.waitUntilExit()
        }
        try sh("git", "-C", tmp.path, "init")
        try sh("git", "-C", tmp.path, "config", "user.email", "alice@example.com")
        try sh("git", "-C", tmp.path, "config", "user.name", "Alice")

        let file = tmp.appendingPathComponent("f.txt")
        // Commit 1 — Autor Alice, Nachricht "fix: crash bug"
        try "a".write(to: file, atomically: true, encoding: .utf8)
        try sh("git", "-C", tmp.path, "add", "."); try sh("git", "-C", tmp.path, "commit", "-m", "fix: crash bug")
        // Commit 2 — Autor Alice, Nachricht "feat: add login"
        try "b".write(to: file, atomically: true, encoding: .utf8)
        try sh("git", "-C", tmp.path, "add", "."); try sh("git", "-C", tmp.path, "commit", "-m", "feat: add login")
        // Commit 3 — Autor Bob, Nachricht "docs: readme"
        try sh("git", "-C", tmp.path, "config", "user.email", "bob@example.com")
        try sh("git", "-C", tmp.path, "config", "user.name", "Bob")
        try "c".write(to: file, atomically: true, encoding: .utf8)
        try sh("git", "-C", tmp.path, "add", "."); try sh("git", "-C", tmp.path, "commit", "-m", "docs: readme")
        return tmp
    }

    @Test("Suche nach Nachricht liefert passende Commits")
    func searchByMessage() async throws {
        let repo = try makeSearchRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        var c = CommitSearchCriteria(); c.message = "fix"
        let results = try await GitService(repositoryPath: repo).searchCommits(criteria: c)
        #expect(results.count == 1)
        #expect(results[0].subject.contains("fix"))
    }

    @Test("Suche ist case-insensitive")
    func searchCaseInsensitive() async throws {
        let repo = try makeSearchRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        var c = CommitSearchCriteria(); c.message = "FIX"
        let results = try await GitService(repositoryPath: repo).searchCommits(criteria: c)
        #expect(results.count == 1)
    }

    @Test("Suche nach Autor liefert nur dessen Commits")
    func searchByAuthor() async throws {
        let repo = try makeSearchRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        var c = CommitSearchCriteria(); c.author = "Bob"
        let results = try await GitService(repositoryPath: repo).searchCommits(criteria: c)
        #expect(results.count == 1)
        #expect(results[0].subject.contains("docs"))
    }

    @Test("Suche nach Autor per E-Mail liefert deren Commits")
    func searchByAuthorEmail() async throws {
        let repo = try makeSearchRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        var c = CommitSearchCriteria(); c.author = "alice@example.com"
        let results = try await GitService(repositoryPath: repo).searchCommits(criteria: c)
        #expect(results.count == 2)
    }

    @Test("Kombination Nachricht+Autor liefert Schnittmenge")
    func searchByMessageAndAuthor() async throws {
        let repo = try makeSearchRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        var c = CommitSearchCriteria(); c.message = "feat"; c.author = "Alice"
        let results = try await GitService(repositoryPath: repo).searchCommits(criteria: c)
        #expect(results.count == 1)
        #expect(results[0].subject.contains("feat"))
    }

    @Test("Leere Kriterien liefern alle Commits")
    func searchWithEmptyCriteria() async throws {
        let repo = try makeSearchRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        let results = try await GitService(repositoryPath: repo)
            .searchCommits(criteria: CommitSearchCriteria())
        #expect(results.count == 3)
    }

    @Test("SHA-Präfixsuche findet passenden Commit")
    func searchByShaPrefix() async throws {
        let repo = try makeSearchRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        // Ersten Commit-SHA laden
        let allCommits = try await GitService(repositoryPath: repo)
            .loadCommits(limit: 10, skip: 0)
        guard let first = allCommits.first else { return }
        let prefix = String(first.sha.prefix(5))
        var c = CommitSearchCriteria(); c.sha = prefix
        let results = try await GitService(repositoryPath: repo).searchCommits(criteria: c)
        #expect(results.contains { $0.sha == first.sha })
    }

    @Test("Datumsbereich schließt Commits außerhalb aus")
    func searchByDateRange() async throws {
        let repo = try makeSearchRepo()
        defer { try? FileManager.default.removeItem(at: repo) }
        // Future range: keine Commits
        var c = CommitSearchCriteria()
        c.since = Date(timeIntervalSinceNow: 3600)
        c.until = Date(timeIntervalSinceNow: 7200)
        let results = try await GitService(repositoryPath: repo).searchCommits(criteria: c)
        #expect(results.isEmpty)
    }
}

// MARK: - BranchParserTests

@Suite("BranchParserTests")
struct BranchParserTests {

    // MARK: parseTrack

    @Test("parseTrack: ahead und behind")
    func parseTrackAheadAndBehind() {
        let result = BranchParser.parseTrack("ahead 2, behind 3")
        #expect(result.ahead == 2)
        #expect(result.behind == 3)
    }

    @Test("parseTrack: nur ahead")
    func parseTrackAheadOnly() {
        let result = BranchParser.parseTrack("ahead 1")
        #expect(result.ahead == 1)
        #expect(result.behind == 0)
    }

    @Test("parseTrack: nur behind")
    func parseTrackBehindOnly() {
        let result = BranchParser.parseTrack("behind 4")
        #expect(result.ahead == 0)
        #expect(result.behind == 4)
    }

    @Test("parseTrack: leer → 0/0")
    func parseTrackEmpty() {
        let result = BranchParser.parseTrack("")
        #expect(result.ahead == 0)
        #expect(result.behind == 0)
    }

    @Test("parseTrack: gone → 0/0")
    func parseTrackGone() {
        let result = BranchParser.parseTrack("gone")
        #expect(result.ahead == 0)
        #expect(result.behind == 0)
    }

    // MARK: parseBranches

    /// Baut eine Tab-getrennte Zeile mit allen 6 Feldern
    private func line(refname: String, sha: String = "abc1234", head: String = " ",
                      upstream: String = "", track: String = "", date: String = "") -> String {
        "\(refname)\t\(sha)\t\(head)\t\(upstream)\t\(track)\t\(date)"
    }

    @Test("parseBranches parst lokalen Branch")
    func localBranch() {
        let output = "refs/heads/main\tabc123\t*\n"
        let branches = BranchParser.parseBranches(from: output)
        #expect(branches.count == 1)
        #expect(branches[0].name == "main")
        #expect(branches[0].tipSha == "abc123")
        #expect(branches[0].isCurrent)
        #expect(!branches[0].isRemote)
    }

    @Test("parseBranches parst nicht-aktuellen Branch")
    func nonCurrentBranch() {
        let output = "refs/heads/feature/xyz\tdef456\t \n"
        let branches = BranchParser.parseBranches(from: output)
        #expect(branches.count == 1)
        #expect(branches[0].name == "feature/xyz")
        #expect(!branches[0].isCurrent)
    }

    @Test("parseBranches parst Remote-Branch")
    func remoteBranch() {
        let output = "refs/remotes/origin/main\t789abc\t \n"
        let branches = BranchParser.parseBranches(from: output)
        #expect(branches.count == 1)
        #expect(branches[0].isRemote)
        #expect(branches[0].remoteName == "origin")
        #expect(branches[0].shortName == "main")
    }

    @Test("parseBranches überspringt refs/remotes/origin/HEAD")
    func skipsRemoteHEAD() {
        let output = "refs/remotes/origin/HEAD\tabc123\t \n"
        let branches = BranchParser.parseBranches(from: output)
        #expect(branches.isEmpty)
    }

    @Test("parseBranches ignoriert leere Zeilen")
    func emptyLinesIgnored() {
        let output = "\nrefs/heads/main\tabc\t*\n\n"
        let branches = BranchParser.parseBranches(from: output)
        #expect(branches.count == 1)
    }

    @Test("parseBranches mehrere Branches")
    func multipleBranches() {
        let output = """
        refs/heads/main\taaa\t*
        refs/heads/develop\tbbb\t
        refs/remotes/origin/main\taaa\t
        """
        let branches = BranchParser.parseBranches(from: output)
        #expect(branches.count == 3)
    }

    @Test("Lokaler Branch mit ahead 2 / behind 3")
    func localBranchAheadBehind() {
        let input = line(refname: "refs/heads/main", upstream: "origin/main",
                         track: "ahead 2, behind 3")
        let branches = BranchParser.parseBranches(from: input)
        #expect(branches.count == 1)
        let b = branches[0]
        #expect(b.upstreamName == "origin/main")
        #expect(b.ahead == 2)
        #expect(b.behind == 3)
    }

    @Test("Lokaler Branch nur ahead")
    func localBranchAheadOnly() {
        let b = BranchParser.parseBranches(from:
            line(refname: "refs/heads/feature", upstream: "origin/feature", track: "ahead 1")
        ).first
        #expect(b?.ahead == 1)
        #expect(b?.behind == 0)
    }

    @Test("Lokaler Branch nur behind")
    func localBranchBehindOnly() {
        let b = BranchParser.parseBranches(from:
            line(refname: "refs/heads/main", upstream: "origin/main", track: "behind 4")
        ).first
        #expect(b?.ahead == 0)
        #expect(b?.behind == 4)
    }

    @Test("Lokaler Branch mit Upstream, leerer Track → 0/0")
    func localBranchUpstreamNoTrack() {
        let b = BranchParser.parseBranches(from:
            line(refname: "refs/heads/main", upstream: "origin/main", track: "")
        ).first
        #expect(b?.upstreamName == "origin/main")
        #expect(b?.ahead == 0)
        #expect(b?.behind == 0)
    }

    @Test("Lokaler Branch ohne Upstream → nil")
    func localBranchNoUpstream() {
        let b = BranchParser.parseBranches(from:
            line(refname: "refs/heads/local", upstream: "", track: "")
        ).first
        #expect(b?.upstreamName == nil)
        #expect(b?.ahead == nil)
        #expect(b?.behind == nil)
    }

    @Test("Lokaler Branch mit gone → 0/0, Upstream gesetzt")
    func localBranchGone() {
        let b = BranchParser.parseBranches(from:
            line(refname: "refs/heads/old", upstream: "origin/old", track: "gone")
        ).first
        #expect(b?.upstreamName == "origin/old")
        #expect(b?.ahead == 0)
        #expect(b?.behind == 0)
    }

    @Test("Remote Branch hat keine Tracking-Felder")
    func remoteBranchNoTracking() {
        let b = BranchParser.parseBranches(from:
            line(refname: "refs/remotes/origin/main", upstream: "", track: "")
        ).first
        #expect(b?.isRemote == true)
        #expect(b?.upstreamName == nil)
        #expect(b?.ahead == nil)
        #expect(b?.behind == nil)
    }

    @Test("Rückwärtskompatibilität: 3-Feld-Zeile parst ohne Crash, Tracking nil")
    func threeFieldLineBackwardCompat() {
        let input = "refs/heads/main\tabc1234\t*"
        let b = BranchParser.parseBranches(from: input).first
        #expect(b != nil)
        #expect(b?.upstreamName == nil)
        #expect(b?.ahead == nil)
    }

    @Test("Lokaler Branch: Unix-Zeitstempel wird als lastCommitDate geparst")
    func localBranchLastCommitDate() {
        let b = BranchParser.parseBranches(from:
            line(refname: "refs/heads/main", date: "1700000000")
        ).first
        #expect(b?.lastCommitDate == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test("Remote Branch: Unix-Zeitstempel wird als lastCommitDate geparst")
    func remoteBranchLastCommitDate() {
        let b = BranchParser.parseBranches(from:
            line(refname: "refs/remotes/origin/main", date: "1700000000")
        ).first
        #expect(b?.lastCommitDate == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test("Leeres oder ungültiges Datumsfeld → lastCommitDate nil")
    func invalidDateFieldGivesNil() {
        let empty = BranchParser.parseBranches(from: line(refname: "refs/heads/a", date: "")).first
        let garbage = BranchParser.parseBranches(from: line(refname: "refs/heads/b", date: "n/a")).first
        #expect(empty != nil && empty?.lastCommitDate == nil)
        #expect(garbage != nil && garbage?.lastCommitDate == nil)
    }

    @Test("Rückwärtskompatibilität: 5-Feld-Zeile ohne Datum → lastCommitDate nil")
    func fiveFieldLineHasNoDate() {
        let input = "refs/heads/main\tabc1234\t*\torigin/main\tahead 1"
        let b = BranchParser.parseBranches(from: input).first
        #expect(b?.ahead == 1)
        #expect(b?.lastCommitDate == nil)
    }

    @Test("refs/remotes/origin/HEAD wird übersprungen")
    func remoteHeadSkipped() {
        let input = line(refname: "refs/remotes/origin/HEAD")
        let branches = BranchParser.parseBranches(from: input)
        #expect(branches.isEmpty)
    }

    // MARK: parseTags

    @Test("parseTags parst Lightweight-Tag")
    func lightweightTag() {
        let output = "v1.0\tabc123\t\n"
        let tags = BranchParser.parseTags(from: output)
        #expect(tags.count == 1)
        #expect(tags[0].name == "v1.0")
        #expect(tags[0].targetSha == "abc123")
    }

    @Test("parseTags verwendet Deref-SHA für annotierten Tag")
    func annotatedTag() {
        // Annotierter Tag: objectname zeigt auf Tag-Objekt, *objectname auf Commit
        let output = "v2.0\ttagobj1\tcommit99\n"
        let tags = BranchParser.parseTags(from: output)
        #expect(tags.count == 1)
        #expect(tags[0].targetSha == "commit99")
    }

    @Test("parseTags ignoriert leere Zeilen")
    func emptyTagLines() {
        let output = "\nv1.0\tabc\t\n\n"
        let tags = BranchParser.parseTags(from: output)
        #expect(tags.count == 1)
    }

    @Test("parseTags mehrere Tags")
    func multipleTags() {
        let output = "v1.0\taaa\t\nv2.0\tbbb\tcommitC\n"
        let tags = BranchParser.parseTags(from: output)
        #expect(tags.count == 2)
        #expect(tags[0].name == "v1.0")
        #expect(tags[1].targetSha == "commitC")
    }
}

// MARK: - JiraLinkerTests

@Suite("JiraLinkerTests")
struct JiraLinkerTests {

    private let baseURL = "https://jira.example.com"
    private var projects: [JiraProject] {
        [JiraProject(key: "PROJ", description: "Main Project"),
         JiraProject(key: "INFRA", description: "Infrastructure")]
    }

    @Test("Einzel-Treffer → korrekte Browse-URL")
    func singleMatch() {
        let tickets = JiraLinker.tickets(in: "fix: PROJ-42 crashes on start",
                                         projects: projects, baseURL: baseURL)
        #expect(tickets.count == 1)
        #expect(tickets[0].key == "PROJ-42")
        #expect(tickets[0].url.absoluteString == "https://jira.example.com/browse/PROJ-42")
        #expect(tickets[0].projectDescription == "Main Project")
    }

    @Test("Mehrere Tickets aus verschiedenen Projekten")
    func multipleProjects() {
        let text = "feat: PROJ-1 und INFRA-7 integriert"
        let tickets = JiraLinker.tickets(in: text, projects: projects, baseURL: baseURL)
        #expect(tickets.count == 2)
        #expect(tickets.map(\.key) == ["PROJ-1", "INFRA-7"])
    }

    @Test("Duplikate werden dedupliziert")
    func deduplication() {
        let text = "fix: PROJ-10 behoben, PROJ-10 war kritisch"
        let tickets = JiraLinker.tickets(in: text, projects: projects, baseURL: baseURL)
        #expect(tickets.count == 1)
        #expect(tickets[0].key == "PROJ-10")
    }

    @Test("Nicht konfigurierter Key wird ignoriert")
    func unconfiguredKeyIgnored() {
        let tickets = JiraLinker.tickets(in: "fix: FOO-99 crash",
                                         projects: projects, baseURL: baseURL)
        #expect(tickets.isEmpty)
    }

    @Test("Wortgrenze: XPROJ-1 ist kein Treffer für Key PROJ")
    func wordBoundary() {
        let tickets = JiraLinker.tickets(in: "update XPROJ-1 config",
                                         projects: projects, baseURL: baseURL)
        #expect(tickets.isEmpty)
    }

    @Test("Basis-URL mit abschließendem Slash → identische URL")
    func baseURLWithTrailingSlash() {
        let tickets = JiraLinker.tickets(in: "PROJ-5 fix",
                                         projects: projects, baseURL: baseURL + "/")
        #expect(tickets.count == 1)
        #expect(tickets[0].url.absoluteString == "https://jira.example.com/browse/PROJ-5")
    }

    @Test("Leere Basis-URL → keine Treffer")
    func emptyBaseURL() {
        let tickets = JiraLinker.tickets(in: "PROJ-1 fix", projects: projects, baseURL: "")
        #expect(tickets.isEmpty)
    }

    @Test("Leerer Key in Projektliste wird übersprungen")
    func emptyKeySkipped() {
        let projs = [JiraProject(key: "", description: "Leer"), JiraProject(key: "PROJ", description: "P")]
        let tickets = JiraLinker.tickets(in: "PROJ-3 fix", projects: projs, baseURL: baseURL)
        #expect(tickets.count == 1)
        #expect(tickets[0].key == "PROJ-3")
    }

    @Test("Beschreibung korrekt durchgereicht")
    func descriptionPropagated() {
        let tickets = JiraLinker.tickets(in: "INFRA-2 update",
                                         projects: projects, baseURL: baseURL)
        #expect(tickets.first?.projectDescription == "Infrastructure")
    }
}

// MARK: - JiraSettingsTests

@Suite("JiraSettingsTests")
struct JiraSettingsTests {

    /// Isolierter UserDefaults-Suite, um die App-Einstellungen nicht zu verändern
    private var defaults: UserDefaults {
        UserDefaults(suiteName: "de.test.JiraSettingsTests")!
    }

    private func cleanup() {
        defaults.removePersistentDomain(forName: "de.test.JiraSettingsTests")
    }

    @Test("JiraProject Encode/Decode-Roundtrip")
    func jiraProjectRoundtrip() throws {
        defer { cleanup() }
        let projects = [
            JiraProject(id: UUID(), key: "PROJ", description: "Main"),
            JiraProject(id: UUID(), key: "INFRA", description: "Infra")
        ]
        let data = try JSONEncoder().encode(projects)
        let decoded = try JSONDecoder().decode([JiraProject].self, from: data)
        #expect(decoded == projects)
    }

    @Test("Leere Projektliste kodiert und dekodiert korrekt")
    func emptyProjectList() throws {
        let data = try JSONEncoder().encode([JiraProject]())
        let decoded = try JSONDecoder().decode([JiraProject].self, from: data)
        #expect(decoded.isEmpty)
    }
}

// MARK: - BlameParserTests

@Suite("BlameParserTests")
struct BlameParserTests {

    // Minimal-Porcelain-Ausgabe: 2 Commits, 3 Zeilen.
    // sha1: 2 Zeilen (zweite ohne neuen Meta-Block → Cache-Test)
    // sha2: 1 Zeile
    private var sampleOutput: String {
        """
        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 1 1 2
        author Alice
        author-time 1000000000
        summary fix: crash on startup
        \tlet x = 1
        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 2 2
        \tlet y = 2
        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb 3 3 1
        author Bob
        author-time 1100000000
        summary feat: add feature
        \treturn x + y
        """
    }

    @Test("Korrekte Anzahl Zeilen")
    func lineCount() {
        let lines = BlameParser.parse(sampleOutput)
        #expect(lines.count == 3)
    }

    @Test("SHA und shortSha korrekt")
    func shaAndShortSha() {
        let lines = BlameParser.parse(sampleOutput)
        #expect(lines[0].sha == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
        #expect(lines[0].shortSha == "aaaaaaaa")
        #expect(lines[2].sha == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
        #expect(lines[2].shortSha == "bbbbbbbb")
    }

    @Test("Autor korrekt geparst")
    func author() {
        let lines = BlameParser.parse(sampleOutput)
        #expect(lines[0].author == "Alice")
        #expect(lines[2].author == "Bob")
    }

    @Test("Datum aus author-time (Epoch) korrekt")
    func date() {
        let lines = BlameParser.parse(sampleOutput)
        #expect(lines[0].date == Date(timeIntervalSince1970: 1_000_000_000))
        #expect(lines[2].date == Date(timeIntervalSince1970: 1_100_000_000))
    }

    @Test("Summary korrekt")
    func summary() {
        let lines = BlameParser.parse(sampleOutput)
        #expect(lines[0].summary == "fix: crash on startup")
        #expect(lines[2].summary == "feat: add feature")
    }

    @Test("Inhalt ohne führendes Tab")
    func content() {
        let lines = BlameParser.parse(sampleOutput)
        #expect(lines[0].content == "let x = 1")
        #expect(lines[1].content == "let y = 2")
        #expect(lines[2].content == "return x + y")
    }

    @Test("Zeilennummern fortlaufend")
    func lineNumbers() {
        let lines = BlameParser.parse(sampleOutput)
        #expect(lines.map(\.lineNumber) == [1, 2, 3])
    }

    @Test("Cache: zweite Zeile desselben Commits erbt Metadaten")
    func cacheInheritance() {
        let lines = BlameParser.parse(sampleOutput)
        // Zeile 2 gehört zu sha1 (kein neuer Meta-Block), muss dennoch Autor haben
        #expect(lines[1].author == "Alice")
        #expect(lines[1].summary == "fix: crash on startup")
    }

    @Test("Leere Eingabe → leeres Ergebnis")
    func emptyInput() {
        let lines = BlameParser.parse("")
        #expect(lines.isEmpty)
    }
}

// MARK: - RepoRefSnapshotTests

@Suite("RepoRefSnapshot — Parser und Diff")
struct RepoRefSnapshotTests {

    // MARK: - parseForEachRef

    @Test("parseForEachRef: mehrere Zeilen → korrektes Dictionary")
    func parseForEachRefBasic() {
        // SHAs sind exakt 40 Hex-Zeichen
        let shaMain    = "aabbccddeeff00112233445566778899aabbccdd"
        let shaFeature = "1122334455667788990011223344556677889900"
        let shaRemote  = "fedcba9876543210fedcba9876543210fedcba98"
        let output = """
        \(shaMain) refs/heads/main
        \(shaFeature) refs/heads/feature/x
        \(shaRemote) refs/remotes/origin/main
        """
        let result = RepoRefSnapshot.parseForEachRef(output)
        #expect(result["refs/heads/main"] == shaMain)
        #expect(result["refs/heads/feature/x"] == shaFeature)
        #expect(result["refs/remotes/origin/main"] == shaRemote)
        #expect(result.count == 3)
    }

    @Test("parseForEachRef: leere Eingabe → leeres Dictionary")
    func parseForEachRefEmpty() {
        let result = RepoRefSnapshot.parseForEachRef("")
        #expect(result.isEmpty)
    }

    @Test("parseForEachRef: ungültig kurze SHAs werden verworfen")
    func parseForEachRefShortSha() {
        let output = "abc123 refs/heads/main\n"  // SHA kürzer als 40
        let result = RepoRefSnapshot.parseForEachRef(output)
        #expect(result.isEmpty)
    }

    // MARK: - parseLsRemote

    @Test("parseLsRemote: normale Ausgabe → korrektes Dictionary")
    func parseLsRemoteBasic() {
        let shaMain    = "aabbccddeeff00112233445566778899aabbccdd"
        let shaDevelop = "1122334455667788990011223344556677889900"
        let output = "\(shaMain)\trefs/heads/main\n\(shaDevelop)\trefs/heads/develop"
        let result = RepoRefSnapshot.parseLsRemote(output)
        #expect(result["refs/heads/main"] == shaMain)
        #expect(result["refs/heads/develop"] == shaDevelop)
        #expect(result.count == 2)
    }

    @Test("parseLsRemote: Peeled-Zeilen (^{}) werden verworfen")
    func parseLsRemotePeeledLines() {
        // Annotierte Tags erzeugen ^{}-Zeilen — bei ls-remote --heads nicht erwartet,
        // aber defensiv abgesichert.
        let shaMain = "aabbccddeeff00112233445566778899aabbccdd"
        let shaTag  = "1122334455667788990011223344556677889900"
        let shaPeel = "fedcba9876543210fedcba9876543210fedcba98"
        let output = "\(shaMain)\trefs/heads/main\n\(shaTag)\trefs/tags/v1.0\n\(shaPeel)\trefs/tags/v1.0^{}"
        let result = RepoRefSnapshot.parseLsRemote(output)
        #expect(result.keys.contains("refs/tags/v1.0^{}") == false)
        // Die anderen zwei bleiben
        #expect(result.count == 2)
    }

    @Test("parseLsRemote: leere Eingabe → leeres Dictionary")
    func parseLsRemoteEmpty() {
        let result = RepoRefSnapshot.parseLsRemote("")
        #expect(result.isEmpty)
    }

    // MARK: - remoteAhead

    @Test("remoteAhead: Server-SHA weicht ab → wird gezählt")
    func remoteAheadDifferentSha() {
        let localSha  = "aabbccddeeff00112233445566778899aabbccdd"
        let remoteSha = "1122334455667788990011223344556677889900"
        let local  = ["refs/remotes/origin/main": localSha]
        let remote = ["refs/heads/main": remoteSha]
        let count = RepoRefSnapshot.remoteAhead(
            localSignature: local,
            remoteHeads: remote,
            remoteName: "origin"
        )
        #expect(count == 1)
    }

    @Test("remoteAhead: SHAs identisch → 0")
    func remoteAheadSameSha() {
        let sha = "aabbccddeeff00112233445566778899aabbccdd"
        let local  = ["refs/remotes/origin/main": sha]
        let remote = ["refs/heads/main": sha]
        let count = RepoRefSnapshot.remoteAhead(
            localSignature: local,
            remoteHeads: remote,
            remoteName: "origin"
        )
        #expect(count == 0)
    }

    @Test("remoteAhead: lokales Remote-Tracking-Ref fehlt → wird gezählt")
    func remoteAheadMissingLocalRef() {
        // Kein lokales refs/remotes/origin/newbranch → wird als „neu" gezählt
        let local: [String: String] = [:]
        let remote = ["refs/heads/newbranch": "fedcba9876543210fedcba9876543210fedcba98"]
        let count = RepoRefSnapshot.remoteAhead(
            localSignature: local,
            remoteHeads: remote,
            remoteName: "origin"
        )
        #expect(count == 1)
    }

    @Test("remoteAhead: leere Eingaben → 0")
    func remoteAheadEmptyInputs() {
        #expect(RepoRefSnapshot.remoteAhead(localSignature: [:], remoteHeads: [:], remoteName: "origin") == 0)
        #expect(RepoRefSnapshot.remoteAhead(localSignature: [:], remoteHeads: [:], remoteName: "") == 0)
    }

    @Test("remoteAhead: mehrere Branches, teils gleich, teils abweichend")
    func remoteAheadMixed() {
        let sha1    = "aabbccddeeff00112233445566778899aabbccdd"
        let sha2    = "1122334455667788990011223344556677889900"
        let sha2new = "fedcba9876543210fedcba9876543210fedcba98"
        let local: [String: String] = [
            "refs/remotes/origin/main": sha1,
            "refs/remotes/origin/develop": sha2
        ]
        let remote: [String: String] = [
            "refs/heads/main": sha1,       // identisch → nicht gezählt
            "refs/heads/develop": sha2new  // abweichend → gezählt
        ]
        let count = RepoRefSnapshot.remoteAhead(
            localSignature: local,
            remoteHeads: remote,
            remoteName: "origin"
        )
        #expect(count == 1)
    }

    // MARK: - RepoNewCommits.hasNews

    @Test("RepoNewCommits.hasNews: false wenn beides 0/false")
    func hasNewsNone() {
        let status = RepoNewCommits()
        #expect(status.hasNews == false)
    }

    @Test("RepoNewCommits.hasNews: true bei lokalem Change")
    func hasNewsLocal() {
        var status = RepoNewCommits()
        status.hasLocalChanges = true
        #expect(status.hasNews == true)
    }

    @Test("RepoNewCommits.hasNews: true bei Remote-Ahead")
    func hasNewsRemote() {
        var status = RepoNewCommits()
        status.remoteAheadBranches = 2
        #expect(status.hasNews == true)
    }
}

// MARK: - BranchTree — Baumaufbau

@Suite("BranchTree — Baumaufbau")
struct BranchTreeTests {

    private func makeBranch(name: String, isRemote: Bool = false, remoteName: String? = nil) -> Branch {
        Branch(
            name: name, shortName: name, isCurrent: false, isRemote: isRemote, remoteName: remoteName,
            tipSha: "aaa0000000000000000000000000000000000000",
            upstreamName: nil, ahead: nil, behind: nil
        )
    }

    @Test("Branch ohne '/' wird zum Top-Level-Blatt")
    func branchWithoutSlashIsTopLevelLeaf() {
        let nodes = BranchTree.build([makeBranch(name: "main")], nameOf: \.name)
        #expect(nodes.count == 1)
        if case .leaf(let leaf) = nodes[0] {
            #expect(leaf.displayName == "main")
        } else {
            Issue.record("Erwartete .leaf, bekam \(nodes[0])")
        }
    }

    @Test("Ein '/' im Namen erzeugt einen Ordner mit einem Kind")
    func oneSlashCreatesFolder() {
        let nodes = BranchTree.build([makeBranch(name: "feature/login")], nameOf: \.name)
        #expect(nodes.count == 1)
        if case .folder(let name, let children) = nodes[0] {
            #expect(name == "feature")
            #expect(children.count == 1)
            #expect(children[0].displayName == "login")
        } else {
            Issue.record("Erwartete .folder, bekam \(nodes[0])")
        }
    }

    @Test("Mehrere '/' erzeugen nur eine Ordnerebene — der Rest bleibt Teil des Blattnamens")
    func multipleSlashesOnlyOneFolderLevel() {
        let nodes = BranchTree.build([makeBranch(name: "feature/foo/bar")], nameOf: \.name)
        #expect(nodes.count == 1)
        if case .folder(let name, let children) = nodes[0] {
            #expect(name == "feature")
            #expect(children.count == 1)
            #expect(children[0].displayName == "foo/bar")
        } else {
            Issue.record("Erwartete .folder, bekam \(nodes[0])")
        }
    }

    @Test("Mehrere Branches im selben Ordner werden gruppiert")
    func multipleBranchesGroupIntoSameFolder() {
        let nodes = BranchTree.build(
            [makeBranch(name: "feature/a"), makeBranch(name: "feature/b")],
            nameOf: \.name
        )
        #expect(nodes.count == 1)
        if case .folder(let name, let children) = nodes[0] {
            #expect(name == "feature")
            #expect(children.count == 2)
        } else {
            Issue.record("Erwartete .folder, bekam \(nodes[0])")
        }
    }

    @Test("Ordner und Top-Level-Blätter werden gemeinsam nach sortKey sortiert")
    func foldersAndLeavesSortedTogether() {
        let nodes = BranchTree.build(
            [makeBranch(name: "main"), makeBranch(name: "feature/x"), makeBranch(name: "zulu")],
            nameOf: \.name
        )
        #expect(nodes.map(\.sortKey) == ["feature", "main", "zulu"])
    }

    @Test("Sortierung ist lokalisiert case-insensitiv")
    func sortIsCaseInsensitive() {
        let nodes = BranchTree.build(
            [makeBranch(name: "Zulu"), makeBranch(name: "apple")],
            nameOf: \.name
        )
        #expect(nodes.map(\.sortKey) == ["apple", "Zulu"])
    }

    @Test("Leere Eingabe ergibt leeres Ergebnis")
    func emptyInputYieldsEmptyResult() {
        #expect(BranchTree.build([], nameOf: \.name).isEmpty)
    }
}

// MARK: - DiffParser — Zeilennummern

@Suite("DiffParser — Zeilennummern")
struct DiffParserLineNumberTests {

    // MARK: parseHunkHeader

    @Test("Vollständiger Header @@ -10,7 +12,9 @@")
    func parseFullHeader() {
        let result = DiffParser.parseHunkHeader("@@ -10,7 +12,9 @@")
        #expect(result?.oldStart == 10)
        #expect(result?.newStart == 12)
    }

    @Test("Header ohne Count @@ -1 +1 @@")
    func parseHeaderNoCount() {
        let result = DiffParser.parseHunkHeader("@@ -1 +1 @@")
        #expect(result?.oldStart == 1)
        #expect(result?.newStart == 1)
    }

    @Test("Header mit Null-Zeilen @@ -0,0 +1 @@")
    func parseHeaderZeroOld() {
        let result = DiffParser.parseHunkHeader("@@ -0,0 +1 @@")
        #expect(result?.oldStart == 0)
        #expect(result?.newStart == 1)
    }

    @Test("Header mit nachfolgendem Kontext-Text")
    func parseHeaderWithContext() {
        let result = DiffParser.parseHunkHeader("@@ -55,6 +55,7 @@ func myFunc() {")
        #expect(result?.oldStart == 55)
        #expect(result?.newStart == 55)
    }

    @Test("Ungültiger Header gibt nil zurück")
    func parseInvalidHeader() {
        #expect(DiffParser.parseHunkHeader("not a header") == nil)
        #expect(DiffParser.parseHunkHeader("") == nil)
        #expect(DiffParser.parseHunkHeader("@@ no numbers @@") == nil)
    }

    // MARK: parse — Nummern-Zuweisung

    /// Kleiner Patch-String mit einer Kontextzeile, einer Deletion, einer Addition.
    private static let simplePatch = """
    diff --git a/file.txt b/file.txt
    --- a/file.txt
    +++ b/file.txt
    @@ -3,3 +3,3 @@
      context1
    -deleted line
    +added line
      context2
    """

    @Test("Kontextzeilen tragen alte UND neue Nummer")
    func contextLineHasBothNumbers() throws {
        let diff = DiffParser.parse(Self.simplePatch, sha: "abc1234")
        let lines = try #require(diff.files.first?.hunks.first?.lines)
        // Erste Zeile ist " context1" — context, startet bei oldNo=3, newNo=3
        let first = try #require(lines.first)
        #expect(first.type == .context)
        #expect(first.oldLineNumber == 3)
        #expect(first.newLineNumber == 3)
    }

    @Test("Deletion hat alte Nummer, keine neue")
    func deletionHasOnlyOldNumber() throws {
        let diff = DiffParser.parse(Self.simplePatch, sha: "abc1234")
        let lines = try #require(diff.files.first?.hunks.first?.lines)
        // Zweite Zeile ist "-deleted line"
        let deletion = try #require(lines.first(where: { $0.type == .deletion }))
        #expect(deletion.oldLineNumber == 4)
        #expect(deletion.newLineNumber == nil)
    }

    @Test("Addition hat neue Nummer, keine alte")
    func additionHasOnlyNewNumber() throws {
        let diff = DiffParser.parse(Self.simplePatch, sha: "abc1234")
        let lines = try #require(diff.files.first?.hunks.first?.lines)
        // Dritte Zeile ist "+added line"
        let addition = try #require(lines.first(where: { $0.type == .addition }))
        #expect(addition.oldLineNumber == nil)
        #expect(addition.newLineNumber == 4)
    }

    @Test("Zählung läuft über Zeilen hinweg korrekt fort")
    func counterAdvancesCorrectly() throws {
        let diff = DiffParser.parse(Self.simplePatch, sha: "abc1234")
        let lines = try #require(diff.files.first?.hunks.first?.lines)
        // context1: old=3, new=3
        // deletion: old=4, new=nil
        // addition: old=nil, new=4
        // context2: old=5, new=5
        let last = try #require(lines.last)
        #expect(last.type == .context)
        #expect(last.oldLineNumber == 5)
        #expect(last.newLineNumber == 5)
    }

    /// Patch mit zwei Hunks — Nummern müssen pro Hunk neu starten.
    private static let twoHunkPatch = """
    diff --git a/file.txt b/file.txt
    --- a/file.txt
    +++ b/file.txt
    @@ -1,2 +1,2 @@
     lineA
    -lineB
    +lineB_new
    @@ -10,2 +10,2 @@
     lineC
    -lineD
    +lineD_new
    """

    @Test("Zweiter Hunk startet mit eigenen Zeilennummern")
    func secondHunkStartNumbers() throws {
        let diff = DiffParser.parse(Self.twoHunkPatch, sha: "abc1234")
        let hunks = try #require(diff.files.first?.hunks)
        #expect(hunks.count == 2)
        let secondLines = hunks[1].lines
        // Erste Zeile im zweiten Hunk: " lineC", old=10, new=10
        let firstInSecond = try #require(secondLines.first)
        #expect(firstInSecond.oldLineNumber == 10)
        #expect(firstInSecond.newLineNumber == 10)
    }

    // MARK: DiffFile.maxLineNumber

    @Test("maxLineNumber gibt die höchste Zeilennummer zurück")
    func maxLineNumber() throws {
        let diff = DiffParser.parse(Self.twoHunkPatch, sha: "abc1234")
        let file = try #require(diff.files.first)
        // Zweiter Hunk endet bei old=11, new=11 → max = 11
        #expect(file.maxLineNumber == 11)
    }

    @Test("maxLineNumber ist 0 bei leerem Diff")
    func maxLineNumberEmpty() {
        let diff = DiffParser.parse("", sha: "abc1234")
        let max = diff.files.first?.maxLineNumber ?? 0
        #expect(max == 0)
    }
}

// MARK: - AppAppearance

@Suite("AppAppearance")
struct AppAppearanceTests {

    @Test("colorScheme: system → nil")
    func systemIsNil() {
        #expect(AppAppearance.system.colorScheme == nil)
    }

    @Test("colorScheme: light → .light")
    func lightIsLight() {
        #expect(AppAppearance.light.colorScheme == .light)
    }

    @Test("colorScheme: dark → .dark")
    func darkIsDark() {
        #expect(AppAppearance.dark.colorScheme == .dark)
    }

    @Test("rawValue Round-Trip: system")
    func rawValueSystem() {
        #expect(AppAppearance(rawValue: "system") == .system)
    }

    @Test("rawValue Round-Trip: light")
    func rawValueLight() {
        #expect(AppAppearance(rawValue: "light") == .light)
    }

    @Test("rawValue Round-Trip: dark")
    func rawValueDark() {
        #expect(AppAppearance(rawValue: "dark") == .dark)
    }

    @Test("Ungültiger rawValue gibt nil zurück")
    func invalidRawValue() {
        #expect(AppAppearance(rawValue: "auto") == nil)
        #expect(AppAppearance(rawValue: "") == nil)
    }

    @Test("label: Werte korrekt")
    func labels() {
        #expect(AppAppearance.system.label == "Wie System")
        #expect(AppAppearance.light.label == "Hell")
        #expect(AppAppearance.dark.label == "Dunkel")
    }

    @Test("allCases enthält genau 3 Werte")
    func allCasesCount() {
        #expect(AppAppearance.allCases.count == 3)
    }

    @Test("AppSettings Round-Trip: dark")
    func settingsRoundTripDark() {
        withIsolatedSettings { settings in
            settings.setAppearance(.dark)
            #expect(settings.appearance == .dark)
        }
    }

    @Test("AppSettings: kein gespeicherter Wert ergibt Default system")
    func settingsDefaultSystem() {
        // Eigene saubere Sandbox: temporären Key verwenden, der nie geschrieben wird
        let tempKey = "appearance_test_default_\(UUID().uuidString)"
        UserDefaults.standard.removeObject(forKey: tempKey)
        // Direkt über AppAppearance prüfen: kein gespeicherter String → Default
        let raw = UserDefaults.standard.string(forKey: tempKey)
        let result = raw.flatMap { AppAppearance(rawValue: $0) } ?? AppSettings.defaultAppearance
        #expect(result == .system)
    }

    @Test("nsAppearance: system → nil")
    func nsAppearanceSystemIsNil() {
        #expect(AppAppearance.system.nsAppearance == nil)
    }

    @Test("nsAppearance: light → .aqua")
    func nsAppearanceLightIsAqua() {
        #expect(AppAppearance.light.nsAppearance?.name == .aqua)
    }

    @Test("nsAppearance: dark → .darkAqua")
    func nsAppearanceDarkIsDarkAqua() {
        #expect(AppAppearance.dark.nsAppearance?.name == .darkAqua)
    }
}

// MARK: - AppSettings Erweitert (JIRA, Auto-Refresh, Poll-Intervall, Anzeige)

@Suite("AppSettings — Erweitert")
struct AppSettingsExtendedTests {

    // MARK: JIRA Base URL

    @Test("jiraBaseURL — leer wenn nie gesetzt")
    func jiraBaseURLDefault() {
        withIsolatedSettings { settings in
            #expect(settings.jiraBaseURL == "")
        }
    }

    @Test("jiraBaseURL — Round-Trip")
    func jiraBaseURLRoundTrip() {
        withIsolatedSettings { settings in
            settings.setJiraBaseURL("https://test.atlassian.net")
            #expect(settings.jiraBaseURL == "https://test.atlassian.net")
        }
    }

    // MARK: JIRA Projects

    @Test("jiraProjects — leer wenn nie gesetzt")
    func jiraProjectsDefault() {
        withIsolatedSettings { settings in
            #expect(settings.jiraProjects.isEmpty)
        }
    }

    @Test("jiraProjects — Encode/Decode Round-Trip")
    func jiraProjectsRoundTrip() {
        withIsolatedSettings { settings in
            var p = JiraProject()
            p.key = "PROJ"
            p.description = "Test"
            settings.setJiraProjects([p])
            let loaded = settings.jiraProjects
            #expect(loaded.count == 1)
            #expect(loaded.first?.key == "PROJ")
        }
    }

    // MARK: Auto-Refresh

    @Test("autoRefreshEnabled — Default ist true wenn Key fehlt")
    func autoRefreshDefault() {
        withIsolatedSettings { settings in
            #expect(settings.autoRefreshEnabled == AppSettings.defaultAutoRefreshEnabled)
        }
    }

    @Test("autoRefreshEnabled — Round-Trip false")
    func autoRefreshFalse() {
        withIsolatedSettings { settings in
            settings.setAutoRefreshEnabled(false)
            #expect(settings.autoRefreshEnabled == false)
        }
    }

    @Test("autoRefreshEnabled — Round-Trip true")
    func autoRefreshTrue() {
        withIsolatedSettings { settings in
            settings.setAutoRefreshEnabled(true)
            #expect(settings.autoRefreshEnabled == true)
        }
    }

    // MARK: Remote Poll Interval

    @Test("remotePollInterval — Default wenn Key fehlt")
    func pollIntervalDefault() {
        withIsolatedSettings { settings in
            #expect(settings.remotePollInterval == AppSettings.defaultRemotePollInterval)
        }
    }

    @Test("remotePollInterval — 0 explizit bedeutet deaktiviert")
    func pollIntervalExplicitZero() {
        withIsolatedSettings { settings in
            settings.setRemotePollInterval(0)
            #expect(settings.remotePollInterval == 0)
        }
    }

    @Test("remotePollInterval — gültiger Wert über Minimum")
    func pollIntervalValid() {
        withIsolatedSettings { settings in
            settings.setRemotePollInterval(120)
            #expect(settings.remotePollInterval == 120)
        }
    }

    @Test("remotePollInterval — unter Minimum wird auf Minimum geklemmt")
    func pollIntervalClamped() {
        withIsolatedSettings { settings in
            settings.setRemotePollInterval(10)
            #expect(settings.remotePollInterval == AppSettings.minimumRemotePollInterval)
        }
    }

    // MARK: showDiffLineNumbers

    @Test("showDiffLineNumbers — Default ist true wenn Key fehlt")
    func lineNumbersDefault() {
        withIsolatedSettings { settings in
            #expect(settings.showDiffLineNumbers == true)
        }
    }

    @Test("showDiffLineNumbers — Round-Trip false")
    func lineNumbersFalse() {
        withIsolatedSettings { settings in
            settings.setShowDiffLineNumbers(false)
            #expect(settings.showDiffLineNumbers == false)
        }
    }

    @Test("showDiffLineNumbers — Round-Trip true")
    func lineNumbersTrue() {
        withIsolatedSettings { settings in
            settings.setShowDiffLineNumbers(true)
            #expect(settings.showDiffLineNumbers == true)
        }
    }

    // MARK: Erscheinungsbild

    @Test("appearance — ungültiger rawValue ergibt Default")
    func appearanceInvalidRaw() {
        withIsolatedSettings { settings in
            settings.defaults.set("invalid_scheme", forKey: AppSettings.appearanceKey)
            #expect(settings.appearance == AppSettings.defaultAppearance)
        }
    }

    @Test("appearance — Round-Trip light")
    func appearanceRoundTripLight() {
        withIsolatedSettings { settings in
            settings.setAppearance(.light)
            #expect(settings.appearance == .light)
        }
    }
}

// MARK: - RepositoryViewModel Einheitstests (ohne echtes git-Repository)

@Suite("RepositoryViewModel — Einheit")
@MainActor
struct RepositoryViewModelUnitTests {

    private func makeVM() -> RepositoryViewModel {
        RepositoryViewModel(repository: RepositoryBookmark(
            name: "test",
            path: URL(fileURLWithPath: "/tmp/nonexistent-vm-\(UUID().uuidString)")
        ))
    }

    // MARK: Branch-Baum (abgeleitet aus `branches`)

    @Test("branches-Zuweisung baut localBranchTree/remoteNames/remoteBranchTrees automatisch neu auf")
    func branchesAssignmentRebuildsDerivedTrees() {
        let vm = makeVM()
        let local = Branch(
            name: "main", shortName: "main", isCurrent: true, isRemote: false, remoteName: nil,
            tipSha: "a", upstreamName: nil, ahead: nil, behind: nil
        )
        let feature = Branch(
            name: "feature/x", shortName: "feature/x", isCurrent: false, isRemote: false, remoteName: nil,
            tipSha: "b", upstreamName: nil, ahead: nil, behind: nil
        )
        let remote = Branch(
            name: "origin/main", shortName: "main", isCurrent: false, isRemote: true, remoteName: "origin",
            tipSha: "a", upstreamName: nil, ahead: nil, behind: nil
        )

        vm.branches = [local, feature, remote]

        // "main"-Leaf + "feature"-Ordner
        #expect(vm.localBranchTree.count == 2)
        #expect(vm.remoteNames == ["origin"])
        #expect(vm.remoteBranchTrees["origin"]?.count == 1)
    }

    @Test("branches = [] leert die abgeleiteten Bäume wieder")
    func emptyBranchesClearsDerivedTrees() {
        let vm = makeVM()
        vm.branches = [Branch(
            name: "main", shortName: "main", isCurrent: true, isRemote: false, remoteName: nil,
            tipSha: "a", upstreamName: nil, ahead: nil, behind: nil
        )]
        vm.branches = []
        #expect(vm.localBranchTree.isEmpty)
        #expect(vm.remoteNames.isEmpty)
        #expect(vm.remoteBranchTrees.isEmpty)
    }

    // MARK: Such-State

    @Test("isSearchActive ist initial false")
    func searchActiveInitial() {
        #expect(!makeVM().isSearchActive)
    }

    @Test("visibleGraphRows gibt graphRows zurück wenn Suche inaktiv")
    func visibleRowsNoSearch() {
        let vm = makeVM()
        #expect(vm.visibleGraphRows.isEmpty)
        #expect(vm.visibleCanLoadMore)
    }

    @Test("visibleGraphRows gibt searchGraphRows zurück bei aktiver Suche")
    func visibleRowsWithSearch() {
        let vm = makeVM()
        var c = CommitSearchCriteria()
        c.message = "fix"
        vm.updateSearch(c)
        #expect(vm.visibleGraphRows.isEmpty)        // searchGraphRows ist leer, aber korrekter Pfad
        #expect(vm.visibleCanLoadMore)              // searchCanLoadMore ist initial true
    }

    @Test("updateSearch mit inaktiven Kriterien leert Such-State synchron")
    func updateSearchInactiveClearsState() {
        let vm = makeVM()
        vm.updateSearch(CommitSearchCriteria())     // isActive == false
        #expect(vm.searchResults.isEmpty)
        #expect(vm.searchGraphRows.isEmpty)
        #expect(!vm.isSearchActive)
    }

    @Test("updateSearch mit aktiven Kriterien setzt isSearchActive")
    func updateSearchActiveSetsSearchActive() {
        let vm = makeVM()
        var c = CommitSearchCriteria()
        c.message = "query"
        vm.updateSearch(c)
        #expect(vm.isSearchActive)
    }

    // MARK: selectedCommit

    @Test("selectedCommit gibt nil wenn ID nicht in commits enthalten")
    func selectedCommitIDNotFound() {
        let vm = makeVM()
        vm.selectedCommitID = "notexistent"
        #expect(vm.selectedCommit == nil)
    }

    @Test("selectedCommit gibt nil bei aktiver Suche ohne Treffer")
    func selectedCommitSearchActiveMiss() {
        let vm = makeVM()
        vm.selectedCommitID = "deadbeef"
        var c = CommitSearchCriteria()
        c.message = "query"
        vm.updateSearch(c)
        #expect(vm.selectedCommit == nil)
    }

    // MARK: selectCommit

    @Test("selectCommit setzt branchJumpMessage wenn SHA fehlt und nicht am Laden")
    func selectCommitMissingMessage() async throws {
        let vm = makeVM()
        vm.selectCommit(bySha: "aabbccdd1122")
        // Die Suche nach dem Commit läuft asynchron (Hinweis „wird gesucht…" bzw. Ergebnis)
        for _ in 0..<100 {
            if vm.branchJumpMessage != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(vm.branchJumpMessage != nil)
    }

    // MARK: requestBlame

    @Test("requestBlame ohne ausgewählten Commit öffnet kein Sheet")
    func requestBlameWithoutCommit() {
        let vm = makeVM()
        vm.requestBlame(path: "file.swift")
        #expect(!vm.showBlameSheet)
    }

    // MARK: load / loadMore (Fehlerpfade auf nicht-existierendem Pfad)

    @Test("load() auf nicht-existierendem Pfad setzt isLoading zurück")
    func loadErrorResetsIsLoading() async {
        let vm = makeVM()
        await vm.load()
        #expect(!vm.isLoading)
    }

    @Test("load() auf nicht-existierendem Pfad setzt errorMessage")
    func loadErrorSetsMessage() async {
        let vm = makeVM()
        await vm.load()
        #expect(vm.errorMessage != nil)
    }

    @Test("loadMore() auf nicht-existierendem Pfad setzt isLoadingMore zurück")
    func loadMoreErrorResetsFlag() async {
        let vm = makeVM()
        await vm.loadMore()
        #expect(!vm.isLoadingMore)
    }
}

// MARK: - DiffModels

@Suite("DiffModels")
struct DiffModelsTests {

    @Test("maxLineNumber gibt 0 zurück für leere Hunks")
    func maxLineNumberEmpty() {
        let file = DiffFile(id: 0, oldPath: "a.swift", newPath: "a.swift",
                            hunks: [], addedLines: 0, deletedLines: 0)
        #expect(file.maxLineNumber == 0)
    }

    @Test("maxLineNumber gibt höchste newLineNumber zurück")
    func maxLineNumberFromNew() {
        let l1 = DiffLine(id: 0, type: .context,  content: "x",  oldLineNumber: 5,  newLineNumber: 5)
        let l2 = DiffLine(id: 1, type: .addition, content: "+y", oldLineNumber: nil, newLineNumber: 12)
        let hunk = DiffHunk(id: 0, header: "@@ -5 +5,2 @@", lines: [l1, l2])
        let file = DiffFile(id: 0, oldPath: "a.swift", newPath: "a.swift",
                            hunks: [hunk], addedLines: 1, deletedLines: 0)
        #expect(file.maxLineNumber == 12)
    }

    @Test("maxLineNumber berücksichtigt oldLineNumber")
    func maxLineNumberFromOld() {
        let l = DiffLine(id: 0, type: .deletion, content: "-x", oldLineNumber: 20, newLineNumber: nil)
        let hunk = DiffHunk(id: 0, header: "@@ -20 +20 @@", lines: [l])
        let file = DiffFile(id: 0, oldPath: "a.swift", newPath: "a.swift",
                            hunks: [hunk], addedLines: 0, deletedLines: 1)
        #expect(file.maxLineNumber == 20)
    }

    @Test("changeType ist .modified für gleiche Pfade")
    func changeTypeModified() {
        let file = DiffFile(id: 0, oldPath: "file.swift", newPath: "file.swift",
                            hunks: [], addedLines: 1, deletedLines: 0)
        #expect(file.changeType == .modified)
    }

    @Test("displayName gibt den Pfad direkt aus wenn alt == neu")
    func displayNameSamePaths() {
        let file = DiffFile(id: 0, oldPath: "file.swift", newPath: "file.swift",
                            hunks: [], addedLines: 0, deletedLines: 0)
        #expect(file.displayName == "file.swift")
    }
}

// MARK: - Branch und GitTag id-Eigenschaft

@Suite("Branch — id-Eigenschaft")
struct BranchIdTests {

    @Test("id entspricht name")
    func branchIdIsName() {
        let b = Branch(name: "main", shortName: "main", isCurrent: true, isRemote: false,
                       remoteName: nil, tipSha: "abc123",
                       upstreamName: nil, ahead: nil, behind: nil)
        #expect(b.id == "main")
    }
}

@Suite("GitTag — id-Eigenschaft")
struct GitTagIdTests {

    @Test("id entspricht name")
    func tagIdIsName() {
        let tag = GitTag(name: "v1.2", targetSha: "deadbeef")
        #expect(tag.id == "v1.2")
    }
}

// MARK: - RepoStatus (reine Helfer)

@Suite("RepoStatus — Helfer")
struct RepoStatusTests {

    // parsePorcelainDirty

    @Test("Leere Ausgabe → nicht dirty")
    func emptyOutputNotDirty() {
        #expect(!RepoStatus.parsePorcelainDirty(""))
    }

    @Test("Nur Whitespace → nicht dirty")
    func whitespaceNotDirty() {
        #expect(!RepoStatus.parsePorcelainDirty("  \n  "))
    }

    @Test("Porcelain-Zeile → dirty")
    func modifiedFileDirty() {
        #expect(RepoStatus.parsePorcelainDirty(" M Sources/Foo.swift"))
    }

    @Test("Untracked-Zeile → dirty")
    func untrackedFileDirty() {
        #expect(RepoStatus.parsePorcelainDirty("?? NewFile.swift"))
    }

    // parsePorcelainV2Branch

    @Test("v2: saubere Arbeitskopie ohne Upstream")
    func v2CleanNoUpstream() {
        let output = "# branch.oid abc123\n# branch.head main"
        let st = RepoStatus.parsePorcelainV2Branch(output)
        #expect(st.currentBranch == "main")
        #expect(!st.hasUpstream)
        #expect(st.aheadCount == 0)
        #expect(st.behindCount == 0)
        #expect(!st.hasUncommittedChanges)
    }

    @Test("v2: detached HEAD ergibt currentBranch nil")
    func v2DetachedHead() {
        let output = "# branch.oid abc123\n# branch.head (detached)"
        let st = RepoStatus.parsePorcelainV2Branch(output)
        #expect(st.currentBranch == nil)
    }

    @Test("v2: Upstream mit ahead/behind")
    func v2UpstreamAheadBehind() {
        let output = """
        # branch.oid abc123
        # branch.head main
        # branch.upstream origin/main
        # branch.ab +2 -3
        """
        let st = RepoStatus.parsePorcelainV2Branch(output)
        #expect(st.hasUpstream)
        #expect(st.aheadCount == 2)
        #expect(st.behindCount == 3)
    }

    @Test("v2: Upstream ohne Abweichung (+0 -0)")
    func v2UpstreamNoDivergence() {
        let output = """
        # branch.oid abc123
        # branch.head main
        # branch.upstream origin/main
        # branch.ab +0 -0
        """
        let st = RepoStatus.parsePorcelainV2Branch(output)
        #expect(st.hasUpstream)
        #expect(st.aheadCount == 0)
        #expect(st.behindCount == 0)
    }

    @Test("v2: geänderte getrackte Datei → hasUncommittedChanges")
    func v2TrackedChangeIsDirty() {
        let output = """
        # branch.oid abc123
        # branch.head main
        1 .M N... 100644 100644 100644 aaa bbb f.txt
        """
        #expect(RepoStatus.parsePorcelainV2Branch(output).hasUncommittedChanges)
    }

    @Test("v2: unversionierte Datei → hasUncommittedChanges")
    func v2UntrackedFileIsDirty() {
        let output = "# branch.oid abc123\n# branch.head main\n? g.txt"
        #expect(RepoStatus.parsePorcelainV2Branch(output).hasUncommittedChanges)
    }

    // relativeLabel

    @Test("Liefert nicht-leeren String für vergangenes Datum")
    func relativeLabelNonEmpty() {
        let past = Date(timeIntervalSinceNow: -3600)
        let label = RepoStatus.relativeLabel(from: past)
        #expect(!label.isEmpty)
    }

    @Test("Referenzdatum now wird berücksichtigt")
    func relativeLabelUsesNowParameter() {
        let anchor = Date(timeIntervalSince1970: 0)
        let now    = Date(timeIntervalSince1970: 7200)
        let label  = RepoStatus.relativeLabel(from: anchor, to: now)
        #expect(!label.isEmpty)
    }

    // isBehind

    @Test("isBehind false ohne Upstream")
    func isBehindFalseWithoutUpstream() {
        var st = RepoStatus()
        st.hasUpstream = false
        st.behindCount = 5
        #expect(!st.isBehind)
    }

    @Test("isBehind false mit Upstream aber behindCount 0")
    func isBehindFalseWhenZero() {
        var st = RepoStatus()
        st.hasUpstream = true
        st.behindCount = 0
        #expect(!st.isBehind)
    }

    @Test("isBehind true mit Upstream und behindCount > 0")
    func isBehindTrueWhenUpstreamAndPositive() {
        var st = RepoStatus()
        st.hasUpstream = true
        st.behindCount = 3
        #expect(st.isBehind)
    }

    // pathExists

    @Test("pathExists ist standardmäßig true")
    func pathExistsDefaultsToTrue() {
        #expect(RepoStatus().pathExists)
    }

    @Test("pathExists lässt sich auf false setzen")
    func pathExistsCanBeSetFalse() {
        var st = RepoStatus()
        st.pathExists = false
        #expect(!st.pathExists)
    }
}

// MARK: - CommandPaletteResult

@Suite("CommandPaletteResult — Suche")
struct CommandPaletteResultTests {

    private func makeRepo(name: String) -> RepositoryBookmark {
        RepositoryBookmark(name: name, path: URL(fileURLWithPath: "/tmp/\(name)"))
    }

    private func makeBranch(name: String, remote: String? = nil) -> Branch {
        Branch(
            name: remote.map { "\($0)/\(name)" } ?? name,
            shortName: name,
            isCurrent: false,
            isRemote: remote != nil,
            remoteName: remote,
            tipSha: "aaa0000000000000000000000000000000000000",
            upstreamName: nil, ahead: nil, behind: nil
        )
    }

    private func makeTag(name: String) -> GitTag {
        GitTag(name: name, targetSha: "bbb0000000000000000000000000000000000000")
    }

    private func makeCommit(subject: String, sha: String = "ccc0000000000000000000000000000000000000") -> Commit {
        Commit(
            sha: sha, shortSha: String(sha.prefix(8)), parents: [],
            author: "A", authorEmail: "a@a.com", date: Date(timeIntervalSince1970: 0),
            subject: subject, body: "", refNames: []
        )
    }

    @Test("Leere Suche zeigt nur Repositories, keine Branches/Tags/Commits")
    func emptyQueryShowsOnlyRepos() {
        let results = CommandPaletteResult.search(
            query: "",
            repositories: [makeRepo(name: "Foo"), makeRepo(name: "Bar")],
            branches: [makeBranch(name: "main")],
            tags: [makeTag(name: "v1.0")],
            commits: [makeCommit(subject: "Initial")]
        )
        #expect(results.count == 2)
        #expect(results.allSatisfy { if case .repository = $0 { true } else { false } })
    }

    @Test("Repository-Name wird case-insensitiv per Teilstring gefunden")
    func repositoryMatchIsCaseInsensitive() {
        let results = CommandPaletteResult.search(
            query: "FOO",
            repositories: [makeRepo(name: "MyFooRepo"), makeRepo(name: "Other")],
            branches: [], tags: [], commits: []
        )
        #expect(results.count == 1)
        #expect(results.first?.title == "MyFooRepo")
    }

    @Test("Ohne geöffnetes Repository (leere Branches/Tags/Commits) liefert eine Suche nur Repo-Treffer")
    func noOpenRepoYieldsOnlyRepoMatches() {
        let results = CommandPaletteResult.search(
            query: "main",
            repositories: [makeRepo(name: "main-project")],
            branches: [], tags: [], commits: []
        )
        #expect(results.count == 1)
        if case .repository(let r) = results.first { #expect(r.name == "main-project") } else { Issue.record("Erwartete .repository") }
    }

    @Test("Branch-, Tag- und Commit-Treffer bei geöffnetem Repository, sobald Suche nicht leer ist")
    func branchTagCommitMatchesWhenRepoOpen() {
        let results = CommandPaletteResult.search(
            query: "rel",
            repositories: [makeRepo(name: "GitClient")],
            branches: [makeBranch(name: "release/1.0"), makeBranch(name: "main")],
            tags: [makeTag(name: "release-tag"), makeTag(name: "v1.0")],
            commits: [makeCommit(subject: "Release vorbereiten"), makeCommit(subject: "Fix", sha: "ddd0000000000000000000000000000000000000")]
        )
        let kinds = results.map { result -> String in
            switch result {
            case .repository: "repo"
            case .branch: "branch"
            case .tag: "tag"
            case .commit: "commit"
            }
        }
        #expect(!kinds.contains("repo")) // "GitClient" enthält "rel" nicht
        #expect(kinds.contains("branch"))
        #expect(kinds.contains("tag"))
        #expect(kinds.contains("commit"))
    }

    @Test("Remote-Branch zeigt Remote-Namen in der Subtitle")
    func remoteBranchSubtitleShowsRemoteName() {
        let result = CommandPaletteResult.branch(makeBranch(name: "main", remote: "origin"))
        #expect(result.subtitle.contains("origin"))
    }

    @Test("Commit-Suche findet über Kurz-SHA-Präfix")
    func commitMatchByShortShaPrefix() {
        let sha = "eeeeeeee00000000000000000000000000000000"
        let results = CommandPaletteResult.search(
            query: "eeeeeeee",
            repositories: [],
            branches: [], tags: [],
            commits: [makeCommit(subject: "Etwas völlig anderes", sha: sha)]
        )
        #expect(results.count == 1)
    }

    @Test("limitPerCategory begrenzt die Trefferzahl pro Kategorie")
    func limitPerCategoryIsRespected() {
        let manyRepos = (0..<20).map { makeRepo(name: "repo-\($0)") }
        let results = CommandPaletteResult.search(
            query: "repo",
            repositories: manyRepos,
            branches: [], tags: [], commits: [],
            limitPerCategory: 3
        )
        #expect(results.count == 3)
    }
}

// MARK: - TerminalService — Auswahl der Terminal-App

@Suite("GitService — Web—URL des Remotes")
struct RemoteWebURLTests {
    private func web(_ remote: String) -> String? {
        GitService.webURL(fromRemoteURL: remote)?.absoluteString
    }

    @Test("HTTPS-URL: .git-Endung wird entfernt")
    func https() {
        #expect(web("https://github.com/user/repo.git") == "https://github.com/user/repo")
    }

    @Test("HTTPS-URL: Zugangsdaten werden entfernt")
    func credentials() {
        #expect(web("https://user:secret@gitlab.com/group/repo.git") == "https://gitlab.com/group/repo")
    }

    @Test("HTTPS-URL: Port bleibt erhalten")
    func httpsPort() {
        #expect(web("https://git.example.com:8443/team/repo.git") == "https://git.example.com:8443/team/repo")
    }

    @Test("scp-artige SSH-Kurzform wird zu https")
    func scpLike() {
        #expect(web("git@github.com:user/repo.git") == "https://github.com/user/repo")
    }

    @Test("ssh://-URL: SSH-Port wird verworfen")
    func sshURL() {
        #expect(web("ssh://git@git.example.com:2222/team/repo.git") == "https://git.example.com/team/repo")
    }

    @Test("Abschließender Slash und Zeilenumbruch werden entfernt")
    func trailingSlashAndNewline() {
        #expect(web("https://github.com/user/repo/\n") == "https://github.com/user/repo")
    }

    @Test("Lokale Pfade und leere Eingaben ergeben nil")
    func localPaths() {
        #expect(web("/Users/foo/repo.git") == nil)
        #expect(web("../repo") == nil)
        #expect(web("file:///Users/foo/repo.git") == nil)
        #expect(web("") == nil)
    }
}

@Suite("TerminalService — Auswahl der Terminal-App")
struct TerminalServiceTests {

    @Test("Erste auflösbare ID gewinnt vor dem Fallback")
    func firstResolvableIdentifierWins() {
        let url = TerminalService.firstAvailable(in: ["a", "b", "c"]) { identifier in
            identifier == "b" ? URL(fileURLWithPath: "/Applications/B.app") : nil
        }
        #expect(url == URL(fileURLWithPath: "/Applications/B.app"))
    }

    @Test("Nicht auflösbare Einträge werden übersprungen")
    func unresolvableIdentifiersAreSkipped() {
        let url = TerminalService.firstAvailable(in: ["a", "b", "c"]) { identifier in
            identifier == "c" ? URL(fileURLWithPath: "/Applications/C.app") : nil
        }
        #expect(url == URL(fileURLWithPath: "/Applications/C.app"))
    }

    @Test("Löst keiner der Einträge auf, ist das Ergebnis nil")
    func noResolvableIdentifierReturnsNil() {
        let url = TerminalService.firstAvailable(in: ["a", "b"]) { _ in nil }
        #expect(url == nil)
    }

    @Test("Terminal.app steht als garantierter Fallback am Ende der Prioritätsliste")
    func terminalAppIsLastFallback() {
        #expect(TerminalService.preferredBundleIdentifiers.last == "com.apple.Terminal")
    }
}

// MARK: - GitService — lokale Statusabfragen (Integration)

@Suite("GitService — lokale Statusabfragen")
struct GitServiceLocalStatusTests {

    let repoURL: URL

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("status-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init", "-b", "main")
        try sh("git", "-C", repoURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "T")
        let f = repoURL.appendingPathComponent("init.txt")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Initial commit")
    }

    @Test("currentBranch liefert 'main'")
    func currentBranchIsMain() async {
        let svc = GitService(repositoryPath: repoURL)
        let branch = await svc.currentBranch()
        #expect(branch == "main")
    }

    @Test("hasUncommittedChanges false nach sauberem Commit")
    func noUncommittedChangesAfterCommit() async {
        let svc = GitService(repositoryPath: repoURL)
        #expect(await svc.hasUncommittedChanges() == false)
    }

    @Test("hasUncommittedChanges true nach Dateiänderung")
    func uncommittedChangesAfterModification() async throws {
        let f = repoURL.appendingPathComponent("modified.txt")
        try "changed".write(to: f, atomically: true, encoding: .utf8)
        let svc = GitService(repositoryPath: repoURL)
        #expect(await svc.hasUncommittedChanges() == true)
    }

    @Test("lastCommitDate ist nicht nil und nahe jetzt")
    func lastCommitDateNearNow() async {
        let svc = GitService(repositoryPath: repoURL)
        let date = await svc.lastCommitDate()
        #expect(date != nil)
        if let d = date {
            #expect(abs(d.timeIntervalSinceNow) < 60)
        }
    }

    @Test("localStatusSnapshot liefert Branch ohne Upstream, sauber")
    func localStatusSnapshotCleanNoUpstream() async {
        let svc = GitService(repositoryPath: repoURL)
        let snapshot = await svc.localStatusSnapshot()
        #expect(snapshot?.currentBranch == "main")
        #expect(snapshot?.hasUpstream == false)
        #expect(snapshot?.hasUncommittedChanges == false)
    }

    @Test("localStatusSnapshot erkennt unkommittierte Änderungen")
    func localStatusSnapshotDirty() async throws {
        let f = repoURL.appendingPathComponent("modified.txt")
        try "changed".write(to: f, atomically: true, encoding: .utf8)
        let svc = GitService(repositoryPath: repoURL)
        let snapshot = await svc.localStatusSnapshot()
        #expect(snapshot?.hasUncommittedChanges == true)
    }
}

// MARK: - GitService — Branch-Checkout (Integration)

@Suite("GitService — Branch-Checkout")
struct GitServiceCheckoutTests {

    let repoURL: URL

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("checkout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init", "-b", "main")
        try sh("git", "-C", repoURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "T")
        let f = repoURL.appendingPathComponent("shared.txt")
        try "main-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Initial commit")
        try sh("git", "-C", repoURL.path, "branch", "feature")
    }

    @Test("Checkout ohne lokale Änderungen wechselt den Branch")
    func checkoutSwitchesBranch() async throws {
        let svc = GitService(repositoryPath: repoURL)
        try await svc.checkoutBranch(name: "feature")
        let branch = await svc.currentBranch()
        #expect(branch == "feature")
    }

    @Test("Checkout ohne force wirft bei kollidierenden unkommittierten Änderungen")
    func checkoutWithoutForceThrowsOnConflict() async throws {
        let f = repoURL.appendingPathComponent("shared.txt")
        // "shared.txt" auf "feature" mit anderem Inhalt committen, damit der Checkout
        // ohne --force wegen der lokal überschriebenen Datei kollidiert.
        try sh("git", "-C", repoURL.path, "checkout", "feature")
        try "feature-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "commit", "-am", "feature change")
        try sh("git", "-C", repoURL.path, "checkout", "main")
        try "local-uncommitted".write(to: f, atomically: true, encoding: .utf8)

        let svc = GitService(repositoryPath: repoURL)
        await #expect(throws: (any Error).self) {
            try await svc.checkoutBranch(name: "feature")
        }
    }

    @Test("Checkout mit force verwirft Änderungen und wechselt")
    func checkoutWithForceDiscardsAndSwitches() async throws {
        let f = repoURL.appendingPathComponent("shared.txt")
        try sh("git", "-C", repoURL.path, "checkout", "feature")
        try "feature-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "commit", "-am", "feature change")
        try sh("git", "-C", repoURL.path, "checkout", "main")
        try "local-uncommitted".write(to: f, atomically: true, encoding: .utf8)

        let svc = GitService(repositoryPath: repoURL)
        try await svc.checkoutBranch(name: "feature", force: true)

        let branch = await svc.currentBranch()
        #expect(branch == "feature")
        let content = try String(contentsOf: f, encoding: .utf8)
        #expect(content == "feature-content")
    }

    @Test("checkoutNewBranch erstellt lokalen Tracking-Branch aus Remote-Ref und wechselt")
    func checkoutNewBranchCreatesLocalTrackingBranch() async throws {
        // "feature" existiert nur noch als Remote-Tracking-Ref — simuliert einen
        // Branch, der nur auf dem Server existiert, nicht lokal.
        try sh("git", "-C", repoURL.path, "update-ref", "refs/remotes/origin/feature", "feature")
        try sh("git", "-C", repoURL.path, "branch", "-D", "feature")

        let svc = GitService(repositoryPath: repoURL)
        try await svc.checkoutNewBranch(localName: "feature", from: "origin/feature")

        let branch = await svc.currentBranch()
        #expect(branch == "feature")
    }
}

// MARK: - GitService — Branch löschen (Integration)

@Suite("GitService — Branch löschen")
struct GitServiceBranchDeleteTests {

    let repoURL: URL

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("branch-delete-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init", "-b", "main")
        try sh("git", "-C", repoURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "T")
        let f = repoURL.appendingPathComponent("shared.txt")
        try "main-content".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Initial commit")
        try sh("git", "-C", repoURL.path, "branch", "feature")
    }

    @Test("deleteLocalBranch löscht einen gemergten Branch ohne force")
    func deleteLocalBranchRemovesMergedBranch() async throws {
        let svc = GitService(repositoryPath: repoURL)
        try await svc.deleteLocalBranch(name: "feature")

        let branches = try await svc.loadBranches()
        #expect(branches.contains { $0.name == "feature" } == false)
    }

    @Test("deleteLocalBranch ohne force wirft bei nicht gemergtem Branch")
    func deleteLocalBranchWithoutForceThrowsWhenUnmerged() async throws {
        try sh("git", "-C", repoURL.path, "checkout", "feature")
        let f = repoURL.appendingPathComponent("feature-only.txt")
        try "feature-only".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Nur auf feature")
        try sh("git", "-C", repoURL.path, "checkout", "main")

        let svc = GitService(repositoryPath: repoURL)
        await #expect(throws: (any Error).self) {
            try await svc.deleteLocalBranch(name: "feature")
        }
    }

    @Test("deleteLocalBranch mit force löscht auch einen nicht gemergten Branch")
    func deleteLocalBranchWithForceRemovesUnmergedBranch() async throws {
        try sh("git", "-C", repoURL.path, "checkout", "feature")
        let f = repoURL.appendingPathComponent("feature-only.txt")
        try "feature-only".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Nur auf feature")
        try sh("git", "-C", repoURL.path, "checkout", "main")

        let svc = GitService(repositoryPath: repoURL)
        try await svc.deleteLocalBranch(name: "feature", force: true)

        let branches = try await svc.loadBranches()
        #expect(branches.contains { $0.name == "feature" } == false)
    }

    @Test("isBranchMerged erkennt einen in HEAD gemergten Branch")
    func isBranchMergedTrueForMergedBranch() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let merged = await svc.isBranchMerged(name: "feature")
        #expect(merged == true)
    }

    @Test("isBranchMerged erkennt einen nicht gemergten Branch, auch mit Schrägstrich im Namen")
    func isBranchMergedFalseForUnmergedBranchWithSlash() async throws {
        try sh("git", "-C", repoURL.path, "checkout", "-b", "release/2026.2.x-develop")
        let f = repoURL.appendingPathComponent("release-only.txt")
        try "release-only".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Nur auf release")
        try sh("git", "-C", repoURL.path, "checkout", "main")

        let svc = GitService(repositoryPath: repoURL)
        let merged = await svc.isBranchMerged(name: "release/2026.2.x-develop")

        #expect(merged == false)
    }
}

// MARK: - RepositoryStatisticsTests

@Suite("RepositoryStatisticsTests")
struct RepositoryStatisticsTests {

    // MARK: parseShortlog

    @Test("parseShortlog: E-Mail wird als Gruppierschlüssel und Anzeigename verwendet")
    func parseShortlogBasic() {
        let output = "     5\tAlice Smith <alice@example.com>\n     3\tBob Jones <bob@example.com>\n"
        let authors = RepositoryStatistics.parseShortlog(output)
        #expect(authors.count == 2)
        // name = E-Mail-Adresse (lowercased), da nach E-Mail gruppiert wird
        #expect(authors[0].name == "alice@example.com")
        #expect(authors[0].email == "alice@example.com")
        #expect(authors[0].commitCount == 5)
        #expect(authors[1].name == "bob@example.com")
        #expect(authors[1].commitCount == 3)
    }

    @Test("parseShortlog: Prozentwerte summieren sich auf 100")
    func parseShortlogPercentageSum() {
        let output = "     7\tA <a@x.com>\n     3\tB <b@x.com>\n"
        let authors = RepositoryStatistics.parseShortlog(output)
        let total = authors.reduce(0.0) { $0 + $1.percentage }
        #expect(abs(total - 100.0) < 0.001)
    }

    @Test("parseShortlog: Leere Eingabe liefert leere Liste")
    func parseShortlogEmpty() {
        #expect(RepositoryStatistics.parseShortlog("").isEmpty)
    }

    @Test("parseShortlog: Autor ohne E-Mail wird akzeptiert")
    func parseShortlogNoEmail() {
        let output = "     2\tAlice Smith\n"
        let authors = RepositoryStatistics.parseShortlog(output)
        #expect(authors.count == 1)
        // Ohne E-Mail wird der lowercased Name als Schlüssel verwendet
        #expect(authors[0].name == "alice smith")
        #expect(authors[0].email == "")
    }

    @Test("parseShortlog: Absteigend nach Commit-Anzahl sortiert")
    func parseShortlogSortOrder() {
        let output = "     1\tC <c@x.com>\n    10\tA <a@x.com>\n     5\tB <b@x.com>\n"
        let authors = RepositoryStatistics.parseShortlog(output)
        #expect(authors[0].commitCount == 10)
        #expect(authors[1].commitCount == 5)
        #expect(authors[2].commitCount == 1)
    }

    // MARK: aggregate – Randfall: leer

    @Test("aggregate: Leeres Repository liefert Null-Statistik")
    func aggregateEmpty() {
        let s = RepositoryStatistics.aggregate(
            timestampLines: "",
            authors: [],
            branchCount: 0,
            tagCount: 0
        )
        #expect(s.totalCommits == 0)
        #expect(s.firstCommit == nil)
        #expect(s.lastCommit == nil)
        #expect(s.weekday.count == 7)
        #expect(s.hourly.count == 24)
    }

    // MARK: aggregate – einzelner Commit

    @Test("aggregate: Einzelner Commit setzt first == last")
    func aggregateSingleCommit() {
        let ts: TimeInterval = 1_000_000_000   // 2001-09-09
        let s = RepositoryStatistics.aggregate(
            timestampLines: "\(Int(ts))",
            authors: [],
            branchCount: 3,
            tagCount: 2
        )
        #expect(s.totalCommits == 1)
        #expect(s.firstCommit == s.lastCommit)
        #expect(s.branchCount == 3)
        #expect(s.tagCount == 2)
        #expect(s.monthly.count == 1)
        #expect(s.weekday.count == 7)
        #expect(s.hourly.count == 24)
        #expect(s.weekday.map(\.count).reduce(0, +) == 1)
        #expect(s.hourly.map(\.count).reduce(0, +) == 1)
    }

    // MARK: aggregate – Monats-Buckets

    @Test("aggregate: Zwei Commits in einem Monat, einer im nächsten")
    func aggregateMonthBucketing() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var c = DateComponents()
        c.year = 2024; c.month = 3; c.day = 15; c.hour = 12
        let d1 = cal.date(from: c)!
        c.day = 16
        let d2 = cal.date(from: c)!
        c.month = 4; c.day = 1
        let d3 = cal.date(from: c)!

        let lines = [d1, d2, d3]
            .map { "\(Int($0.timeIntervalSince1970))" }
            .joined(separator: "\n")

        let s = RepositoryStatistics.aggregate(
            timestampLines: lines,
            authors: [],
            branchCount: 0,
            tagCount: 0
        )
        #expect(s.totalCommits == 3)
        #expect(s.monthly.count == 2)
    }

    // MARK: aggregate – Ø Commits/Woche

    @Test("aggregate: Ø Commits/Woche bei 14 Tagen und 2 Commits ≈ 1,0")
    func aggregateAverageCommitsPerWeek() {
        let ts1: TimeInterval = 0
        let ts2: TimeInterval = 14 * 86400
        let s = RepositoryStatistics.aggregate(
            timestampLines: "\(Int(ts1))\n\(Int(ts2))",
            authors: [],
            branchCount: 0,
            tagCount: 0
        )
        #expect(abs(s.commitsPerWeekAverage - 1.0) < 0.15)
    }

    // MARK: computeBusFactor

    @Test("computeBusFactor: Leere Liste liefert 0")
    func busFactorEmpty() {
        #expect(RepositoryStatistics.computeBusFactor([]) == 0)
    }

    @Test("computeBusFactor: Ein Autor mit 100 % liefert 1")
    func busFactorSingleAuthor() {
        let a = AuthorStat(name: "Alice", email: "a@x.com", commitCount: 10, percentage: 100)
        #expect(RepositoryStatistics.computeBusFactor([a]) == 1)
    }

    @Test("computeBusFactor: Zwei gleichstarke Autoren → Schwelle bei 80 % erfordert beide")
    func busFactorTwoEqual() {
        let a = AuthorStat(name: "A", email: "a@x.com", commitCount: 5, percentage: 50)
        let b = AuthorStat(name: "B", email: "b@x.com", commitCount: 5, percentage: 50)
        // 50 < 80 → nach erstem Autor noch nicht erreicht; 50+50=100 ≥ 80 → 2 Autoren
        #expect(RepositoryStatistics.computeBusFactor([a, b]) == 2)
    }

    @Test("computeBusFactor: Erster Autor überschreitet Schwelle allein")
    func busFactorFirstExceedsThreshold() {
        let a = AuthorStat(name: "A", email: "a@x.com", commitCount: 90, percentage: 90)
        let b = AuthorStat(name: "B", email: "b@x.com", commitCount: 10, percentage: 10)
        #expect(RepositoryStatistics.computeBusFactor([a, b]) == 1)
    }

    @Test("computeBusFactor: Schwelle exakt getroffen zählt")
    func busFactorExactThreshold() {
        // Autor 1: 40 %, Autor 2: 40 % → kumuliert 80 % nach Autor 2 → Bus Factor 2
        let a = AuthorStat(name: "A", email: "a@x.com", commitCount: 4, percentage: 40)
        let b = AuthorStat(name: "B", email: "b@x.com", commitCount: 4, percentage: 40)
        let c = AuthorStat(name: "C", email: "c@x.com", commitCount: 2, percentage: 20)
        #expect(RepositoryStatistics.computeBusFactor([a, b, c]) == 2)
    }

    // MARK: longestDailyStreak

    @Test("longestDailyStreak: Leere Liste liefert 0")
    func streakEmpty() {
        let cal = Calendar(identifier: .gregorian)
        #expect(RepositoryStatistics.longestDailyStreak([], calendar: cal) == 0)
    }

    @Test("longestDailyStreak: Einzelner Tag liefert 1")
    func streakSingleDay() {
        let cal = Calendar(identifier: .gregorian)
        let d = Date(timeIntervalSince1970: 1_000_000_000)
        #expect(RepositoryStatistics.longestDailyStreak([d], calendar: cal) == 1)
    }

    @Test("longestDailyStreak: Drei aufeinanderfolgende Tage liefert 3")
    func streakThreeDays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var c = DateComponents(); c.year = 2024; c.month = 3; c.hour = 12
        c.day = 1; let d1 = cal.date(from: c)!
        c.day = 2; let d2 = cal.date(from: c)!
        c.day = 3; let d3 = cal.date(from: c)!
        #expect(RepositoryStatistics.longestDailyStreak([d1, d2, d3], calendar: cal) == 3)
    }

    @Test("longestDailyStreak: Lücke unterbricht Kette")
    func streakGap() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var c = DateComponents(); c.year = 2024; c.month = 3; c.hour = 12
        c.day = 1; let d1 = cal.date(from: c)!
        c.day = 2; let d2 = cal.date(from: c)!
        c.day = 4; let d4 = cal.date(from: c)!  // Lücke an Tag 3
        c.day = 5; let d5 = cal.date(from: c)!
        // Ketten: [1,2]=2, [4,5]=2 → max 2
        #expect(RepositoryStatistics.longestDailyStreak([d1, d2, d4, d5], calendar: cal) == 2)
    }

    @Test("longestDailyStreak: Mehrere Commits am selben Tag zählen als 1 Aktivitätstag")
    func streakSameDayDedup() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var c = DateComponents(); c.year = 2024; c.month = 3; c.day = 10
        c.hour = 9;  let d1 = cal.date(from: c)!
        c.hour = 14; let d2 = cal.date(from: c)!   // selber Tag wie d1
        c.day = 11; c.hour = 10; let d3 = cal.date(from: c)!
        // Zwei Tage mit je ≥ 1 Commit → Streak 2
        #expect(RepositoryStatistics.longestDailyStreak([d1, d2, d3], calendar: cal) == 2)
    }

    // MARK: aggregate – neue KPIs

    @Test("aggregate: averageDaysBetweenCommits bei bekanntem Abstand")
    func aggregateAvgDaysBetweenCommits() {
        // 3 Commits mit je 5 Tagen Abstand → Ø = 5 Tage
        let ts0: TimeInterval = 0
        let ts1: TimeInterval = 5 * 86400
        let ts2: TimeInterval = 10 * 86400
        let s = RepositoryStatistics.aggregate(
            timestampLines: "\(Int(ts0))\n\(Int(ts1))\n\(Int(ts2))",
            authors: [],
            branchCount: 0,
            tagCount: 0
        )
        #expect(abs(s.averageDaysBetweenCommits - 5.0) < 0.01)
    }

    @Test("aggregate: mostActiveMonth wählt Monat mit den meisten Commits")
    func aggregateMostActiveMonth() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        var c = DateComponents(); c.year = 2024; c.hour = 12
        // Januar: 1 Commit, Februar: 3 Commits
        c.month = 1; c.day = 15; let jan = cal.date(from: c)!
        c.month = 2; c.day = 1;  let feb1 = cal.date(from: c)!
        c.day = 10; let feb2 = cal.date(from: c)!
        c.day = 20; let feb3 = cal.date(from: c)!
        let lines = [jan, feb1, feb2, feb3]
            .map { "\(Int($0.timeIntervalSince1970))" }.joined(separator: "\n")
        let s = RepositoryStatistics.aggregate(
            timestampLines: lines, authors: [], branchCount: 0, tagCount: 0)
        #expect(s.mostActiveMonth?.count == 3)
        // Label muss mit "2024-02" beginnen
        #expect(s.mostActiveMonth?.label == "2024-02")
    }

    @Test("aggregate: Leerfall → busFactor/streak/avgDays == 0, mostActive == nil")
    func aggregateEmptyNewKPIs() {
        let s = RepositoryStatistics.aggregate(
            timestampLines: "", authors: [], branchCount: 0, tagCount: 0)
        #expect(s.busFactor == 0)
        #expect(s.longestStreakDays == 0)
        #expect(s.averageDaysBetweenCommits == 0)
        #expect(s.mostActiveMonth == nil)
        #expect(s.mostActiveWeekday == nil)
    }

    // MARK: parseShortlog — E-Mail-Dedup

    @Test("parseShortlog: gleiche E-Mail in verschiedener Schreibweise wird zusammengefasst")
    func parseShortlogEmailCaseDedup() {
        let output = "     3\tAlice <ALICE@EXAMPLE.COM>\n     2\tAlice <alice@example.com>\n"
        let authors = RepositoryStatistics.parseShortlog(output)
        #expect(authors.count == 1)
        #expect(authors[0].commitCount == 5)
        #expect(authors[0].name == "alice@example.com")
    }

    @Test("parseShortlog: gleiche E-Mail mit verschiedenem Namen wird summiert")
    func parseShortlogSameEmailDifferentName() {
        let output = "     5\tAlice Smith <alice@example.com>\n     3\tAlice <alice@example.com>\n"
        let authors = RepositoryStatistics.parseShortlog(output)
        #expect(authors.count == 1)
        #expect(authors[0].commitCount == 8)
    }
}

// MARK: - StatisticsViewModelTests

@Suite("StatisticsViewModel")
@MainActor
struct StatisticsViewModelTests {

    @Test("Initialzustand: statistics nil, isLoading false, errorMessage nil")
    func initialState() {
        let bm = RepositoryBookmark(name: "Test", path: URL(fileURLWithPath: "/tmp/test"))
        let vm = StatisticsViewModel(repository: bm)
        #expect(vm.statistics == nil)
        #expect(vm.isLoading == false)
        #expect(vm.errorMessage == nil)
    }

    @Test("repository wird korrekt gespeichert")
    func repositoryIsStored() {
        let bm = RepositoryBookmark(name: "MyRepo", path: URL(fileURLWithPath: "/tmp/myrepo"))
        let vm = StatisticsViewModel(repository: bm)
        #expect(vm.repository.name == "MyRepo")
        #expect(vm.repository.path == URL(fileURLWithPath: "/tmp/myrepo"))
    }

    @Test("load mit ungültigem Pfad setzt errorMessage")
    func loadWithInvalidPathSetsError() async {
        let bm = RepositoryBookmark(
            name: "Ghost",
            path: URL(fileURLWithPath: "/tmp/statsvm-ghost-\(UUID().uuidString)")
        )
        let vm = StatisticsViewModel(repository: bm)
        await vm.load()
        #expect(vm.isLoading == false)
        #expect(vm.errorMessage != nil)
    }
}

// MARK: - Detailstatistik (Records, Zeitraum, Heatmaps)

@Suite("CommitDetailStatistics")
struct CommitDetailStatisticsTests {

    // 2026-12-04 (Freitag) 23:30:00 UTC = 1796427000
    private let fridayUTC2330 = "1796427000"

    @Test("parseCommitRecords: Offset +0100 verschiebt auf Samstag 00 Uhr")
    func parseOffsetPositive() {
        let line = "\(fridayUTC2330)\t2026-12-05 00:30:00 +0100\tA@X.com\tAnna"
        let r = RepositoryStatistics.parseCommitRecords(line)
        #expect(r.count == 1)
        #expect(r[0].authorKey == "a@x.com")
        #expect(r[0].weekday == 6)
        #expect(r[0].hour == 0)
    }

    @Test("parseCommitRecords: Offset -0800 bleibt am Freitag 15 Uhr")
    func parseOffsetNegative() {
        let line = "\(fridayUTC2330)\t2026-12-04 15:30:00 -0800\ta@x.com\tAnna"
        let r = RepositoryStatistics.parseCommitRecords(line)
        #expect(r[0].weekday == 5)
        #expect(r[0].hour == 15)
    }

    @Test("parseCommitRecords: Kaputte Zeilen werden übersprungen")
    func parseBrokenLines() {
        let out = "kaputt\n\n\(fridayUTC2330)\t2026-12-04 23:30:00 +0000\tb@x.com\tBob"
        #expect(RepositoryStatistics.parseCommitRecords(out).count == 1)
    }

    @Test("utcOffsetSeconds: +0530, -0800, ungültig")
    func offsetParsing() {
        #expect(RepositoryStatistics.utcOffsetSeconds(fromAuthorDate: "2026-01-01 10:00:00 +0530") == 19800)
        #expect(RepositoryStatistics.utcOffsetSeconds(fromAuthorDate: "2026-01-01 10:00:00 -0800") == -28800)
        #expect(RepositoryStatistics.utcOffsetSeconds(fromAuthorDate: "unsinn") == 0)
    }

    private func rec(_ key: String, weekday: Int, hour: Int, ts: TimeInterval = 0) -> CommitRecord {
        CommitRecord(date: Date(timeIntervalSince1970: ts), authorKey: key, weekday: weekday, hour: hour)
    }

    @Test("StatisticsPeriod.range: Presets und custom")
    func periodRange() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = Date(timeIntervalSince1970: 1796427000)
        #expect(StatisticsPeriod.all.range(now: now, calendar: cal, customFrom: now, customTo: now) == nil)
        let r30 = StatisticsPeriod.last30Days.range(now: now, calendar: cal, customFrom: now, customTo: now)
        #expect(r30?.upperBound == now)
        #expect(r30?.lowerBound == now.addingTimeInterval(-30 * 86400))
        let year = StatisticsPeriod.thisYear.range(now: now, calendar: cal, customFrom: now, customTo: now)
        #expect(year?.lowerBound == Date(timeIntervalSince1970: 1767225600)) // 2026-01-01
        let day = Date(timeIntervalSince1970: 1796427000)
        let custom = StatisticsPeriod.custom.range(now: now, calendar: cal, customFrom: day, customTo: day)
        #expect(custom?.contains(day) == true)
        #expect(custom?.contains(day.addingTimeInterval(86400)) == false)
    }

    @Test("filter + authors: Prozente beziehen sich auf den Zeitraum")
    func filterAndAuthors() {
        let records = [
            rec("a", weekday: 1, hour: 9, ts: 100),
            rec("a", weekday: 1, hour: 9, ts: 200),
            rec("b", weekday: 2, hour: 10, ts: 300)
        ]
        let range = Date(timeIntervalSince1970: 250)...Date(timeIntervalSince1970: 400)
        let filtered = RepositoryStatistics.filter(records, to: range)
        #expect(filtered.count == 1)
        let authors = RepositoryStatistics.authors(from: filtered)
        #expect(authors.count == 1)
        #expect(authors[0].percentage == 100)
        #expect(RepositoryStatistics.filter(records, to: nil).count == 3)
        #expect(RepositoryStatistics.authors(from: []).isEmpty)
    }

    @Test("aggregate(records:): Wochentag und Stunde stammen aus den Records")
    func aggregateFromRecords() {
        let records = [rec("a", weekday: 3, hour: 14, ts: 100), rec("a", weekday: 3, hour: 14, ts: 200)]
        let s = RepositoryStatistics.aggregate(
            records: records, authors: RepositoryStatistics.authors(from: records),
            branchCount: 1, tagCount: 0
        )
        #expect(s.totalCommits == 2)
        #expect(s.weekday[2].count == 2)
        #expect(s.hourly[14].count == 2)
    }

    @Test("authorHeatmap: 7×24 Zellen, Zählung für gewählten Autor")
    func authorHeatmapCounts() {
        let records = [
            rec("a", weekday: 1, hour: 9), rec("a", weekday: 1, hour: 9),
            rec("a", weekday: 7, hour: 23), rec("b", weekday: 1, hour: 9)
        ]
        let h = RepositoryStatistics.authorHeatmap(records, authorKey: "a")
        #expect(h.cells.count == 168)
        #expect(h.cells.first { $0.row == "Mo" && $0.column == 9 }?.count == 2)
        #expect(h.cells.first { $0.row == "So" && $0.column == 23 }?.count == 1)
        #expect(h.maxCount == 2)
        #expect(h.columnTotals.count == 24)
        #expect(h.columnTotals[9] == 2)
        #expect(h.columnTotals[23] == 1)
    }

    @Test("hourHeatmap: nur Commits der Stunde, Autoren absteigend")
    func hourHeatmapCounts() {
        let records = [
            rec("a", weekday: 2, hour: 10), rec("b", weekday: 2, hour: 10), rec("b", weekday: 5, hour: 10),
            rec("a", weekday: 2, hour: 11)
        ]
        let h = RepositoryStatistics.hourHeatmap(records, hour: 10)
        #expect(h.rows == ["b", "a"])
        #expect(h.cells.first { $0.row == "b" && $0.column == 4 }?.count == 1)
        #expect(h.cells.reduce(0) { $0 + $1.count } == 3)
    }

    @Test("weekdayHeatmap: Zeilenlimit meldet ausgelassene Autoren")
    func weekdayHeatmapLimit() {
        let records = (0..<5).map { rec("u\($0)", weekday: 4, hour: $0) }
        let h = RepositoryStatistics.weekdayHeatmap(records, weekday: 4, maxRows: 3)
        #expect(h.rows.count == 3)
        #expect(h.omittedRows == 2)
        // Spaltensummen enthalten auch die nicht dargestellten Autoren
        #expect(h.columnTotals.count == 24)
        #expect(h.columnTotals.reduce(0, +) == 5)
        #expect(RepositoryStatistics.weekdayHeatmap(records, weekday: 1).cells.isEmpty)
    }

    @Test("ViewModel: Zeitraumwechsel aktualisiert Statistik und Autor-Fallback")
    @MainActor
    func viewModelPeriodChange() async {
        let bm = RepositoryBookmark(name: "T", path: URL(fileURLWithPath: "/tmp/t"))
        let vm = StatisticsViewModel(repository: bm)
        let now = Date()
        let old = now.addingTimeInterval(-400 * 86400)
        await vm.apply(records: [
            rec("alt", weekday: 1, hour: 8, ts: old.timeIntervalSince1970),
            rec("alt", weekday: 1, hour: 8, ts: old.timeIntervalSince1970),
            rec("neu", weekday: 2, hour: 9, ts: now.addingTimeInterval(-86400).timeIntervalSince1970)
        ])
        #expect(vm.statistics?.totalCommits == 3)
        #expect(vm.selectedAuthorKey == "alt")

        vm.period = .last12Months
        await vm.settle()
        #expect(vm.statistics?.totalCommits == 1)
        #expect(vm.selectedAuthorKey == "neu")
        #expect(vm.hasCommits)
    }
}

// MARK: - AppModel — Erweitert

@Suite("AppModel — Erweitert")
@MainActor
struct AppModelExtendedTests {

    func makeModel() -> AppModel {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("appmodel-ext-\(UUID().uuidString).json")
        return AppModel(store: BookmarkStore(fileURL: url))
    }

    @Test("newCommitStatus und repoStatus starten leer")
    func initialStatusMapsEmpty() {
        let model = makeModel()
        #expect(model.newCommitStatus.isEmpty)
        #expect(model.repoStatus.isEmpty)
    }

    @Test("markRepositorySeen initialisiert newCommitStatus-Eintrag ohne Fehler")
    func markRepositorySeenInitializesEntry() async {
        let model = makeModel()
        let id = UUID()
        await model.markRepositorySeen(id)
        let status = model.newCommitStatus[id]
        #expect(status != nil)
        #expect(status?.hasLocalChanges == false)
    }

    @Test("closeRepository lässt newCommitStatus unangetastet")
    func closeRepositoryKeepsNewCommitStatus() async {
        let model = makeModel()
        let id = UUID()
        await model.markRepositorySeen(id)
        model.openedRepository = RepositoryBookmark(name: "R", path: URL(fileURLWithPath: "/tmp/r"))
        model.closeRepository()
        #expect(model.openedRepository == nil)
        #expect(model.newCommitStatus[id] != nil)
    }
}

// MARK: - GitService — lokale Statusabfragen (Erweiterung)

extension GitServiceLocalStatusTests {

    @Test("blame liefert Zeilen für bekannte Datei und Commit")
    func blameReturnsLinesForKnownFile() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let commits = try await svc.loadCommits()
        guard let first = commits.first else { Issue.record("Kein Commit"); return }
        let lines = try await svc.blame(path: "init.txt", sha: first.sha)
        #expect(!lines.isEmpty)
        #expect(lines[0].content == "x")
    }

    @Test("localRefSignature liefert nicht-leere Map nach Commit")
    func localRefSignatureIsNotEmpty() async {
        let svc = GitService(repositoryPath: repoURL)
        let sig = await svc.localRefSignature()
        #expect(!sig.isEmpty)
        #expect(sig.keys.contains(where: { $0.hasPrefix("refs/heads/") }))
    }

}

// MARK: - GitService — aheadBehind (Erweiterung)

extension GitServiceAheadBehindTests {

    @Test("remoteName liefert 'origin' für geklontes Repo")
    func remoteNameIsOriginForClonedRepo() async throws {
        let svc = GitService(repositoryPath: localURL)
        let name = try await svc.remoteName()
        #expect(name == "origin")
    }

    @Test("hasRemote ist true für Repo mit konfiguriertem Remote")
    func hasRemoteIsTrueForClonedRepo() async {
        let svc = GitService(repositoryPath: localURL)
        let result = await svc.hasRemote()
        #expect(result)
    }
}

// MARK: - AppModel — Monitoring (Integration)

@Suite("AppModel — Monitoring")
@MainActor
struct AppModelMonitoringTests {

    func makeModel(settings: AppSettings = .shared) -> AppModel {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("appmodel-mon-\(UUID().uuidString).json")
        return AppModel(store: BookmarkStore(fileURL: url), settings: settings)
    }

    @Test("startMonitoring erstellt Services und Task für Repos mit .git-Verzeichnis")
    func startMonitoringWithValidGitRepo() async throws {
        let repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("model-monitor-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init", "-b", "main")
        try sh("git", "-C", repoURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "T")
        let f = repoURL.appendingPathComponent("f.txt")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "init")
        defer { try? FileManager.default.removeItem(at: repoURL) }

        // Isolierte Settings-Suite statt der echten Defaults, in der Auto-Refresh
        // explizit aktiviert wird, damit startMonitoring über den ersten Guard kommt.
        let suiteName = "Git-Client.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AppSettings(defaults: defaults)
        settings.setAutoRefreshEnabled(true)

        let model = makeModel(settings: settings)
        // addRepository → persist() → restartMonitoring() → startMonitoring()
        // Mit vorhandenem .git-Verzeichnis wird die Ausführung über guard !repos.isEmpty fortgesetzt.
        model.addRepository(name: "TestRepo", path: repoURL)

        #expect(model.bookmarkNodes.count == 1)
        let bookmark = try #require(model.bookmarkNodes.allRepositories().first)

        // Polling statt festem Sleep (Timeout 5 s) — der Async-Task in startMonitoring
        // (localRefSignature + refreshLocalStatus) läuft unstrukturiert im Hintergrund.
        for _ in 0..<100 {
            if model.repoStatus[bookmark.id] != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(model.repoStatus[bookmark.id]?.pathExists == true)
    }

    @Test("refreshLocalStatus toleriert überlappende Aufrufe für dasselbe Repo ohne Absturz oder Datenriss")
    func refreshLocalStatusHandlesConcurrentCallsForSameRepo() async throws {
        // Beweist nicht direkt, dass die Re-Entrancy-Sperre im Einzelfall greift (dafür
        // bräuchte es Instrumentierung des GitService-Aufrufs) — aber genau dieses
        // Szenario (mehrere gleichzeitige refreshLocalStatus-Aufrufe für dasselbe Repo,
        // ausgelöst durch FSEvent-Bursts) hat vor dem Fix reale index.lock-Kollisionen
        // erzeugt. Hier wird geprüft, dass das Ergebnis danach trotzdem vollständig und
        // korrekt ist.
        let repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("model-concurrent-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init", "-b", "main")
        try sh("git", "-C", repoURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "T")
        let f = repoURL.appendingPathComponent("f.txt")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "init")
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let model = makeModel()
        let repoID = UUID()
        let service = GitService(repositoryPath: repoURL)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<5 {
                group.addTask { await model.refreshLocalStatus(repoID: repoID, service: service) }
            }
        }

        #expect(model.repoStatus[repoID]?.currentBranch == "main")
        #expect(model.repoStatus[repoID]?.pathExists == true)
        #expect(model.repoStatus[repoID]?.hasUncommittedChanges == false)
    }

    @Test("refreshLocalStatus überspringt das Update, während im geöffneten Repository eine schreibende Operation läuft")
    func refreshLocalStatusSkipsWhileWriteOperationInFlightForOpenedRepo() async throws {
        // Reproduziert die reale Kollision: ein großer Hard-Reset/Checkout hält
        // .git/index.lock über seine gesamte Laufzeit, FSEvent-Bursts während dieser
        // Zeit dürfen refreshLocalStatus deshalb nicht erneut anstoßen (siehe
        // RepositoryViewModel.isPerformingGitWriteOperation).
        let repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("model-writeguard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init", "-b", "main")
        try sh("git", "-C", repoURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "T")
        let f = repoURL.appendingPathComponent("f.txt")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "init")
        defer { try? FileManager.default.removeItem(at: repoURL) }

        let model = makeModel()
        let bookmark = RepositoryBookmark(name: "Repo", path: repoURL)
        model.openedRepository = bookmark
        let vm = RepositoryViewModel(repository: bookmark)
        model.repositoryViewModel = vm
        let service = GitService(repositoryPath: repoURL)

        vm.isPulling = true
        await model.refreshLocalStatus(repoID: bookmark.id, service: service)
        #expect(model.repoStatus[bookmark.id] == nil)

        vm.isPulling = false
        await model.refreshLocalStatus(repoID: bookmark.id, service: service)
        #expect(model.repoStatus[bookmark.id]?.currentBranch == "main")
    }

    @Test("pollRemotes erkennt keine Neuigkeiten, wenn der Server unverändert ist")
    func pollRemotesNoNewsWhenServerUnchanged() async throws {
        let base = FileManager.default.temporaryDirectory
        let bareURL = base.appendingPathComponent("bare-\(UUID().uuidString).git", isDirectory: true)
        try sh("git", "init", "--bare", bareURL.path)
        let localURL = base.appendingPathComponent("local-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: bareURL)
            try? FileManager.default.removeItem(at: localURL)
        }

        let suiteName = "Git-Client.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AppSettings(defaults: defaults)

        let model = makeModel(settings: settings)
        try await model.cloneRepository(remoteURL: bareURL.path, to: localURL, name: "Test", username: nil, password: nil)

        try sh("git", "-C", localURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", localURL.path, "config", "user.name", "T")
        let f = localURL.appendingPathComponent("init.txt")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", localURL.path, "add", ".")
        try sh("git", "-C", localURL.path, "commit", "-m", "Init")
        try sh("git", "-C", localURL.path, "push", "-u", "origin", "HEAD")

        let bookmark = try #require(model.bookmarkNodes.allRepositories().first)

        await model.pollRemotes(repos: [bookmark])

        #expect((model.newCommitStatus[bookmark.id]?.remoteAheadBranches ?? 0) == 0)
    }

    @Test("pollRemotes erkennt Server-Neuigkeiten über ls-remote und holt sie automatisch nach")
    func pollRemotesFetchesWhenServerHasNews() async throws {
        let base = FileManager.default.temporaryDirectory
        let bareURL = base.appendingPathComponent("bare-\(UUID().uuidString).git", isDirectory: true)
        try sh("git", "init", "--bare", bareURL.path)
        let localURL = base.appendingPathComponent("local-\(UUID().uuidString)", isDirectory: true)
        let otherURL = base.appendingPathComponent("other-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: bareURL)
            try? FileManager.default.removeItem(at: localURL)
            try? FileManager.default.removeItem(at: otherURL)
        }

        let suiteName = "Git-Client.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = AppSettings(defaults: defaults)

        let model = makeModel(settings: settings)
        try await model.cloneRepository(remoteURL: bareURL.path, to: localURL, name: "Test", username: nil, password: nil)

        try sh("git", "-C", localURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", localURL.path, "config", "user.name", "T")
        let f = localURL.appendingPathComponent("init.txt")
        try "x".write(to: f, atomically: true, encoding: .utf8)
        try sh("git", "-C", localURL.path, "add", ".")
        try sh("git", "-C", localURL.path, "commit", "-m", "Init")
        try sh("git", "-C", localURL.path, "push", "-u", "origin", "HEAD")

        // Zweiter, unabhängiger Klon simuliert einen fremden Push, von dem "localURL"
        // noch nichts weiß (kein Fetch dazwischen).
        try sh("git", "clone", bareURL.path, otherURL.path)
        try sh("git", "-C", otherURL.path, "config", "user.email", "o@o.com")
        try sh("git", "-C", otherURL.path, "config", "user.name", "O")
        let g = otherURL.appendingPathComponent("other.txt")
        try "y".write(to: g, atomically: true, encoding: .utf8)
        try sh("git", "-C", otherURL.path, "add", ".")
        try sh("git", "-C", otherURL.path, "commit", "-m", "Externer Commit")
        try sh("git", "-C", otherURL.path, "push")

        let bookmark = try #require(model.bookmarkNodes.allRepositories().first)

        await model.pollRemotes(repos: [bookmark])

        #expect((model.newCommitStatus[bookmark.id]?.remoteAheadBranches ?? 0) == 1)
        // Da Neuigkeiten erkannt wurden, holt pollRemotes automatisch den echten Fetch
        // nach — die lokalen Ahead/Behind-Zahlen sind danach aktuell.
        #expect(model.repoStatus[bookmark.id]?.behindCount == 1)

        // Dock-Badge/Menu-Bar-Extra: das Repo zählt als „mit Neuigkeiten" …
        #expect(model.newsRepositoryCount == 1)
        #expect(model.repositoriesWithNews.map(\.id) == [bookmark.id])
        // … und fällt nach „gesehen" wieder aus dem Zähler.
        await model.markRepositorySeen(bookmark.id)
        #expect(model.newsRepositoryCount == 0)
        #expect(model.repositoriesWithNews.isEmpty)
    }

    @Test("pollRemotes prüft auch hinzugefügte Repos ohne gespeicherte remoteURL über den lokalen Remote")
    func pollRemotesFetchesForAddedRepositoryWithoutStoredURL() async throws {
        let base = FileManager.default.temporaryDirectory
        let bareURL = base.appendingPathComponent("bare-\(UUID().uuidString).git", isDirectory: true)
        try sh("git", "init", "--bare", bareURL.path)
        let localURL = base.appendingPathComponent("local-\(UUID().uuidString)", isDirectory: true)
        let otherURL = base.appendingPathComponent("other-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: bareURL)
            try? FileManager.default.removeItem(at: localURL)
            try? FileManager.default.removeItem(at: otherURL)
        }

        // Lokaler Klon per git direkt (nicht über cloneRepository) und anschließend
        // wie über "Repository hinzufügen" eingebunden → Bookmark ohne remoteURL.
        try sh("git", "clone", bareURL.path, localURL.path)
        try sh("git", "-C", localURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", localURL.path, "config", "user.name", "T")
        try "x".write(to: localURL.appendingPathComponent("init.txt"), atomically: true, encoding: .utf8)
        try sh("git", "-C", localURL.path, "add", ".")
        try sh("git", "-C", localURL.path, "commit", "-m", "Init")
        try sh("git", "-C", localURL.path, "push", "-u", "origin", "HEAD")

        // Fremder Push, von dem localURL noch nichts weiß.
        try sh("git", "clone", bareURL.path, otherURL.path)
        try sh("git", "-C", otherURL.path, "config", "user.email", "o@o.com")
        try sh("git", "-C", otherURL.path, "config", "user.name", "O")
        try "y".write(to: otherURL.appendingPathComponent("other.txt"), atomically: true, encoding: .utf8)
        try sh("git", "-C", otherURL.path, "add", ".")
        try sh("git", "-C", otherURL.path, "commit", "-m", "Externer Commit")
        try sh("git", "-C", otherURL.path, "push")

        let suiteName = "Git-Client.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel(settings: AppSettings(defaults: defaults))
        model.addRepository(name: "Test", path: localURL)

        let bookmark = try #require(model.bookmarkNodes.allRepositories().first)
        #expect(bookmark.remoteURL == nil)

        await model.pollRemotes(repos: [bookmark])

        #expect((model.newCommitStatus[bookmark.id]?.remoteAheadBranches ?? 0) == 1)
        #expect(model.repoStatus[bookmark.id]?.behindCount == 1)
    }

    @Test("pollRemotes überspringt Repos ganz ohne Remote ohne Fehler")
    func pollRemotesSkipsRepositoryWithoutRemote() async throws {
        let localURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("local-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: localURL) }
        try sh("git", "init", localURL.path)

        let suiteName = "Git-Client.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel(settings: AppSettings(defaults: defaults))
        model.addRepository(name: "Test", path: localURL)

        let bookmark = try #require(model.bookmarkNodes.allRepositories().first)

        await model.pollRemotes(repos: [bookmark])

        #expect((model.newCommitStatus[bookmark.id]?.remoteAheadBranches ?? 0) == 0)
    }
}

// MARK: - GitService — Statistik-Abfragen

@Suite("GitService — Statistik-Abfragen")
@MainActor
struct GitServiceStatisticsTests {
    let repoURL: URL

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("git-stats-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init")
        try sh("git", "-C", repoURL.path, "config", "user.email", "stats@example.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "Stats Tester")
        let readme = repoURL.appendingPathComponent("README.md")
        try "# Stats\n".write(to: readme, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Initial stats commit")
    }

    @Test("commitTimestamps liefert gültige Unix-Timestamps")
    func commitTimestampsValid() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let output = try await svc.commitTimestamps()
        let lines = output.components(separatedBy: "\n").filter { !$0.isEmpty }
        #expect(!lines.isEmpty)
        let ts = TimeInterval(lines[0].trimmingCharacters(in: .whitespaces))
        #expect(ts != nil)
        #expect((ts ?? 0) > 0)
    }

    @Test("authorCommitCounts liefert mindestens einen Autor")
    func authorCommitCountsNotEmpty() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let authors = try await svc.authorCommitCounts()
        #expect(!authors.isEmpty)
        #expect(authors[0].commitCount >= 1)
    }

    @Test("authorCommitCounts: E-Mail wird als Gruppierschlüssel verwendet")
    func authorCommitCountsGroupedByEmail() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let authors = try await svc.authorCommitCounts()
        let found = authors.first { $0.name == "stats@example.com" }
        #expect(found != nil)
    }
}

// MARK: - RepositoryViewModel — Abdeckungs-Ergänzungen (Blame, Suche, loadMore-Suche)

@Suite("RepositoryViewModel — Abdeckung")
@MainActor
struct RepositoryViewModelCoverageTests {

    let repoURL: URL
    let bookmark: RepositoryBookmark

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vm-cov-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init")
        try sh("git", "-C", repoURL.path, "config", "user.email", "cov@test.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "CovTester")
        let file = repoURL.appendingPathComponent("readme.txt")
        // Drei Commits mit je einer weiteren Zeile — Blame-Datei wächst mit jedem Commit
        try "Erste Zeile\n".write(to: file, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Alpha-Commit")
        try "Erste Zeile\nZweite Zeile\n".write(to: file, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Beta-Commit")
        try "Erste Zeile\nZweite Zeile\nDritte Zeile\n".write(to: file, atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Gamma-Commit")
        bookmark = RepositoryBookmark(name: "CovRepo", path: repoURL)
    }

    // MARK: requestBlame / loadBlame

    @Test("requestBlame öffnet Blame-Sheet und loadBlame befüllt blameLines")
    func requestBlameSetsSheetAndLoadsLines() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()
        guard let commit = vm.commits.first else { Issue.record("Kein Commit geladen"); return }

        vm.selectedCommitID = commit.sha
        vm.requestBlame(path: "readme.txt")

        // Synchrone Effekte prüfen (deterministisch)
        #expect(vm.showBlameSheet)
        #expect(vm.blameFilePath == "readme.txt")

        // Polling bis loadBlame-Task fertig ist (Timeout 5 s).
        // Bewusst NICHT "where vm.isBlameLoading": der unstrukturierte loadBlame-Task
        // läuft erst beim nächsten Suspension-Punkt an, isBlameLoading kann beim
        // allerersten Check hier also noch false sein, obwohl der Task noch gar nicht
        // gestartet ist — dann würde die where-Klausel jede Iteration überspringen,
        // nie ein await auslösen und die Assertions liefen vor dem Task-Start.
        for _ in 0..<100 {
            if !vm.isBlameLoading && !vm.blameLines.isEmpty { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(!vm.isBlameLoading)
        #expect(!vm.blameLines.isEmpty)
    }

    // MARK: loadMore bei aktiver Suche → performSearch(reset: false) deterministisch

    @Test("loadMore bei aktiver Suche trifft isSearchActive-Ast und füllt searchResults")
    func loadMoreWithActiveSearchRunsSearch() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()

        // isSearchActive=true setzen; searchCanLoadMore=true, isSearching=false
        var criteria = CommitSearchCriteria()
        criteria.message = "Commit"   // trifft alle drei Commits
        vm.updateSearch(criteria)
        // loadMore() sofort aufrufen (vor dem Debounce) → trifft isSearchActive-Ast;
        // await ist deterministisch: kehrt zurück wenn performSearch(reset:false) vollständig ist
        await vm.loadMore()
        #expect(!vm.isSearching)
        #expect(!vm.searchResults.isEmpty)
        #expect(!vm.searchGraphRows.isEmpty)
    }

    // MARK: selectedCommit bei aktiver Suche (isSearchActive-Ast)

    @Test("selectedCommit liefert Commit aus searchResults bei aktiver Suche")
    func selectedCommitFromSearchResults() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()

        var criteria = CommitSearchCriteria()
        criteria.message = "Beta"
        vm.updateSearch(criteria)
        // loadMore() füllt searchResults deterministisch (kein Timing-Problem)
        await vm.loadMore()

        guard let found = vm.searchResults.first else { Issue.record("Keine Suchergebnisse"); return }
        vm.selectedCommitID = found.sha
        // isSearchActive=true → selectedCommit sucht zuerst in searchResults
        #expect(vm.selectedCommit?.sha == found.sha)
    }

    // MARK: performSearch(reset: true) via updateSearch-Debounce

    @Test("updateSearch löst nach Debounce performSearch(reset:true) aus")
    func updateSearchTriggersDebouncedSearch() async throws {
        let vm = RepositoryViewModel(repository: bookmark)
        await vm.load()

        var criteria = CommitSearchCriteria()
        criteria.message = "Alpha"
        vm.updateSearch(criteria)
        // 300 ms Debounce + großzügiger Puffer; isSearching wird nicht geprüft
        // (zeitkritisch), aber der performSearch(reset:true)-Pfad wird abgedeckt
        try await Task.sleep(for: .milliseconds(1500))
        #expect(vm.isSearchActive)
    }
}

// MARK: - Kaputte Refs

@Suite("Kaputte Refs (Leerzeichen im Ref-Namen)")
@MainActor
struct BrokenRefTests {
    let repoURL: URL

    init() throws {
        repoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("broken-ref-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
        try sh("git", "-C", repoURL.path, "init", "-b", "main")
        try sh("git", "-C", repoURL.path, "config", "user.email", "test@example.com")
        try sh("git", "-C", repoURL.path, "config", "user.name", "Tester")
        try "a".write(to: repoURL.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try sh("git", "-C", repoURL.path, "add", ".")
        try sh("git", "-C", repoURL.path, "commit", "-m", "Initial commit")
        // Simuliert eine von Finder/Sync-Tool angelegte Duplikat-Datei „main 2".
        let heads = repoURL.appendingPathComponent(".git/refs/heads")
        try FileManager.default.copyItem(
            at: heads.appendingPathComponent("main"),
            to: heads.appendingPathComponent("main 2")
        )
    }

    @Test("parseBrokenRefs extrahiert Ref-Namen aus den Git-Warnungen")
    func parseBrokenRefs() {
        let stderr = """
        warning: ignoring ref with broken name refs/heads/develop 2
        warning: something else
        warning: ignoring ref with broken name refs/tags/v1 copy
        """
        #expect(GitService.parseBrokenRefs(stderr: stderr)
                == ["refs/heads/develop 2", "refs/tags/v1 copy"])
        #expect(GitService.parseBrokenRefs(stderr: "").isEmpty)
    }

    @Test("loadCommits funktioniert trotz kaputtem Ref")
    func loadCommitsToleratesBrokenRef() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let commits = try await svc.loadCommits()
        #expect(commits.count == 1)
        #expect(commits.first?.subject == "Initial commit")
    }

    @Test("Commit-Statistiken funktionieren trotz kaputtem Ref")
    func statisticsToleratesBrokenRef() async throws {
        let svc = GitService(repositoryPath: repoURL)
        let authors = try await svc.authorCommitCounts()
        #expect(authors.count == 1)
        let timestamps = try await svc.commitTimestamps()
        #expect(!timestamps.isEmpty)
    }

    @Test("brokenRefs meldet den kaputten Ref")
    func brokenRefsReportsRef() async {
        let svc = GitService(repositoryPath: repoURL)
        #expect(await svc.brokenRefs() == ["refs/heads/main 2"])
    }

    @Test("RepositoryViewModel lädt trotz kaputtem Ref ohne Fehler und zeigt ihn an")
    func viewModelLoadsAndExposesBrokenRef() async {
        let vm = RepositoryViewModel(repository: RepositoryBookmark(name: "T", path: repoURL))
        await vm.load()
        #expect(vm.errorMessage == nil)
        #expect(vm.commits.count == 1)
        #expect(vm.brokenRefs == ["refs/heads/main 2"])
    }
}

// MARK: - Favoriten / angepinnte Repositories

@Suite("Favoriten")
@MainActor
struct PinnedRepositoriesTests {

    private func makeRepo(_ name: String, pinned: Bool = false) -> RepositoryBookmark {
        RepositoryBookmark(name: name, path: URL(fileURLWithPath: "/tmp/\(name)"), isPinned: pinned)
    }

    @Test("Altes JSON ohne isPinned wird geladen, isPinned ist false")
    func decodesLegacyJSON() throws {
        let id = UUID()
        let json = """
        [{"repository":{"_0":{"id":"\(id.uuidString)","name":"Alt","path":"file:///tmp/alt"}}}]
        """
        let nodes = try JSONDecoder().decode([BookmarkNode].self, from: Data(json.utf8))
        #expect(nodes.allRepositories().first?.isPinned == false)
        #expect(nodes.allRepositories().first?.name == "Alt")
    }

    @Test("isPinned übersteht Encode/Decode über den BookmarkStore")
    func pinnedRoundtripThroughStore() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pinned-\(UUID().uuidString).json")
        let store = BookmarkStore(fileURL: url)
        store.save([.repository(makeRepo("A", pinned: true)), .repository(makeRepo("B"))])
        let loaded = store.load().allRepositories()
        #expect(loaded.map(\.isPinned) == [true, false])
    }

    @Test("setPinned wirkt auf Root-Ebene und in verschachtelten Ordnern")
    func setPinnedRootAndNested() {
        let nested = makeRepo("Nested")
        let root = makeRepo("Root")
        let inner = BookmarkFolder(name: "Inner", children: [.repository(nested)])
        let outer = BookmarkFolder(name: "Outer", children: [.folder(inner)])
        var tree: [BookmarkNode] = [.folder(outer), .repository(root)]

        tree.setPinned(id: nested.id, true)
        tree.setPinned(id: root.id, true)
        #expect(tree.allRepositories().allSatisfy { $0.isPinned })

        tree.setPinned(id: nested.id, false)
        #expect(tree.pinnedRepositories().map(\.name) == ["Root"])
    }

    @Test("setPinned mit unbekannter ID ändert nichts")
    func setPinnedUnknownID() {
        var tree: [BookmarkNode] = [.repository(makeRepo("A"))]
        tree.setPinned(id: UUID(), true)
        #expect(tree.pinnedRepositories().isEmpty)
    }

    @Test("pinnedRepositories filtert und sortiert alphabetisch über Ordner hinweg")
    func pinnedRepositoriesSorted() {
        let folder = BookmarkFolder(name: "F", children: [
            .repository(makeRepo("Zeta", pinned: true)),
            .repository(makeRepo("Nope"))
        ])
        let tree: [BookmarkNode] = [
            .repository(makeRepo("beta", pinned: true)),
            .folder(folder),
            .repository(makeRepo("Alpha", pinned: true))
        ]
        #expect(tree.pinnedRepositories().map(\.name) == ["Alpha", "beta", "Zeta"])
    }

    @Test("AppModel.setPinned persistiert")
    func appModelPersistsPin() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("appmodel-pin-\(UUID().uuidString).json")
        let model = AppModel(store: BookmarkStore(fileURL: url))
        model.addRepository(name: "Repo", path: URL(fileURLWithPath: "/tmp/r"))
        guard let id = model.bookmarkNodes.allRepositories().first?.id else {
            Issue.record("Repository fehlt")
            return
        }
        model.setPinned(id: id, true)
        let reloaded = AppModel(store: BookmarkStore(fileURL: url))
        #expect(reloaded.bookmarkNodes.pinnedRepositories().map(\.name) == ["Repo"])
    }

    @Test("Befehlspalette: angepinnte Repos stehen zuerst, auch vor dem Limit")
    func palettePinnedFirst() {
        let repos = [makeRepo("a1"), makeRepo("a2"), makeRepo("a3"), makeRepo("a4", pinned: true)]

        let all = CommandPaletteResult.search(
            query: "", repositories: repos, branches: [], tags: [], commits: []
        )
        #expect(all.map(\.title) == ["a4", "a1", "a2", "a3"])

        let limited = CommandPaletteResult.search(
            query: "a", repositories: repos, branches: [], tags: [], commits: [],
            limitPerCategory: 2
        )
        #expect(limited.map(\.title) == ["a4", "a1"])
    }
}

// MARK: - Datei-Historie

@Suite("FileHistoryParser")
struct FileHistoryParserTests {

    private let fields = "\u{1f}h\u{1f}\u{1f}Autor\u{1f}a@b.c\u{1f}2026-01-01T10:00:00+01:00\u{1f}\u{1f}Betreff\u{1f}\u{1e}"

    private func record(_ sha: String, status: String) -> String {
        "\u{1d}\(sha)\(fields)\n\n\(status)\n"
    }

    @Test("einfache Änderungen behalten den Pfad")
    func simpleModifications() {
        let out = record("aaa", status: "M\ta.txt") + record("bbb", status: "A\ta.txt")
        let entries = FileHistoryParser.parse(out, startPath: "a.txt")
        #expect(entries.map(\.id) == ["aaa", "bbb"])
        #expect(entries.map(\.path) == ["a.txt", "a.txt"])
        #expect(entries.map(\.changeType) == [.modified, .added])
    }

    @Test("Umbenennung reicht den alten Pfad an ältere Einträge weiter")
    func renamePropagatesOldPath() {
        let out = record("ccc", status: "M\tb.txt")
            + record("bbb", status: "R087\ta.txt\tb.txt")
            + record("aaa", status: "")
        let entries = FileHistoryParser.parse(out, startPath: "b.txt")
        #expect(entries[1].changeType == .renamed)
        #expect(entries[1].oldPath == "a.txt")
        #expect(entries[1].path == "b.txt")
        // Eintrag ohne Status-Zeile (z. B. Merge) bekommt den Pfad vor der Umbenennung
        #expect(entries[2].path == "a.txt")
        #expect(entries[2].changeType == .modified)
    }

    @Test("startPath dient als Startwert für Einträge ohne Status")
    func startPathSeed() {
        let entries = FileHistoryParser.parse(record("aaa", status: ""), startPath: "alt.txt")
        #expect(entries.first?.path == "alt.txt")
    }

    @Test("gelöschte Datei wird erkannt")
    func deleted() {
        let entries = FileHistoryParser.parse(record("aaa", status: "D\tx.txt"), startPath: "x.txt")
        #expect(entries.first?.changeType == .deleted)
    }

    @Test("leere Ausgabe liefert keine Einträge")
    func empty() {
        #expect(FileHistoryParser.parse("", startPath: "a").isEmpty)
    }
}

@Suite("Datei-Historie — GitService und ViewModel")
@MainActor
struct FileHistoryIntegrationTests {

    private func makeRepo() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("filehist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try sh("git", "-C", url.path, "init")
        try sh("git", "-C", url.path, "config", "user.email", "fh@test.com")
        try sh("git", "-C", url.path, "config", "user.name", "FhTester")
        return url
    }

    private func commitAll(_ url: URL, _ message: String) throws {
        try sh("git", "-C", url.path, "add", "-A")
        try sh("git", "-C", url.path, "commit", "-m", message)
    }

    private func lines(_ changed: String) -> String {
        (1...10).map { $0 == 5 ? changed : "Zeile \($0)" }.joined(separator: "\n") + "\n"
    }

    /// a.txt anlegen, ändern, nach b.txt umbenennen (+ Änderung), erneut ändern.
    private func makeRenameRepo() throws -> URL {
        let url = try makeRepo()
        let a = url.appendingPathComponent("a.txt")
        try lines("eins").write(to: a, atomically: true, encoding: .utf8)
        try commitAll(url, "c1")
        try lines("zwei").write(to: a, atomically: true, encoding: .utf8)
        try commitAll(url, "c2")
        try sh("git", "-C", url.path, "mv", "a.txt", "b.txt")
        try lines("drei").write(to: url.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        try commitAll(url, "c3")
        try lines("vier").write(to: url.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        try commitAll(url, "c4")
        return url
    }

    /// Repo mit `count` Commits, die alle `f.txt` ändern (ein einziger Shell-Prozess).
    private func makeManyCommitsRepo(count: Int) throws -> URL {
        let url = try makeRepo()
        try sh("sh", "-c",
               "cd '\(url.path)' && for i in $(seq 1 \(count)); do echo $i > f.txt; git add f.txt; git commit -q -m c$i; done")
        return url
    }

    private func smallBatchSettings() -> (AppSettings, () -> Void) {
        let suite = "Git-Client.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(AppSettings.minimumCommitBatchSize, forKey: AppSettings.commitBatchSizeKey)
        return (AppSettings(defaults: defaults), { defaults.removePersistentDomain(forName: suite) })
    }

    // MARK: GitService

    @Test("fileHistory folgt Umbenennungen")
    func historyFollowsRename() async throws {
        let url = try makeRenameRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let svc = GitService(repositoryPath: url)

        let entries = try await svc.fileHistory(path: "b.txt", rev: "HEAD", limit: 50)
        #expect(entries.map(\.commit.subject) == ["c4", "c3", "c2", "c1"])
        #expect(entries.map(\.path) == ["b.txt", "b.txt", "a.txt", "a.txt"])
        #expect(entries[1].oldPath == "a.txt")
        #expect(entries[1].changeType == .renamed)
        #expect(entries[3].changeType == .added)
    }

    @Test("fileHistory: Seiten ergeben zusammen die gesamte Historie")
    func historyPaging() async throws {
        let url = try makeRenameRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let svc = GitService(repositoryPath: url)

        // Seitengrenze liegt direkt hinter der Umbenennung (c3) — der heikle Fall
        let p1 = try await svc.fileHistory(path: "b.txt", rev: "HEAD", limit: 2)
        let last = try #require(p1.last)
        let p2 = try await svc.fileHistory(path: last.pathBefore, rev: "\(last.id)^@", limit: 2)
        #expect((p1 + p2).map(\.commit.subject) == ["c4", "c3", "c2", "c1"])
        #expect(p2.map(\.path) == ["a.txt", "a.txt"])

        // Nach dem letzten Eintrag (Root-Commit) ist die Historie zu Ende
        let end = try #require(p2.last)
        let p3 = try await svc.fileHistory(path: end.pathBefore, rev: "\(end.id)^@", limit: 2)
        #expect(p3.isEmpty)
    }

    @Test("fileDiff liefert die Datei des Rename-Commits")
    func diffOfRenameCommit() async throws {
        let url = try makeRenameRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let svc = GitService(repositoryPath: url)

        let entries = try await svc.fileHistory(path: "b.txt", rev: "HEAD", limit: 50)
        let rename = entries[1]
        let diff = try await svc.fileDiff(sha: rename.id, path: rename.path, oldPath: rename.oldPath)
        #expect(diff?.newPath == "b.txt")
        #expect(diff?.oldPath == "a.txt")
        #expect(diff?.hunks.isEmpty == false)
    }

    @Test("commitPosition entspricht dem Index in loadCommits")
    func commitPositionMatchesList() async throws {
        let url = try makeRenameRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let svc = GitService(repositoryPath: url)

        let commits = try await svc.loadCommits()
        for (index, commit) in commits.enumerated() {
            #expect(try await svc.commitPosition(sha: commit.sha) == index)
        }
        let unknown = String(repeating: "0", count: 40)
        #expect(try await svc.commitPosition(sha: unknown) == nil)
    }

    // MARK: ViewModel

    @Test("requestFileHistory ohne gewählten Commit öffnet kein Sheet")
    func requestWithoutCommit() {
        let bookmark = RepositoryBookmark(name: "X", path: URL(fileURLWithPath: "/tmp/none"))
        let vm = RepositoryViewModel(repository: bookmark)
        vm.requestFileHistory(path: "a.txt")
        #expect(!vm.showFileHistorySheet)
    }

    @Test("Datei-Historie lädt seitenweise und wählt den ersten Eintrag mit Diff")
    func viewModelPagesHistory() async throws {
        let url = try makeManyCommitsRepo(count: 130)
        defer { try? FileManager.default.removeItem(at: url) }
        let (settings, cleanup) = smallBatchSettings()
        defer { cleanup() }
        let vm = RepositoryViewModel(
            repository: RepositoryBookmark(name: "Many", path: url), settings: settings)
        await vm.load()
        vm.selectedCommitID = vm.commits.first?.sha

        vm.requestFileHistory(path: "f.txt")
        for _ in 0..<100 {
            if vm.fileHistoryEntries.count == 100, vm.fileHistoryDiff != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(vm.showFileHistorySheet)
        #expect(vm.fileHistoryEntries.count == 100)
        #expect(vm.fileHistoryCanLoadMore)
        #expect(vm.selectedFileHistorySha == vm.fileHistoryEntries.first?.id)
        #expect(vm.fileHistoryDiff != nil)

        await vm.loadMoreFileHistory()
        #expect(vm.fileHistoryEntries.count == 130)
        #expect(!vm.fileHistoryCanLoadMore)
    }

    @Test("jumpToCommitFromFileHistory schließt beide Sheets")
    func jumpClosesSheets() async throws {
        let url = try makeRenameRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let vm = RepositoryViewModel(repository: RepositoryBookmark(name: "R", path: url))
        await vm.load()
        vm.showBlameSheet = true
        vm.showFileHistorySheet = true
        let target = try #require(vm.commits.last)
        vm.jumpToCommitFromFileHistory(sha: target.sha)
        #expect(!vm.showBlameSheet)
        #expect(!vm.showFileHistorySheet)
        #expect(vm.selectedCommitID == target.sha)
    }

    @Test("selectCommit(bySha:) lädt zu weit hinten liegenden Commits nach")
    func selectCommitRevealsOlderCommit() async throws {
        let url = try makeManyCommitsRepo(count: 130)
        defer { try? FileManager.default.removeItem(at: url) }
        let (settings, cleanup) = smallBatchSettings()
        defer { cleanup() }
        let vm = RepositoryViewModel(
            repository: RepositoryBookmark(name: "Many", path: url), settings: settings)
        await vm.load()
        #expect(vm.commits.count == 100)

        let svc = GitService(repositoryPath: url)
        let all = try await svc.loadCommits(limit: 500)
        let oldest = try #require(all.last)
        vm.selectCommit(bySha: oldest.sha)
        for _ in 0..<100 {
            if vm.selectedCommitID == oldest.sha { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(vm.selectedCommitID == oldest.sha)
        #expect(vm.commits.contains { $0.sha == oldest.sha })
        #expect(!vm.isRevealingCommit)
    }

    @Test("selectCommit(bySha:) meldet unerreichbare Commits neutral")
    func selectCommitUnreachable() async throws {
        let url = try makeRenameRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let vm = RepositoryViewModel(repository: RepositoryBookmark(name: "R", path: url))
        await vm.load()
        vm.selectCommit(bySha: String(repeating: "0", count: 40))
        for _ in 0..<100 {
            if vm.branchJumpMessage?.contains("erreichbar") == true { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(vm.branchJumpMessage?.contains("erreichbar") == true)
        #expect(vm.selectedCommitID == nil)
    }
}

// MARK: - GitService — authenticatedURL

@Suite("GitService — authenticatedURL")
struct GitServiceAuthenticatedURLTests {

    @Test("Fügt Benutzer und Passwort in eine HTTPS-URL ein")
    func injectsCredentials() {
        let url = GitService.authenticatedURL("https://example.com/repo.git", username: "user", password: "secret")
        #expect(url == "https://user:secret@example.com/repo.git")
    }

    @Test("Sonderzeichen im Passwort werden prozentkodiert")
    func encodesSpecialCharacters() {
        let url = GitService.authenticatedURL("https://example.com/repo.git", username: "user", password: "p@ss/w")
        #expect(url.hasPrefix("https://user:"))
        #expect(url.hasSuffix("@example.com/repo.git"))
        #expect(!url.contains("p@ss"))
    }

    @Test("Fehlende oder leere Zugangsdaten lassen die URL unverändert")
    func leavesURLWithoutCredentials() {
        let base = "https://example.com/repo.git"
        #expect(GitService.authenticatedURL(base, username: nil, password: nil) == base)
        #expect(GitService.authenticatedURL(base, username: "user", password: nil) == base)
        #expect(GitService.authenticatedURL(base, username: nil, password: "secret") == base)
        #expect(GitService.authenticatedURL(base, username: "", password: "secret") == base)
        #expect(GitService.authenticatedURL(base, username: "user", password: "") == base)
    }

    @Test("Nicht parsebare URL bleibt unverändert")
    func leavesUnparsableURL() {
        let bad = "ht tp://exa mple"
        #expect(GitService.authenticatedURL(bad, username: "u", password: "p") == bad)
    }
}

// MARK: - GitService — Remote-Operationen (clone/fetch/fastForward/remoteHeads)

@Suite("GitService — Remote-Operationen")
struct GitServiceRemoteOperationsTests {

    let bareURL: URL
    let localURL: URL

    init() throws {
        let base = FileManager.default.temporaryDirectory
        bareURL = base.appendingPathComponent("bare-\(UUID().uuidString).git", isDirectory: true)
        localURL = base.appendingPathComponent("local-\(UUID().uuidString)", isDirectory: true)

        try sh("git", "init", "--bare", bareURL.path)
        try sh("git", "clone", bareURL.path, localURL.path)
        try sh("git", "-C", localURL.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", localURL.path, "config", "user.name", "T")
        try "x".write(to: localURL.appendingPathComponent("init.txt"), atomically: true, encoding: .utf8)
        try sh("git", "-C", localURL.path, "add", ".")
        try sh("git", "-C", localURL.path, "commit", "-m", "Init")
        try sh("git", "-C", localURL.path, "push", "-u", "origin", "HEAD")
    }

    /// Simuliert einen fremden Push, von dem `localURL` noch nichts weiß.
    private func pushForeignCommit() throws {
        let otherURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("other-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: otherURL) }
        try sh("git", "clone", bareURL.path, otherURL.path)
        try sh("git", "-C", otherURL.path, "config", "user.email", "o@o.com")
        try sh("git", "-C", otherURL.path, "config", "user.name", "O")
        try "y".write(to: otherURL.appendingPathComponent("foreign.txt"), atomically: true, encoding: .utf8)
        try sh("git", "-C", otherURL.path, "add", ".")
        try sh("git", "-C", otherURL.path, "commit", "-m", "Fremder Commit")
        try sh("git", "-C", otherURL.path, "push")
    }

    private func cleanup(_ urls: URL...) {
        for u in urls { try? FileManager.default.removeItem(at: u) }
        try? FileManager.default.removeItem(at: bareURL)
        try? FileManager.default.removeItem(at: localURL)
    }

    // MARK: clone

    @Test("clone klont ein Repository mit seiner Historie")
    func cloneCopiesHistory() async throws {
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("clone-\(UUID().uuidString)", isDirectory: true)
        defer { cleanup(target) }

        let svc = GitService(repositoryPath: target)
        try await svc.clone(remoteURL: bareURL.path, to: target, username: nil, password: nil)

        #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent(".git").path))
        let commits = try await svc.loadCommits()
        #expect(commits.count == 1)
        #expect(try await svc.remoteName() == "origin")
    }

    @Test("clone wirft bei nicht existierender Quelle")
    func cloneFailsForMissingSource() async throws {
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("clone-\(UUID().uuidString)", isDirectory: true)
        defer { cleanup(target) }

        let svc = GitService(repositoryPath: target)
        await #expect(throws: (any Error).self) {
            try await svc.clone(remoteURL: "/nonexistent/\(UUID().uuidString)", to: target, username: nil, password: nil)
        }
    }

    // MARK: fetch

    @Test("fetch ohne URL holt fremde Commits über den konfigurierten Remote")
    func fetchViaRemoteName() async throws {
        defer { cleanup() }
        try pushForeignCommit()

        let svc = GitService(repositoryPath: localURL)
        try await svc.fetch(remoteURL: nil, username: nil, password: nil)

        #expect(try await svc.aheadBehind()?.behind == 1)
    }

    @Test("fetch mit expliziter URL holt fremde Commits in die Remote-Tracking-Refs")
    func fetchViaExplicitURL() async throws {
        defer { cleanup() }
        try pushForeignCommit()

        let svc = GitService(repositoryPath: localURL)
        try await svc.fetch(remoteURL: bareURL.path, username: nil, password: nil)

        #expect(try await svc.aheadBehind()?.behind == 1)
    }

    @Test("fetch ohne Remote tut nichts und wirft nicht")
    func fetchWithoutRemoteIsNoop() async throws {
        let repo = FileManager.default.temporaryDirectory
            .appendingPathComponent("noremote-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { cleanup(repo) }
        try sh("git", "-C", repo.path, "init")

        try await GitService(repositoryPath: repo).fetch(remoteURL: nil, username: nil, password: nil)
    }

    // MARK: fastForward

    @Test("fastForward übernimmt gefetchte Upstream-Commits")
    func fastForwardAdvancesBranch() async throws {
        defer { cleanup() }
        try pushForeignCommit()

        let svc = GitService(repositoryPath: localURL)
        try await svc.fetch(remoteURL: nil, username: nil, password: nil)
        try await svc.fastForward()

        #expect(try await svc.aheadBehind()?.behind == 0)
        #expect(FileManager.default.fileExists(atPath: localURL.appendingPathComponent("foreign.txt").path))
    }

    @Test("fastForward wirft ohne konfigurierten Upstream")
    func fastForwardFailsWithoutUpstream() async throws {
        let repo = FileManager.default.temporaryDirectory
            .appendingPathComponent("noupstream-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { cleanup(repo) }
        try sh("git", "-C", repo.path, "init")
        try sh("git", "-C", repo.path, "config", "user.email", "t@t.com")
        try sh("git", "-C", repo.path, "config", "user.name", "T")
        try sh("git", "-C", repo.path, "commit", "--allow-empty", "-m", "Init")

        let svc = GitService(repositoryPath: repo)
        await #expect(throws: (any Error).self) {
            try await svc.fastForward()
        }
    }

    // MARK: remoteHeads

    @Test("remoteHeads ohne URL liefert den Server-Stand über den konfigurierten Remote")
    func remoteHeadsViaRemoteName() async throws {
        defer { cleanup() }
        let svc = GitService(repositoryPath: localURL)
        let branch = try #require(await svc.currentBranch())
        let headSHA = try await GitRunner.shared.runOrThrow(
            ["rev-parse", "HEAD"], workingDirectory: localURL
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        let heads = try await svc.remoteHeads(remoteURL: nil, username: nil, password: nil)

        #expect(heads["refs/heads/\(branch)"] == headSHA)
    }

    @Test("remoteHeads mit URL sieht fremde Pushes, ohne lokal etwas zu fetchen")
    func remoteHeadsViaExplicitURL() async throws {
        defer { cleanup() }
        let svc = GitService(repositoryPath: localURL)
        let branch = try #require(await svc.currentBranch())
        let before = try await svc.remoteHeads(remoteURL: bareURL.path, username: nil, password: nil)

        try pushForeignCommit()
        let after = try await svc.remoteHeads(remoteURL: bareURL.path, username: nil, password: nil)

        #expect(after["refs/heads/\(branch)"] != before["refs/heads/\(branch)"])
        #expect(try await svc.aheadBehind()?.behind == 0)
    }

    @Test("remoteHeads wirft ohne Remote und ohne URL")
    func remoteHeadsFailsWithoutRemote() async throws {
        let repo = FileManager.default.temporaryDirectory
            .appendingPathComponent("noremote-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { cleanup(repo) }
        try sh("git", "-C", repo.path, "init")

        let svc = GitService(repositoryPath: repo)
        await #expect(throws: GitError.self) {
            try await svc.remoteHeads(remoteURL: nil, username: nil, password: nil)
        }
    }
}

// MARK: - Neuigkeiten außerhalb des Fensters (Dock-Badge / Menu-Bar-Extra)

@Suite("Neuigkeiten-Anzeige — Einstellungen, Badge-Text, Zusammenfassung")
struct NewsDisplayTests {

    @Test("showDockBadge und showMenuBarExtra sind standardmäßig an")
    func settingsDefaults() {
        withIsolatedSettings { settings in
            #expect(settings.showDockBadge)
            #expect(settings.showMenuBarExtra)
        }
    }

    @Test("showDockBadge und showMenuBarExtra lassen sich unabhängig ausschalten")
    func settingsRoundTrip() {
        withIsolatedSettings { settings in
            settings.setShowDockBadge(false)
            #expect(!settings.showDockBadge)
            #expect(settings.showMenuBarExtra)
            settings.setShowMenuBarExtra(false)
            #expect(!settings.showMenuBarExtra)
            settings.setShowDockBadge(true)
            #expect(settings.showDockBadge)
        }
    }

    @MainActor
    @Test("dockBadgeLabel: nil bei 0 oder deaktiviert, sonst die Zahl")
    func dockBadgeLabel() {
        #expect(AppModel.dockBadgeLabel(count: 0, enabled: true) == nil)
        #expect(AppModel.dockBadgeLabel(count: 3, enabled: true) == "3")
        #expect(AppModel.dockBadgeLabel(count: 3, enabled: false) == nil)
    }

    @Test("RepoNewCommits.summary: keine Neuigkeiten ergibt leeren Text")
    func summaryEmpty() {
        let news = RepoNewCommits()
        #expect(news.summaryParts.isEmpty)
        #expect(news.summary.isEmpty)
    }

    @Test("RepoNewCommits.summary: nur lokal, ein Branch, mehrere Branches")
    func summarySingleKinds() {
        #expect(RepoNewCommits(hasLocalChanges: true).summary == "Neue lokale Commits")
        #expect(RepoNewCommits(remoteAheadBranches: 1).summary == "1 Branch auf dem Server voraus")
        #expect(RepoNewCommits(remoteAheadBranches: 3).summary == "3 Branches auf dem Server voraus")
    }

    @Test("RepoNewCommits.summary: lokal und remote werden mit · verbunden")
    func summaryCombined() {
        let news = RepoNewCommits(hasLocalChanges: true, remoteAheadBranches: 2)
        #expect(news.summary == "Neue lokale Commits · 2 Branches auf dem Server voraus")
    }
}

@Suite("Vergleich — GitService und ViewModel")
@MainActor
struct CompareRefsTests {

    private func write(_ url: URL, _ name: String, _ text: String) throws {
        try text.write(to: url.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    private func commitAll(_ url: URL, _ message: String) throws {
        try sh("git", "-C", url.path, "add", "-A")
        try sh("git", "-C", url.path, "commit", "-m", message)
    }

    private func body() -> String {
        (1...10).map { "Zeile \($0)" }.joined(separator: "\n") + "\n"
    }

    /// `main` und `feature` zweigen von einem gemeinsamen Commit ab.
    /// main: + m.txt · feature: + f.txt, old.txt → renamed.txt · Tag `v1` auf dem Feature-Tip.
    private func makeDivergedRepo() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("compare-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try sh("git", "-C", url.path, "init")
        try sh("git", "-C", url.path, "config", "user.email", "cmp@test.com")
        try sh("git", "-C", url.path, "config", "user.name", "CmpTester")
        try write(url, "old.txt", body())
        try commitAll(url, "base")
        try sh("git", "-C", url.path, "branch", "-M", "main")
        try sh("git", "-C", url.path, "checkout", "-b", "feature")
        try write(url, "f.txt", "feature\n")
        try sh("git", "-C", url.path, "mv", "old.txt", "renamed.txt")
        // Mit Inhaltsänderung: reine Umbenennungen ohne Hunks verwirft der DiffParser.
        try write(url, "renamed.txt", body().replacingOccurrences(of: "Zeile 5", with: "geändert"))
        try commitAll(url, "feature work")
        try sh("git", "-C", url.path, "tag", "v1")
        try sh("git", "-C", url.path, "checkout", "main")
        try write(url, "m.txt", "main\n")
        try commitAll(url, "main work")
        return url
    }

    @Test("A...B zeigt nur die Änderungen seit der Abzweigung")
    func threeDot() async throws {
        let url = try makeDivergedRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let svc = GitService(repositoryPath: url)
        let diff = try await svc.compareDiff(base: "main", target: "feature", sinceMergeBase: true)
        #expect(Set(diff.files.map(\.newPath)) == ["f.txt", "renamed.txt"])
        #expect(diff.files.first { $0.newPath == "renamed.txt" }?.changeType == .renamed)
    }

    @Test("A..B vergleicht beide Stände direkt")
    func twoDot() async throws {
        let url = try makeDivergedRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let svc = GitService(repositoryPath: url)
        let diff = try await svc.compareDiff(base: "main", target: "feature", sinceMergeBase: false)
        #expect(Set(diff.files.map(\.displayName)) ==
                ["/dev/null → f.txt", "old.txt → renamed.txt", "m.txt → /dev/null"])
        #expect(diff.files.first { $0.oldPath == "m.txt" }?.isDeleted == true)
    }

    @Test("Gleiche Stände ergeben keine Unterschiede")
    func identical() async throws {
        let url = try makeDivergedRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let svc = GitService(repositoryPath: url)
        let diff = try await svc.compareDiff(base: "main", target: "main", sinceMergeBase: true)
        #expect(diff.files.isEmpty)
    }

    @Test("resolveCommit: Branch, Tag, Kurz-SHA; unbekannt und Option-Eingabe werfen")
    func resolve() async throws {
        let url = try makeDivergedRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let svc = GitService(repositoryPath: url)
        let feature = try await svc.resolveCommit("feature")
        #expect(feature.count == 40)
        #expect(try await svc.resolveCommit("v1") == feature)
        #expect(try await svc.resolveCommit(String(feature.prefix(8))) == feature)
        await #expect(throws: (any Error).self) { try await svc.resolveCommit("gibt-es-nicht") }
        await #expect(throws: (any Error).self) { try await svc.resolveCommit("--all") }
    }

    @Test("requestCompare(target:) nimmt den aktuellen Branch als Basis und lädt den Diff")
    func viewModelCompare() async throws {
        let url = try makeDivergedRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let vm = RepositoryViewModel(repository: RepositoryBookmark(name: "C", path: url))
        await vm.load()

        vm.requestCompare(target: "feature")
        #expect(vm.showCompareSheet)
        #expect(vm.compareBase == "main")
        for _ in 0..<100 {
            if vm.compareDiff != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(Set(try #require(vm.compareDiff).files.map(\.newPath)) == ["f.txt", "renamed.txt"])
        #expect(vm.compareResolved != nil)
        #expect(vm.compareError == nil)
    }

    @Test("Ungültiger Ref setzt compareError; swap tauscht die Seiten")
    func viewModelErrorAndSwap() async throws {
        let url = try makeDivergedRepo()
        defer { try? FileManager.default.removeItem(at: url) }
        let vm = RepositoryViewModel(repository: RepositoryBookmark(name: "C", path: url))
        await vm.load()

        vm.requestCompare()
        vm.compareTarget = "gibt-es-nicht"
        await vm.runCompare()
        #expect(vm.compareError != nil)
        #expect(vm.compareDiff == nil)

        vm.compareTarget = "feature"
        vm.swapCompareSides()
        #expect(vm.compareBase == "feature")
        #expect(vm.compareTarget == "main")
    }
}
