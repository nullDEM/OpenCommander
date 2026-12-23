import SwiftUI
import UniformTypeIdentifiers
import OpenCommanderCore

/// Panel informacji o zaznaczeniu aktywnego panelu. Rozmiary folderów liczone są wyłącznie na żądanie.
struct InfoPanel: View {
    let state: AppState

    @State private var measured: FolderSize?
    @State private var measuring = false
    @State private var measureTask: Task<Void, Never>?
    /// Szczegóły zaznaczonego elementu (data utworzenia, uprawnienia, cel dowiązania) czytane w tle, nie w `body`.
    @State private var details: EntryDetails?

    private var panel: PanelState { state.activePanel }
    private var selected: [FileEntry] { panel.selectedEntries }
    /// Zmienia się razem z zaznaczeniem — wynik pomiaru dotyczy tylko bieżącego zaznaczenia.
    private var signature: String { panel.location.path + "|" + selected.map(\.id).sorted().joined(separator: "\n") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if selected.isEmpty { folderInfo }
                else if selected.count == 1 { singleInfo(selected[0]) }
                else { multiInfo }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .panelBackground()
        .onChange(of: signature) { _, _ in resetMeasurement() }
        .task(id: signature) { await loadDetails() }
        .accessibilityLabel("Panel informacji")
    }

    // MARK: Widoki

