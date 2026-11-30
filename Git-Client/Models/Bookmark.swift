//
//  Bookmark.swift
//  Git-Client
//
//  Rekursiver Lesezeichen-Baum: Ordner und Repository-Einträge, beliebig verschachtelbar.
//  Codable für JSON-Persistenz, Identifiable/Hashable für SwiftUI-Listen.
//

import Foundation

// MARK: - Knoten-Typen

struct RepositoryBookmark: Identifiable, Hashable, Codable {
    var id: UUID
    var name: String
    var path: URL
    // Sicher persistierbar (kein Geheimnis):
    var remoteURL: String?   // HTTPS-Remote für geklonte Repos
    var username: String?    // HTTPS-Benutzername — Passwort/Token NUR im Keychain
    var isPinned: Bool       // Als Favorit oben in der Seitenleiste angepinnt

    init(id: UUID = UUID(), name: String, path: URL, remoteURL: String? = nil, username: String? = nil, isPinned: Bool = false) {
        self.id = id
        self.name = name
        self.path = path
        self.remoteURL = remoteURL
        self.username = username
        self.isPinned = isPinned
    }

    // Eigenes Dekodieren: ältere bookmarks.json kennt `isPinned` nicht. Das synthetisierte
    // Decodable würde daran scheitern und den gesamten Baum verwerfen.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        path = try c.decode(URL.self, forKey: .path)
        remoteURL = try c.decodeIfPresent(String.self, forKey: .remoteURL)
        username = try c.decodeIfPresent(String.self, forKey: .username)
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
    }
}

struct BookmarkFolder: Identifiable, Hashable, Codable {
    var id: UUID
    var name: String
    var children: [BookmarkNode]

    init(id: UUID = UUID(), name: String, children: [BookmarkNode] = []) {
        self.id = id
        self.name = name
        self.children = children
    }
}

// MARK: - Baum-Knoten

indirect enum BookmarkNode: Identifiable, Hashable, Codable {
    case folder(BookmarkFolder)
    case repository(RepositoryBookmark)

    var id: UUID {
        switch self {
        case .folder(let f): f.id
        case .repository(let r): r.id
        }
    }

    var displayName: String {
        switch self {
        case .folder(let f): f.name
        case .repository(let r): r.name
        }
    }

    var isFolder: Bool {
        if case .folder = self { return true }
        return false
    }

    var children: [BookmarkNode]? {
        if case .folder(let f) = self { return f.children }
        return nil
    }
}

// MARK: - Hilfsmethoden für Baum-Mutationen

extension [BookmarkNode] {
    /// Gibt alle Repository-Lesezeichen im Baum rekursiv zurück (flache Liste, Tiefensuche).
    func allRepositories() -> [RepositoryBookmark] {
        var result: [RepositoryBookmark] = []
        for node in self {
            if case .repository(let repo) = node {
                result.append(repo)
            }
            if case .folder(let folder) = node {
                result.append(contentsOf: folder.children.allRepositories())
            }
        }
        return result
    }

