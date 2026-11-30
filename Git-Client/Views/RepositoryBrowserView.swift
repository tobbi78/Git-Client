//
//  RepositoryBrowserView.swift
//  Git-Client
//
//  Sourcetree-artiger Lesezeichen-Browser.
//
//  Baum-Darstellung via ScrollView + rekursivem BookmarkNodeView (KEIN NSOutlineView).
//  NSOutlineView (List/OutlineGroup auf macOS) fängt Mouse-Events vor SwiftUI ab.
//
//  Drag & Drop: .onDrag (String mit der Knoten-UUID) als Quelle, DropDelegate je Zeile
//  als Ziel. Die Position (davor/danach/hinein) ergibt sich aus der Mausposition innerhalb der Zeile.
//

import SwiftUI
import UniformTypeIdentifiers

struct RepositoryBrowserView: View {
    @Environment(AppModel.self) private var appModel

    @State private var isCloning = false
    @State private var isAddingFolder = false
    @State private var newFolderName = ""
    @State private var isRenaming = false
    @State private var renamingID: UUID? = nil
    @State private var renameText = ""
    @State private var newFolderParentID: UUID? = nil
    @State private var dropTarget: BookmarkDropPosition? = nil

    var body: some View {
        NavigationStack {
            Group {
                if appModel.bookmarkNodes.isEmpty {
                    emptyState
                } else {
                    bookmarkTree
                }
            }
            .navigationTitle("Repositories")
            .toolbar { toolbarContent }
        }
        .sheet(isPresented: $isCloning) { CloneRepositoryView() }
        .sheet(isPresented: $isAddingFolder) { newFolderSheet }
        .sheet(isPresented: $isRenaming) { renameSheet }
    }

    // MARK: - Leere Ansicht

    private var emptyState: some View {
        ContentUnavailableView(
            "Keine Repositories",
            systemImage: "externaldrive.badge.questionmark",
            description: Text("Klicke auf \"+\" um ein Git-Repository hinzuzufügen.")
        )
    }

    // MARK: - Baumansicht (kein NSOutlineView)

