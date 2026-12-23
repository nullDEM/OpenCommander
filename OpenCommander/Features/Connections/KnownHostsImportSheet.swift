import SwiftUI
import AppKit
import UniformTypeIdentifiers
import OpenCommanderCore

/// Import zaufania z pliku OpenSSH `known_hosts`. Plik jest tylko czytany; do listy aplikacji trafiają wyłącznie
/// zaznaczone, nowe klucze. Klucz sprzeczny z już zaufanym nigdy go nie zastępuje.
struct KnownHostsImportSheet: View {
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL = Self.defaultFile

    static var defaultFile: URL {
        #if DEBUG
        if let p = getenv("OC_KNOWN_HOSTS") { return URL(fileURLWithPath: String(cString: p), isDirectory: false) }   // samotest: plik tymczasowy
        #endif
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".ssh", isDirectory: true).appendingPathComponent("known_hosts", isDirectory: false)
    }
    @State private var parsed: KnownHosts.ParseResult?
    @State private var trusted = TrustedHosts()
    @State private var chosen: Set<String> = []
    @State private var error: String?
    @State private var done: String?

    private func key(_ k: HostKeyInfo) -> String { "\(k.host):\(k.port) \(k.keyType) \(k.fingerprint)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Importuj zaufanie z known_hosts").font(.headline)
            Text("Plik nie jest zmieniany. Importowane są tylko konkretne nazwy hostów (bez zahaszowanych i wzorców). Klucz, który różni się od już zaufanego, nie zastąpi go.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(file.path).font(.system(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Wybierz inny plik…") { choose() }
            }
            if let parsed {
                List {
                    ForEach(Array(parsed.keys.enumerated()), id: \.offset) { _, k in row(k).id("klucz-\(key(k))") }
                    if !parsed.skipped.isEmpty {
                        Section("Pominięte wiersze (\(parsed.skipped.count))") {
                            ForEach(parsed.skipped.prefix(50), id: \.line) { s in
                                Text("wiersz \(s.line): \(s.reason)").font(.caption).foregroundStyle(.secondary)
                                    .id("pominiety-\(s.line)")
                            }
                        }
                    }
                }
                .frame(minHeight: 220)
            } else if error == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
            if let error { Text(error).foregroundStyle(.red).font(.callout) }
            if let done { Text(done).foregroundStyle(.secondary).font(.callout) }
            HStack {
                Spacer()
                Button("Zamknij") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Importuj zaznaczone (\(chosen.count))") { importChosen() }
                    .keyboardShortcut(.defaultAction).disabled(chosen.isEmpty)
            }
        }
        .padding(20).frame(width: 640)
        .task(id: file) { await load() }
    }

    @ViewBuilder private func row(_ k: HostKeyInfo) -> some View {
        let status = trusted.importStatus(of: k)
        HStack(alignment: .top) {
            Toggle("", isOn: Binding(get: { chosen.contains(key(k)) },
                                     set: { if $0 { chosen.insert(key(k)) } else { chosen.remove(key(k)) } }))
                .labelsHidden().disabled(status != .new)
            VStack(alignment: .leading, spacing: 1) {
                Text(k.port == 22 ? k.host : "\(k.host):\(k.port)")
                Text("\(k.keyType) · \(k.fingerprint)").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                    .textSelection(.enabled).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            switch status {
            case .new: Text("nowy").font(.caption).foregroundStyle(.secondary)
            case .alreadyTrusted: Text("już zaufany").font(.caption).foregroundStyle(.secondary)
            case .conflict: Text("inny niż zaufany — pominięty").font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func load() async {
        parsed = nil; error = nil; done = nil; chosen = []
        let url = file
        let result: Result<KnownHosts.ParseResult, Error> = await Task.detached {
            do { return .success(KnownHosts.parse(try String(contentsOf: url, encoding: .utf8))) } catch { return .failure(error) }
        }.value
        let store = state.connections.trustedHostsStore
        trusted = await Task.detached { store.load() }.value
        switch result {
        case .success(let r):
            parsed = r
            chosen = Set(r.keys.filter { trusted.importStatus(of: $0) == .new }.map(key))
        case .failure:
            error = tr("Nie można odczytać pliku „\(url.lastPathComponent)”.")
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = file.deletingLastPathComponent()
        if panel.runModal() == .OK, let u = panel.url { file = u }
    }

    private func importChosen() {
        guard let parsed else { return }
        let keys = parsed.keys.filter { chosen.contains(key($0)) }
        let store = state.connections.trustedHostsStore
        Task {
            let result: Result<Int, Error> = await Task.detached {
                var h = store.load()
                let n = h.importKeys(keys)
                do { try store.save(h); return .success(n) } catch { return .failure(error) }
            }.value
            switch result {
            case .success(let n):
                done = n == 1 ? tr("Zaimportowano 1 klucz.") : tr("Zaimportowano kluczy: \(n).")
                trusted = await Task.detached { store.load() }.value
                chosen = []
            case .failure(let e):
                error = tr("Nie udało się zapisać listy: \(e.localizedDescription)")
            }
        }
    }
}