    /// Alle angepinnten Repositories, alphabetisch nach Name sortiert.
    func pinnedRepositories() -> [RepositoryBookmark] {
        allRepositories()
            .filter(\.isPinned)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Setzt den Favoriten-Status des Repositories mit der gegebenen ID.
    mutating func setPinned(id: UUID, _ pinned: Bool) {
        for i in indices {
            if case .repository(var repo) = self[i], repo.id == id {
                repo.isPinned = pinned
                self[i] = .repository(repo)
                return
            }
            if case .folder(var folder) = self[i] {
                folder.children.setPinned(id: id, pinned)
                self[i] = .folder(folder)
            }
        }
    }

    /// Gibt alle Ordner im Baum rekursiv zurück (flache Liste, Tiefensuche).
    func allFolders() -> [BookmarkFolder] {
        var result: [BookmarkFolder] = []
        for node in self {
            if case .folder(let folder) = node {
                result.append(folder)
                result.append(contentsOf: folder.children.allFolders())
            }
        }
        return result
    }

    /// Sucht rekursiv ein Repository-Lesezeichen mit der gegebenen ID.
    func findRepository(id: UUID) -> RepositoryBookmark? {
        for node in self {
            if case .repository(let repo) = node, repo.id == id {
                return repo
            }
            if case .folder(let folder) = node {
                if let found = folder.children.findRepository(id: id) {
                    return found
                }
            }
        }
        return nil
    }


    /// Entfernt den Knoten mit der gegebenen ID rekursiv aus dem Baum.
    /// Gibt zurück, ob etwas entfernt wurde.
    @discardableResult
    mutating func remove(id: UUID) -> BookmarkNode? {
        for i in indices {
            if self[i].id == id {
                return remove(at: i)
            }
            if case .folder(var folder) = self[i] {
                if let removed = folder.children.remove(id: id) {
                    self[i] = .folder(folder)
                    return removed
                }
            }
        }
        return nil
    }

    /// Benennt den Knoten mit der gegebenen ID um.
    mutating func rename(id: UUID, to newName: String) {
        for i in indices {
            if self[i].id == id {
                switch self[i] {
                case .folder(var f):
                    f.name = newName
                    self[i] = .folder(f)
                case .repository(var r):
                    r.name = newName
                    self[i] = .repository(r)
                }
                return
            }
            if case .folder(var folder) = self[i] {
                folder.children.rename(id: id, to: newName)
                self[i] = .folder(folder)
            }
        }
    }

    /// Verschiebt einen Knoten in einen Ziel-Ordner (oder ans Ende der Root-Ebene wenn targetFolderID nil).
    @discardableResult
    mutating func move(id: UUID, toFolder targetFolderID: UUID?) -> Bool {
        move(id: id, to: targetFolderID.map { .into($0) } ?? .rootEnd)
    }

    /// Verschiebt einen Knoten an die angegebene Position im Baum.
    /// Gibt `false` zurück (Baum unverändert), wenn das Ziel der Knoten selbst oder in seinem
    /// eigenen Teilbaum liegt — sonst ginge der Teilbaum beim Einfügen verloren.
    @discardableResult
    mutating func move(id: UUID, to position: BookmarkDropPosition) -> Bool {
        guard canMove(id: id, to: position), let node = remove(id: id) else { return false }
        // Index erst NACH dem Entfernen bestimmen, damit Verschiebungen im selben Array stimmen.
        // Fallback auf die Root-Ebene, damit der Knoten nie verloren geht.
        if !place(node, at: position) { append(node) }
        return true
    }

    /// Prüft, ob `id` an `position` verschoben werden darf.
    func canMove(id: UUID, to position: BookmarkDropPosition) -> Bool {
        guard contains(id: id) else { return false }
        let targetID: UUID
        switch position {
        case .before(let t), .after(let t), .into(let t): targetID = t
        case .rootEnd: return true
        }
        return targetID != id && !isDescendant(targetID, of: id)
    }

    /// Ist `id` irgendwo unterhalb des Ordners `ancestorID` (ohne diesen selbst)?
    func isDescendant(_ id: UUID, of ancestorID: UUID) -> Bool {
        folder(id: ancestorID)?.children.contains(id: id) ?? false
    }

    /// Enthält der Baum (rekursiv) einen Knoten mit dieser ID?
    func contains(id: UUID) -> Bool {
        contains { node in
            node.id == id || (node.children?.contains(id: id) ?? false)
        }
    }

    /// Sucht rekursiv den Ordner mit der gegebenen ID.
    func folder(id: UUID) -> BookmarkFolder? {
        for node in self {
            if case .folder(let f) = node {
                if f.id == id { return f }
                if let found = f.children.folder(id: id) { return found }
            }
        }
        return nil
    }

    /// Alle Ordner in Tiefensuche, jeweils mit ihrer Verschachtelungstiefe (Root = 0).
    func folderTree(depth: Int = 0) -> [(folder: BookmarkFolder, depth: Int)] {
        var result: [(folder: BookmarkFolder, depth: Int)] = []
        for node in self {
            if case .folder(let f) = node {
                result.append((f, depth))
                result.append(contentsOf: f.children.folderTree(depth: depth + 1))
            }
        }
        return result
    }

    /// Legt einen neuen Ordner im Ordner `parentID` an (nil = Root-Ebene).
    mutating func addFolder(_ folder: BookmarkFolder, inFolder parentID: UUID?) {
        let node = BookmarkNode.folder(folder)
        let position: BookmarkDropPosition = parentID.map { .into($0) } ?? .rootEnd
        if !place(node, at: position) { append(node) }
    }

    /// Aktualisiert den Pfad eines Repository-Lesezeichens mit der gegebenen ID.
    mutating func updateRepositoryPath(id: UUID, newPath: URL) {
        for i in indices {
            if case .repository(var repo) = self[i], repo.id == id {
                repo.path = newPath
                self[i] = .repository(repo)
                return
            }
            if case .folder(var folder) = self[i] {
                folder.children.updateRepositoryPath(id: id, newPath: newPath)
                self[i] = .folder(folder)
            }
        }
    }

    /// Fügt den Knoten an der Position ein. Gibt `false` zurück, wenn das Ziel nicht existiert.
    private mutating func place(_ node: BookmarkNode, at position: BookmarkDropPosition) -> Bool {
        switch position {
        case .rootEnd:
            append(node)
            return true
        case .before(let t):
            if let i = firstIndex(where: { $0.id == t }) {
                insert(node, at: i)
                return true
            }
        case .after(let t):
            if let i = firstIndex(where: { $0.id == t }) {
                insert(node, at: i + 1)
                return true
            }
        case .into:
            break
        }
        for i in indices {
            guard case .folder(var folder) = self[i] else { continue }
            if case .into(let t) = position, folder.id == t {
                folder.children.append(node)
                self[i] = .folder(folder)
                return true
            }
            if folder.children.place(node, at: position) {
                self[i] = .folder(folder)
                return true
            }
        }
        return false
    }
}

/// Zielposition beim Verschieben eines Lesezeichen-Knotens.
enum BookmarkDropPosition: Equatable {
    case before(UUID)
    case after(UUID)
    /// Am Ende der Kinder des Ordners.
    case into(UUID)
    /// Am Ende der obersten Ebene.
    case rootEnd
}