    private var bookmarkTree: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                let pinned = appModel.bookmarkNodes.pinnedRepositories()
                if !pinned.isEmpty {
                    Label("Favoriten", systemImage: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                        .padding(.bottom, 2)
                    ForEach(pinned) { repo in
                        BookmarkNodeView(
                            node: .repository(repo),
                            depth: 0,
                            isInFavoritesSection: true,
                            dropTarget: $dropTarget,
                            onRequestRename: requestRename,
                            onRequestNewSubfolder: requestNewSubfolder
                        )
                    }
                    Divider()
                        .padding(.vertical, 6)
                }
                ForEach(appModel.bookmarkNodes) { node in
                    BookmarkNodeView(
                        node: node,
                        depth: 0,
                        dropTarget: $dropTarget,
                        onRequestRename: requestRename,
                        onRequestNewSubfolder: requestNewSubfolder
                    )
                }
                // Freie Fläche am Ende: Ablage auf der obersten Ebene (z.B. um etwas aus einem Ordner zu lösen).
                Color.clear
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .overlay(alignment: .top) { dropLine(visible: dropTarget == .rootEnd, leading: 8) }
                    .contentShape(Rectangle())
                    .onDrop(of: [.plainText], delegate: BookmarkDropDelegate(
                        positionFor: { _ in .rootEnd },
                        isValid: appModel.canDropDraggedBookmark,
                        dropTarget: $dropTarget,
                        perform: { appModel.move(id: $0, to: $1) }
                    ))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
        }
    }

    private func requestRename(id: UUID, name: String) {
        renamingID = id
        renameText = name
        isRenaming = true
    }

    private func requestNewSubfolder(parentID: UUID) {
        newFolderParentID = parentID
        isAddingFolder = true
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Repository hinzufügen", systemImage: "plus") {
                appModel.promptAddRepository()
            }
        }
        ToolbarItem(placement: .secondaryAction) {
            Button("Klonen", systemImage: "arrow.down.to.line.circle") {
                isCloning = true
            }
            .help("Remote-Repository klonen")
        }
        ToolbarItem(placement: .secondaryAction) {
            Button("Neuer Ordner", systemImage: "folder.badge.plus") {
                newFolderParentID = nil
                isAddingFolder = true
            }
        }
    }

    // MARK: - Sheets

    private var newFolderSheet: some View {
        VStack(spacing: 20) {
            Text(newFolderParentID == nil ? "Neuer Ordner" : "Neuer Unterordner").font(.headline)
            TextField("Name", text: $newFolderName)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 240)
            HStack {
                Button("Abbrechen") { isAddingFolder = false; newFolderName = "" }
                    .keyboardShortcut(.cancelAction)
                Button("Erstellen") {
                    let name = newFolderName.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { appModel.addFolder(name: name, parentID: newFolderParentID) }
                    isAddingFolder = false; newFolderName = ""
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newFolderName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
    }

    private var renameSheet: some View {
        VStack(spacing: 20) {
            Text("Umbenennen").font(.headline)
            TextField("Name", text: $renameText)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 240)
            HStack {
                Button("Abbrechen") { isRenaming = false }
                    .keyboardShortcut(.cancelAction)
                Button("Speichern") {
                    let name = renameText.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty, let id = renamingID { appModel.rename(id: id, to: name) }
                    isRenaming = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(renameText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
    }
}

// MARK: - Optionales Draggable

/// Ohne ID bleibt die Zeile ein reines Ziel. `.onDrag` statt `.draggable`, weil nur dieses den Drag-Start meldet.
private struct OptionalDraggable: ViewModifier {
    let id: String?
    /// Wird beim Start des Ziehens aufgerufen, damit Drop-Ziele ungültige Positionen schon beim Darüberfahren erkennen.
    let onDragStart: () -> Void

    func body(content: Content) -> some View {
        if let id {
            content.onDrag {
                onDragStart()
                return NSItemProvider(object: id as NSString)
            }
        } else {
            content
        }
    }
}

// MARK: - Drop-Ziel

/// Drop-Ziel für eine Zeile (oder die freie Fläche am Ende). Die Position wird aus der
/// Mausposition berechnet und als `dropTarget` für die Einfügelinie veröffentlicht.
private struct BookmarkDropDelegate: DropDelegate {
    let positionFor: (CGPoint) -> BookmarkDropPosition
    /// Ist die Position für den gerade gezogenen Knoten ein gültiges Ziel?
    let isValid: (BookmarkDropPosition) -> Bool
    @Binding var dropTarget: BookmarkDropPosition?
    let perform: @MainActor (UUID, BookmarkDropPosition) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.plainText])
    }

    func dropEntered(info: DropInfo) {
        update(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: update(info) ? .move : .forbidden)
    }

    /// Setzt die Einfügelinie nur für gültige Positionen. Gibt die Gültigkeit zurück.
    @discardableResult
    private func update(_ info: DropInfo) -> Bool {
        let position = positionFor(info.location)
        let valid = isValid(position)
        let target = valid ? position : nil
        if dropTarget != target { dropTarget = target }
        return valid
    }

    func dropExited(info: DropInfo) {
        // Betritt der Zeiger direkt eine andere Zeile, setzt deren dropUpdated das Ziel sofort neu.
        dropTarget = nil
    }

    func performDrop(info: DropInfo) -> Bool {
        let position = positionFor(info.location)
        dropTarget = nil
        guard isValid(position),
              let provider = info.itemProviders(for: [.plainText]).first else { return false }
        let perform = perform
        _ = provider.loadObject(ofClass: String.self) { string, _ in
            guard let string, let id = UUID(uuidString: string) else { return }
            Task { @MainActor in perform(id, position) }
        }
        return true
    }
}

/// Misst die Zeilenhöhe, zeichnet die Einfügelinie und hängt das Drop-Ziel an.
private struct BookmarkRowDrop: ViewModifier {
    let nodeID: UUID
    let isFolder: Bool
    let hasVisibleChildren: Bool
    let isEnabled: Bool
    let indent: CGFloat
    @Binding var rowHeight: CGFloat
    @Binding var dropTarget: BookmarkDropPosition?
    let isValid: (BookmarkDropPosition) -> Bool
    let perform: @MainActor (UUID, BookmarkDropPosition) -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeight = $0 }
                .overlay(alignment: .top) { dropLine(visible: dropTarget == .before(nodeID), leading: indent) }
                .overlay(alignment: .bottom) { dropLine(visible: dropTarget == .after(nodeID), leading: indent) }
                .onDrop(of: [.plainText], delegate: BookmarkDropDelegate(
                    positionFor: position(for:),
                    isValid: isValid,
                    dropTarget: $dropTarget,
                    perform: perform
                ))
        } else {
            content
        }
    }

    private func position(for location: CGPoint) -> BookmarkDropPosition {
        guard isFolder else { return location.y < rowHeight / 2 ? .before(nodeID) : .after(nodeID) }
        if location.y < rowHeight * 0.25 { return .before(nodeID) }
        if location.y > rowHeight * 0.75 && !hasVisibleChildren { return .after(nodeID) }
        return .into(nodeID)
    }
}