    private var folderInfo: some View {
        VStack(alignment: .leading, spacing: 10) {
            header(icon: NSWorkspace.shared.icon(for: .folder), title: folderTitle, subtitle: tr("Bieżący folder"))
            row(tr("Elementy"), Polish.items(panel.entries.count))
            if panel.isFiltering { row(tr("Po filtrze"), "\(panel.visibleEntries.count)") }
            if let free = panel.freeSpace { row(tr("Wolne miejsce"), ProgressFormat.bytes(free)) }
            pathRow(panel.location.remoteLocation?.path.string ?? panel.location.path)
            Text("Zaznacz element, aby zobaczyć szczegóły.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var folderTitle: String {
        if let r = panel.location.remoteLocation {
            let server = state.serverName(of: panel.location) ?? tr("Serwer")
            return r.path.lastComponent ?? server
        }
        return panel.location.lastPathComponent.isEmpty ? "/" : panel.location.lastPathComponent
    }

    private func singleInfo(_ e: FileEntry) -> some View {
        // Wpis zdalny ma adres `ocremote://…`, ale jego `.path` wygląda jak ścieżka lokalna — nie wolno pytać o nią lokalnego dysku.
        let remote = e.url.isRemoteLocation
        let info = details?.id == e.id ? details : nil
        return VStack(alignment: .leading, spacing: 10) {
            header(icon: e.isPackage ? NSWorkspace.shared.icon(forFile: e.url.path) : IconCache.typeIcon(for: e),
                   title: e.name, subtitle: e.kind)
            if !remote && !e.isDirectory {
                ThumbnailView(url: e.url, maxSize: 240)
                if let px = info?.pixelSize { row(tr("Wymiary"), "\(px.0) × \(px.1) px") }
            }
            if let tags = panel.tags[e.id], !tags.isEmpty {
                HStack { Text("Tagi").foregroundStyle(.secondary); Spacer(); TagDots(tags: tags); Text(tags.joined(separator: ", ")) }.font(.callout)
            }
            if e.isSymbolicLink {
                row(tr("Dowiązanie do"), remote ? "—" : (info.map { $0.linkTarget ?? tr("nieczytelne") } ?? "…"))
            }
            if let size = e.size {
                row(tr("Rozmiar"), "\(ProgressFormat.bytes(size)) (\(size.formatted()) B)")
            } else if let size = panel.folderSizes[e.id], measured == nil {
                row(tr("Rozmiar"), "\(ProgressFormat.bytes(size)) (\(size.formatted()) B)")
            } else if e.isDirectory && !e.isSymbolicLink && !remote {
                sizeSection
            } else {
                row(tr("Rozmiar"), "—")
            }
            if let c = info?.created { row(tr("Utworzono"), c.formatted(date: .abbreviated, time: .shortened)) }
            if let m = e.modificationDate { row(tr("Zmodyfikowano"), m.formatted(date: .abbreviated, time: .shortened)) }
            if let perm = info?.permissions { row(tr("Uprawnienia"), String(perm, radix: 8)) }
            if !e.isSymbolicLink { Button("Zmień uprawnienia…") { state.sheet = .permissions([e]) }.buttonStyle(.link).disabled(state.isBusyWithDialog) }
            if e.isHidden { row(tr("Ukryty"), tr("tak")) }
            pathRow(e.url.remoteLocation?.path.string ?? e.url.path)
            if !remote {
                Button("Pokaż w Finderze") { NSWorkspace.shared.activateFileViewerSelecting([e.url]) }.buttonStyle(.link)
            }
        }
    }

    private var multiInfo: some View {
        let folders = selected.filter { $0.isDirectory && !$0.isSymbolicLink }
        return VStack(alignment: .leading, spacing: 10) {
            header(icon: NSWorkspace.shared.icon(for: .data), title: tr("Zaznaczono \(Polish.items(selected.count))"), subtitle: nil)
            row(folders.allSatisfy({ panel.folderSizes[$0.id] != nil }) ? tr("Suma rozmiarów") : tr("Suma rozmiarów plików"), ProgressFormat.bytes(panel.knownSelectedSize))
            if !folders.isEmpty && !folders.allSatisfy({ panel.folderSizes[$0.id] != nil }) {
                row(tr("Foldery"), tr("\(folders.count) — rozmiar nieobliczony"))
                if !panel.isRemote { sizeSection }
            }
        }
    }

    /// Przycisk „Oblicz rozmiar” + wynik; nic nie liczy się samo.
    private var sizeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let m = measured {
                row(tr("Rozmiar"), ProgressFormat.bytes(m.bytes))
                row(tr("Zawartość"), tr("\(m.files) plików, \(m.folders) folderów"))
                if m.unreadable > 0 {
                    Label("Wynik niepełny: \(m.unreadable) elementów nieczytelnych (brak uprawnień).", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
            } else if measuring {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Liczenie…").foregroundStyle(.secondary)
                    Button("Anuluj") { resetMeasurement() }.buttonStyle(.link)
                }
            } else {
                HStack { Text("Rozmiar").foregroundStyle(.secondary); Spacer()
                    Button("Oblicz rozmiar") { measureSelection() } }
            }
        }
    }

    // MARK: Elementy pomocnicze

    private func header(icon: NSImage, title: String, subtitle: String?) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: icon).resizable().frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).textSelection(.enabled).lineLimit(3)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).textSelection(.enabled).multilineTextAlignment(.trailing)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private func pathRow(_ path: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Ścieżka").font(.callout).foregroundStyle(.secondary)
            Text(path).font(.caption.monospaced()).textSelection(.enabled)
        }
    }

    // MARK: Pomiar

    private func resetMeasurement() {
        measureTask?.cancel()
        measureTask = nil
        measured = nil
        measuring = false
    }

    private func measureSelection() {
        let urls = selected.filter { $0.isDirectory && !$0.isSymbolicLink }.map(\.url)
        guard !urls.isEmpty else { return }
        measuring = true
        measureTask = Task {
            var total = FolderSize()
            do {
                for url in urls {
                    let r = try await FolderSizer.measure(url)
                    total.bytes += r.bytes; total.files += r.files; total.folders += r.folders; total.unreadable += r.unreadable
                }
                // Zaznaczenie mogło się zmienić, zanim wynik tu dotarł: rozmiar poprzedniego folderu nie może się pokazać przy nowym.
                try Task.checkCancellation()
                measured = total
            } catch { /* anulowano albo zmieniło się zaznaczenie */ }
            if !Task.isCancelled { measuring = false }   // po anulowaniu stan ustawił już `resetMeasurement`
        }
    }

    // MARK: Szczegóły w tle

    struct EntryDetails: Sendable, Equatable {
        let id: FileEntry.ID
        let created: Date?
        let permissions: Int?
        let linkTarget: String?
        var pixelSize: (Int, Int)?
        static func == (a: EntryDetails, b: EntryDetails) -> Bool {
            a.id == b.id && a.created == b.created && a.permissions == b.permissions && a.linkTarget == b.linkTarget
                && a.pixelSize?.0 == b.pixelSize?.0 && a.pixelSize?.1 == b.pixelSize?.1
        }
    }

    private func loadDetails() async {
        guard selected.count == 1, let e = selected.first, !e.url.isRemoteLocation else { details = nil; return }
        let id = e.id, path = e.url.path, isLink = e.isSymbolicLink
        let isImage = e.contentType?.conforms(to: .image) ?? false
        let loaded = await Task.detached(priority: .userInitiated) { () -> EntryDetails in
            let attrs = (try? FileManager.default.attributesOfItem(atPath: path)) ?? [:]
            return EntryDetails(id: id, created: attrs[.creationDate] as? Date,
                                permissions: (attrs[.posixPermissions] as? NSNumber)?.intValue,
                                linkTarget: isLink ? try? FileManager.default.destinationOfSymbolicLink(atPath: path) : nil,
                                pixelSize: isImage ? ImageInfo.pixelSize(URL(fileURLWithPath: path, isDirectory: false)) : nil)
        }.value
        if !Task.isCancelled { details = loaded }
    }

}
