import SwiftUI
import OpenCommanderCore

/// Uprawnienia rwx (chmod) zaznaczonych elementów — na tym Macu albo na serwerze.
struct PermissionsSheet: View {
    let state: AppState
    let entries: [FileEntry]
    @Environment(\.dismiss) private var dismiss
    @State private var mode = FilePermissions(mode: 0o644)
    @State private var octal = "644"
    @State private var recursive = false
    @State private var filesOctal = "644"
    @State private var foldersOctal = "755"
    @State private var ready = false
    @State private var working = false
    @State private var blocked: String?
    @State private var problems: [String] = []

    private var remote: RemoteLocation? { entries.first?.url.remoteLocation }
    private var hasFolder: Bool { entries.contains(where: \.isDirectory) }
    private var change: PermissionChange? {
        guard let top = FilePermissions(octal: octal) else { return nil }
        guard recursive && hasFolder else { return PermissionChange(mode: top) }
        guard let f = FilePermissions(octal: filesOctal), let d = FilePermissions(octal: foldersOctal) else { return nil }
        return PermissionChange(mode: top, contents: (f, d))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Uprawnienia").font(.headline)
                Text(verbatim: entries.count == 1 ? entries[0].name : Polish.items(entries.count)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                if remote != nil { Text(verbatim: state.serverName(for: entries[0].url)).font(.caption).foregroundStyle(.secondary) }
            }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow { Text(verbatim: ""); Text("Odczyt"); Text("Zapis"); Text("Wykonanie") }.font(.caption).foregroundStyle(.secondary)
                line("Właściciel", .owner); line("Grupa", .group); line("Pozostali", .others)
            }
            HStack {
                Text("Ósemkowo")
                TextField("Ósemkowo", text: $octal).labelsHidden().frame(width: 70).font(.body.monospaced())
                    .onChange(of: octal) { _, v in if let m = FilePermissions(octal: v), m != mode { mode = m } }
                if FilePermissions(octal: octal) == nil { Text("np. 644 lub 755").font(.caption).foregroundStyle(.red) }
            }
            if hasFolder {
                Toggle("Zmień też zawartość folderów", isOn: $recursive)
                if recursive {
                    HStack {
                        Text("Pliki"); TextField("Pliki", text: $filesOctal).labelsHidden().frame(width: 60)
                        Text("Podfoldery"); TextField("Podfoldery", text: $foldersOctal).labelsHidden().frame(width: 60)
                    }.font(.body.monospaced())
                    Text("Dowiązania są pomijane. Tej zmiany nie da się cofnąć poleceniem Cofnij.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let blocked { Text(verbatim: blocked).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            if !problems.isEmpty {
                ScrollView { Text(verbatim: problems.prefix(50).joined(separator: "\n")).font(.caption).foregroundStyle(.red).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 90)
            }
            HStack {
                if working || !ready { ProgressView().controlSize(.small) }
                Spacer()
                Button("Anuluj", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Zastosuj") { apply() }.keyboardShortcut(.defaultAction).disabled(change == nil || working || !ready || blocked != nil)
            }
        }
        .padding(20).frame(width: 400)
        .connectionPrompts(state, topLevel: false)
        .task { await load() }
    }

    private func line(_ title: LocalizedStringKey, _ who: FilePermissions.Who) -> some View {
        GridRow {
            Text(title)
            ForEach(FilePermissions.Right.allCases, id: \.self) { r in
                Toggle(isOn: Binding(get: { mode[who, r] }, set: { mode[who, r] = $0; octal = mode.octal })) { Text(title) }.labelsHidden()
            }
        }
    }

    private func load() async {
        guard let first = entries.first else { return }
        if let remote {
            do {
                let p = try await state.connections.provider(for: remote.connectionID)
                guard p.capabilities.setPermissions else { blocked = tr("Ten serwer nie obsługuje zmiany uprawnień."); ready = true; return }
                show(FilePermissions(listing: try await p.stat(remote.path)?.permissions) ?? FilePermissions(mode: first.isDirectory ? 0o755 : 0o644))
            } catch { blocked = ConnectionManager.networkError(error, secrets: []).localizedDescription }
        } else {
            let url = first.url
            let m = await Task.detached { FilePermissions.read(url) }.value
            show(m ?? FilePermissions(mode: 0o644))
        }
        ready = true
    }

    private func show(_ m: FilePermissions) { mode = m; octal = m.octal }

    private func apply() {
        guard let change else { return }
        working = true
        Task {
            let r = await state.applyPermissions(change, to: entries)
            working = false
            if r.failures.isEmpty { dismiss() } else { problems = r.failures }
        }
    }
}