/// Akzentfarbene Einfügelinie.
@ViewBuilder
private func dropLine(visible: Bool, leading: CGFloat) -> some View {
    if visible {
        Capsule()
            .fill(Color.accentColor)
            .frame(height: 2)
            .padding(.leading, leading)
            .allowsHitTesting(false)
    }
}

// MARK: - Rekursiver Baumknoten

private struct BookmarkNodeView: View {
    let node: BookmarkNode
    let depth: Int
    /// Zeile steht im Favoriten-Abschnitt: kein Drag, kein Verschieben-Menü, kein Pin-Symbol.
    var isInFavoritesSection = false
    @Binding var dropTarget: BookmarkDropPosition?
    let onRequestRename: (UUID, String) -> Void
    let onRequestNewSubfolder: (UUID) -> Void

    @State private var isExpanded = true
    @State private var isHovered = false
    @State private var rowHeight: CGFloat = 30
    @Environment(AppModel.self) private var appModel

    private static let rowPaddingV: CGFloat = 5
    private static let indentPerLevel: CGFloat = 18

    var body: some View {
        switch node {
        case .repository(let repo):
            repoRow(repo)
        case .folder(let folder):
            folderSection(folder)
        }
    }

    // MARK: - Repository-Zeile

    private func repoRow(_ repo: RepositoryBookmark) -> some View {
        // Aus dem gecachten Status lesen statt bei jedem Render erneut zu stat()en;
        // Fallback nur für das kurze Zeitfenster, bevor der erste Status vorliegt.
        let pathExists = appModel.repoStatus[repo.id]?.pathExists
            ?? FileManager.default.fileExists(atPath: repo.path.path)
        return HStack(spacing: 8) {
            Image(systemName: pathExists ? "externaldrive" : "externaldrive.badge.exclamationmark")
                .font(.callout)
                .foregroundStyle(pathExists ? Color.secondary : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(repo.name)
                        .font(.callout)
                        .lineLimit(1)
                        .foregroundStyle(pathExists ? Color.primary : Color.secondary)
                    if repo.isPinned && !isInFavoritesSection {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(repo.path.path)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if pathExists, let st = appModel.repoStatus[repo.id] {
                    repoStatusRow(st)
                }
            }
            Spacer()
            // Auto-Refresh-Badge: neue Commits vorhanden
            if pathExists, let news = appModel.newCommitStatus[repo.id], news.hasNews {
                HStack(spacing: 3) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 7))
                    Text("neu")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(Color.accentColor)
                .help(news.summary)
            }
            if !pathExists {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .help("Repository-Ordner nicht gefunden. Pfad im Kontextmenü aktualisieren.")
            }
        }
        .padding(.leading, leadingPadding + Self.indentPerLevel)
        .padding(.trailing, 8)
        .padding(.vertical, Self.rowPaddingV)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovered && pathExists
                      ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.35)
                      : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { if pathExists { appModel.openRepository(repo) } }
        .modifier(OptionalDraggable(id: isInFavoritesSection ? nil : node.id.uuidString, onDragStart: { appModel.draggingBookmarkID = node.id }))
        .modifier(rowDropModifier)
        .contextMenu { repoContextMenu(node: node, repo: repo, pathExists: pathExists) }
    }

    // MARK: - Repository-Statuszeile

    @ViewBuilder
    private func repoStatusRow(_ st: RepoStatus) -> some View {
        HStack(spacing: 5) {
            if let branch = st.currentBranch {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 9))
                Text(branch)
                    .font(.system(size: 10))
                    .lineLimit(1)
            }
            if st.isBehind {
                Image(systemName: "arrow.down")
                    .font(.system(size: 9, weight: .medium))
                Text("\(st.behindCount)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .help("\(st.behindCount) Commits auf dem Server")
            }
            if st.aheadCount > 0 {
                Image(systemName: "arrow.up")
                    .font(.system(size: 9))
                Text("\(st.aheadCount)")
                    .font(.system(size: 10))
                    .help("\(st.aheadCount) lokale Commits noch nicht gepusht")
            }
            if st.hasUncommittedChanges {
                Image(systemName: "pencil.circle")
                    .font(.system(size: 9))
                    .help("Lokale Änderungen")
            }
            if let date = st.lastCommitDate {
                Spacer()
                Text(RepoStatus.relativeLabel(from: date))
                    .font(.system(size: 10))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.secondary)
    }

    // MARK: - Ordner-Sektion

    private func folderSection(_ folder: BookmarkFolder) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            folderHeader(folder)
            if isExpanded {
                ForEach(folder.children) { child in
                    BookmarkNodeView(
                        node: child,
                        depth: depth + 1,
                        dropTarget: $dropTarget,
                        onRequestRename: onRequestRename,
                        onRequestNewSubfolder: onRequestNewSubfolder
                    )
                }
            }
        }
    }

    private func folderHeader(_ folder: BookmarkFolder) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 12)
            Image(systemName: "folder")
                .font(.callout)
                .foregroundStyle(dropTarget == .into(folder.id) ? Color.accentColor : Color.secondary)
            Text(folder.name)
                .font(.callout)
                .fontWeight(dropTarget == .into(folder.id) ? .semibold : .regular)
            Spacer()
        }
        .padding(.leading, leadingPadding)
        .padding(.trailing, 8)
        .padding(.vertical, Self.rowPaddingV)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(dropTarget == .into(folder.id)
                      ? Color.accentColor.opacity(0.15)
                      : isHovered
                        ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.35)
                        : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.15)) { isExpanded.toggle() }
        }
        .modifier(OptionalDraggable(id: folder.id.uuidString, onDragStart: { appModel.draggingBookmarkID = folder.id }))
        .modifier(rowDropModifier)
        .contextMenu { folderContextMenu(node: .folder(folder)) }
    }

    // MARK: - Kontextmenüs (getrennt, kein let in ViewBuilder)

    @ViewBuilder
    private func repoContextMenu(node: BookmarkNode, repo: RepositoryBookmark, pathExists: Bool) -> some View {
        Button(repo.isPinned ? "Von Favoriten lösen" : "Als Favorit anpinnen") {
            appModel.setPinned(id: repo.id, !repo.isPinned)
        }

        Button("Umbenennen") {
            onRequestRename(node.id, node.displayName)
        }

        if !isInFavoritesSection {
            moveMenu(for: node)
        }

        if pathExists {
            Button("Im Finder zeigen") {
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: repo.path.path)
            }
            Button("Im Terminal öffnen") {
                TerminalService.open(directory: repo.path)
            }
        } else {
            Button("Pfad aktualisieren…") {
                appModel.promptUpdateRepositoryPath(id: repo.id)
            }
        }

        Divider()

        Button("Löschen", role: .destructive) {
            appModel.delete(id: node.id)
        }
    }

    @ViewBuilder
    private func folderContextMenu(node: BookmarkNode) -> some View {
        Button("Neuer Unterordner…") {
            onRequestNewSubfolder(node.id)
        }

        Button("Umbenennen") {
            onRequestRename(node.id, node.displayName)
        }

        moveMenu(for: node)

        Divider()

        Button("Löschen", role: .destructive) {
            appModel.delete(id: node.id)
        }
    }

    // Eigenständige View-func damit kein `let` in @ViewBuilder nötig ist
    private func moveMenu(for node: BookmarkNode) -> some View {
        // Ordner eingerückt; der Knoten selbst und sein Teilbaum sind keine gültigen Ziele.
        let folders = appModel.bookmarkNodes.folderTree().filter {
            appModel.bookmarkNodes.canMove(id: node.id, to: .into($0.folder.id))
        }
        return Menu("In Ordner verschieben") {
            Button("Auf Root-Ebene") {
                appModel.move(id: node.id, toFolder: nil)
            }
            if !folders.isEmpty {
                Divider()
                ForEach(folders, id: \.folder.id) { entry in
                    Button(String(repeating: "\u{2003}", count: entry.depth) + entry.folder.name) {
                        appModel.move(id: node.id, toFolder: entry.folder.id)
                    }
                }
            }
        }
    }

    // MARK: - Drop

    /// Einfügelinie + Drop-Delegate für diese Zeile. Im Favoriten-Abschnitt gibt es kein Ziel.
    private var rowDropModifier: some ViewModifier {
        BookmarkRowDrop(
            nodeID: node.id,
            isFolder: node.isFolder,
            // Bei aufgeklapptem Ordner mit Kindern wäre „danach“ optisch der Platz vor dem ersten Kind.
            hasVisibleChildren: isExpanded && !(node.children?.isEmpty ?? true),
            isEnabled: !isInFavoritesSection,
            indent: node.isFolder ? leadingPadding : leadingPadding + Self.indentPerLevel,
            rowHeight: $rowHeight,
            dropTarget: $dropTarget,
            isValid: appModel.canDropDraggedBookmark,
            perform: { appModel.move(id: $0, to: $1) }
        )
    }

    // MARK: - Hilfsmethode

    private var leadingPadding: CGFloat {
        CGFloat(depth) * Self.indentPerLevel + 8
    }
}

#Preview {
    RepositoryBrowserView()
        .environment({
            let m = AppModel()
            m.addFolder(name: "Arbeit")
            m.addRepository(name: "Git-Client", path: URL(fileURLWithPath: "/Users/Tobias.Florian/Documents/Softwareentwicklung/Swift/Git-Client"))
            return m
        }())
}
