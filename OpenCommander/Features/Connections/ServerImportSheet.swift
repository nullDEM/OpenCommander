import SwiftUI
import AppKit
import OpenCommanderCore

/// Import serwerów z FileZilli i `~/.ssh/config`. Plik jest tylko czytany; haseł nie importujemy.
struct ServerImportSheet: View {
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var result: ServerImport.Result?
    @State private var chosen: Set<UUID> = []
    @State private var error: String?
    @State private var done: String?

    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let fileZilla = home.appendingPathComponent(".config/filezilla/sitemanager.xml", isDirectory: false)
    static let ssh = home.appendingPathComponent(".ssh/config", isDirectory: false)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Importuj serwery").font(.headline)
            Text("Plik nie jest zmieniany. Hasła nie są importowane — aplikacja zapyta o nie przy pierwszym połączeniu.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("FileZilla") { file = Self.fileZilla }
                Button("Konfiguracja SSH") { file = Self.ssh }
                Button("Wybierz plik…") { choose() }
                Spacer()
            }
            if let file { Text(verbatim: file.path).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            List {
                if let result {
                    ForEach(result.servers) { row($0) }
                    if !result.skipped.isEmpty {
                        Section("Pominięte") { ForEach(Array(result.skipped.prefix(50).enumerated()), id: \.offset) { Text(verbatim: $1).font(.caption).foregroundStyle(.secondary) } }
                    }
                }
            }
            .frame(minHeight: 220)
            .overlay { if result == nil, error == nil { Text("Wybierz, skąd importować.").foregroundStyle(.secondary) } }
            if let error { Text(verbatim: error).foregroundStyle(.red).font(.callout) }
            if let done { Text(verbatim: done).foregroundStyle(.secondary).font(.callout) }
            HStack {
                Spacer()
                Button("Zamknij") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Importuj zaznaczone (\(chosen.count))") { importChosen() }.keyboardShortcut(.defaultAction).disabled(chosen.isEmpty)
            }
        }
        .padding(20).frame(width: 620)
        .onAppear {
            #if DEBUG
            if let p = getenv("OC_SERVER_IMPORT") { file = URL(fileURLWithPath: String(cString: p), isDirectory: false) }   // samotest: plik tymczasowy
            #endif
        }
        .task(id: file) { await load() }
    }

    private func row(_ c: ServerImport.Candidate) -> some View {
        let dup = ServerImport.isDuplicate(c.profile, of: state.connections.profiles)
        return HStack(alignment: .top) {
            Toggle("", isOn: Binding(get: { chosen.contains(c.id) }, set: { if $0 { chosen.insert(c.id) } else { chosen.remove(c.id) } })).labelsHidden().disabled(dup)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: c.profile.name)
                Text(verbatim: "\(c.profile.proto.title) · \(c.profile.username.isEmpty ? "" : c.profile.username + "@")\(c.profile.displayAddress)").font(.caption).foregroundStyle(.secondary)
                ForEach(c.notes, id: \.self) { Text(verbatim: $0).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer()
            if dup { Text("już na liście").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func load() async {
        result = nil; error = nil; done = nil; chosen = []
        guard let url = file else { return }
        guard let r = await Task.detached(operation: { (try? Data(contentsOf: url)).map { ServerImport.parse($0) } }).value else {
            error = tr("Nie można odczytać pliku „\(url.lastPathComponent)”."); return
        }
        result = r
        chosen = Set(r.servers.filter { !ServerImport.isDuplicate($0.profile, of: state.connections.profiles) }.map(\.id))
        if r.servers.isEmpty && r.skipped.isEmpty { error = tr("W tym pliku nie ma żadnych serwerów.") }
    }

    private func choose() {
        let p = NSOpenPanel()
        p.canChooseFiles = true; p.canChooseDirectories = false; p.showsHiddenFiles = true
        if p.runModal() == .OK { file = p.url }
    }

    private func importChosen() {
        var n = 0
        for c in result?.servers ?? [] where chosen.contains(c.id) {
            do { try state.connections.save(c.profile); n += 1 } catch { self.error = error.localizedDescription }
        }
        chosen = []
        done = tr("Zaimportowano: \(n).")
    }
}
