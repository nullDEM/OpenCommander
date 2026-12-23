import SwiftUI
import OpenCommanderCore

/// Konflikt nazw: pomiń / zachowaj obie / zastąp. Zastąpienie nigdy nie jest domyślne.
struct ConflictSheet: View {
    let pending: PendingConflict
    let operations: OperationCenter
    @State private var applyToAll = false
    /// Opisy obu elementów czytane w tle (pojedynczy `stat` na wolnym woluminie nie może zatrzymać okna).
    @State private var descriptions: (source: String, existing: String) = ("…", "…")
    /// Różnice tekstu (gdy oba pliki są tekstowe i niewielkie); czytane w tle.
    @State private var diff: [TextDiff.Line]?
    @State private var showDiff = false

    var body: some View {
        let c = pending.conflict
        VStack(alignment: .leading, spacing: 12) {
            Label("Element o tej nazwie już istnieje", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
            Text("W folderze docelowym znajduje się już „\(c.existing.lastPathComponent)”.")
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow { Text("Nowy (źródło)").font(.caption.weight(.semibold)); Text(descriptions.source) }
                GridRow { Text("Istniejący").font(.caption.weight(.semibold)); Text(descriptions.existing) }
            }
            .font(.callout).foregroundStyle(.secondary)
            if c.source.isFileURL && c.existing.isFileURL {
                HStack(alignment: .top, spacing: 16) {
                    preview(tr("Nowy"), c.source, descriptions.source)
                    preview(tr("Istniejący"), c.existing, descriptions.existing)
                }
                if let diff {
                    let changes = diff.filter { $0.kind != .same }.count
                    DisclosureGroup(isExpanded: $showDiff) {
                        diffView(diff)
                    } label: {
                        Text(changes == 0 ? "Treść obu plików jest taka sama" : "Różnice w tekście: \(changes) zmienionych linii")
                            .font(.callout)
                    }
                }
            }
            Text(c.existing.remoteLocation.map { tr("Serwer: ") + $0.parent.path.string } ?? c.existing.deletingLastPathComponent().path)
                .font(.caption).foregroundStyle(.tertiary).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
            Toggle("Zastosuj do wszystkich kolejnych konfliktów w tej operacji", isOn: $applyToAll)
            if c.existing.isRemoteLocation {
                Text("„Zastąp” nadpisze plik NA SERWERZE — serwer nie ma Kosza, więc starej wersji nie da się stamtąd przywrócić.")
                    .font(.caption).foregroundStyle(.orange)
            } else {
                Text("„Zastąp” przenosi istniejący element do Kosza.").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("Anuluj operację", role: .cancel) { operations.cancel(pending.jobID) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Pomiń") { operations.resolveConflict(ConflictDecision(.skip, applyToAll: applyToAll)) }
                Button("Zachowaj obie") { operations.resolveConflict(ConflictDecision(.keepBoth, applyToAll: applyToAll)) }
                    .keyboardShortcut(.defaultAction)
                Button("Zastąp…", role: .destructive) { operations.resolveConflict(ConflictDecision(.replace, applyToAll: applyToAll)) }
            }
        }
        .padding(20)
        .frame(width: c.source.isFileURL && c.existing.isFileURL ? 640 : 480)
        .interactiveDismissDisabled()
        .task(id: c.existing) {
            let source = c.source, existing = c.existing
            descriptions = await Task.detached(priority: .userInitiated) {
                (Self.describe(source), Self.describe(existing))
            }.value
            guard source.isFileURL, existing.isFileURL else { diff = nil; return }
            diff = await Task.detached(priority: .userInitiated) { TextDiff.compareFiles(existing, source) }.value
        }
    }

    private func preview(_ title: String, _ url: URL, _ description: String) -> some View {
        VStack(spacing: 4) {
            ThumbnailView(url: url, maxSize: 150).frame(height: 150)
            Text(title).font(.caption.weight(.semibold))
            Text(description).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// Linie z prefiksem: „−” w istniejącym, „+” w nowym. Pokazujemy najwyżej 2000 linii.
    private func diffView(_ lines: [TextDiff.Line]) -> some View {
        ScrollView([.vertical, .horizontal]) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.prefix(2000).enumerated()), id: \.offset) { _, line in
                    Text((line.kind == .added ? "+ " : line.kind == .removed ? "− " : "  ") + line.text)
                        .font(.caption.monospaced())
                        .foregroundStyle(line.kind == .same ? Color.secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(line.kind == .added ? Color.green.opacity(0.18) : line.kind == .removed ? Color.red.opacity(0.18) : .clear)
                }
            }
            .textSelection(.enabled)
            .padding(4)
        }
        .frame(height: 200)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
        .accessibilityLabel("Różnice: linie z minusem są w istniejącym pliku, z plusem w nowym")
    }

    nonisolated private static func describe(_ url: URL) -> String {
        guard url.isFileURL else { return tr("na serwerze") }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return tr("niedostępny") }
        let isDir = (attrs[.type] as? FileAttributeType) == .typeDirectory
        let size = isDir ? "folder" : ProgressFormat.bytes((attrs[.size] as? NSNumber)?.int64Value ?? 0)
        let date = (attrs[.modificationDate] as? Date).map { ModifiedDateText.string(for: $0) } ?? "—"
        return "\(size) · \(date)"
    }
}
