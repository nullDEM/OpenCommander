import SwiftUI
import OpenCommanderCore

/// Archiwum jak folder: przeglądanie zawartości (bez rozpakowywania) i bezpieczne rozpakowanie całości.
struct ArchiveSheet: View {
    let archive: URL
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [ArchiveTool.Entry]?
    @State private var failure: String?
    @State private var folder = ""   // bieżący folder wewnątrz archiwum ("" = korzeń)

    struct Row: Identifiable, Hashable { let name: String; let isDirectory: Bool; let size: Int64?; var id: String { name } }

    /// Elementy bieżącego folderu (foldery pośrednie wynikają ze ścieżek, nawet gdy archiwum ich nie wymienia).
    private var rows: [Row] {
        guard let entries else { return [] }
        let prefix = folder.isEmpty ? "" : folder + "/"
        var dirs = Set<String>(), files: [Row] = []
        for e in entries where e.path.hasPrefix(prefix) {
            let rest = e.path.dropFirst(prefix.count)
            guard !rest.isEmpty else { continue }
            if let slash = rest.firstIndex(of: "/") { dirs.insert(String(rest[..<slash])) }
            else if e.isDirectory { dirs.insert(String(rest)) }
            else { files.append(Row(name: String(rest), isDirectory: false, size: e.size)) }
        }
        let dirRows = dirs.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { Row(name: $0, isDirectory: true, size: nil) }
        return dirRows + files.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(nsImage: NSWorkspace.shared.icon(forFile: archive.path)).resizable().frame(width: 32, height: 32)
                VStack(alignment: .leading) {
                    Text(archive.lastPathComponent).font(.headline)
                    if let entries {
                        let total = entries.compactMap(\.size).reduce(0, +)
                        Text("\(entries.filter { !$0.isDirectory }.count.formatted()) plików · \(ProgressFormat.bytes(total)) po rozpakowaniu")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 4) {
                Button("Archiwum") { folder = "" }.buttonStyle(.link)
                ForEach(Array(folder.split(separator: "/").enumerated()), id: \.offset) { i, part in
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    Button(String(part)) { folder = folder.split(separator: "/").prefix(i + 1).joined(separator: "/") }.buttonStyle(.link)
                }
            }
            .font(.callout)
            ZStack {
                Table(rows) {
                    TableColumn("Nazwa") { row in
                        Label(row.name, systemImage: row.isDirectory ? "folder" : "doc").lineLimit(1).truncationMode(.middle)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { if row.isDirectory { folder = folder.isEmpty ? row.name : folder + "/" + row.name } }
                    }
                    TableColumn("Rozmiar") { row in
                        Text(row.size.map { ProgressFormat.bytes($0) } ?? "—").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .width(90)
                }
                if entries == nil && failure == nil { ProgressView("Czytam zawartość…") }
                if let failure { Text(failure).foregroundStyle(.red).multilineTextAlignment(.center).padding() }
            }
            .frame(minHeight: 300)
            if (entries?.count ?? 0) >= ArchiveTool.listLimit {
                Text("Pokazano pierwsze \(ArchiveTool.listLimit.formatted()) pozycji.").font(.caption).foregroundStyle(.secondary)
            }
            Text("Rozpakowanie trafia do nowego elementu o wolnej nazwie — nic nie jest nadpisywane; ścieżki wychodzące poza cel są odrzucane.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Otwórz w domyślnej aplikacji") { NSWorkspace.shared.open(archive); dismiss() }
                Spacer()
                Button("Rozpakuj do drugiego panelu") {
                    state.extractArchive(archive, into: state.otherPanel.location); dismiss()
                }
                .disabled(!state.isOtherPanelVisible || state.otherPanel.isRemote)
                Button("Rozpakuj tutaj") { state.extractArchive(archive, into: archive.deletingLastPathComponent()); dismiss() }
                    .keyboardShortcut(.defaultAction)
                Button("Zamknij") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(minWidth: 620, minHeight: 480)
        .task {
            do { entries = try await ArchiveTool.list(archive) }
            catch { failure = tr("Nie udało się odczytać archiwum: \(error.localizedDescription)") }
        }
    }
}
