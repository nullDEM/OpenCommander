import SwiftUI
import AppKit
import OpenCommanderCore

/// Sumy SHA-256 zaznaczonych plików, porównanie z wklejoną sumą i sprawdzanie pliku `.sha256`.
struct ChecksumSheet: View {
    let files: [URL]
    @Environment(\.dismiss) private var dismiss
    @State private var results: [URL: Result<String, Error>] = [:]
    @State private var checks: [(name: String, status: Checksums.Status?)] = []
    @State private var expected = ""
    @State private var problem: String?
    @State private var done = false

    private var sumsFile: URL? { files.count == 1 && ["sha256", "sha256sum", "sha256sums"].contains(files[0].pathExtension.lowercased()) ? files[0] : nil }
    private var hashes: [(URL, String)] { files.compactMap { u in if case .success(let h)? = results[u] { return (u, h) } else { return nil } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(sumsFile == nil ? "Sumy kontrolne SHA-256" : "Sprawdzanie sum SHA-256").font(.headline)
            List {
                if sumsFile != nil {
                    ForEach(Array(checks.enumerated()), id: \.offset) { _, c in
                        HStack { Text(verbatim: c.name).lineLimit(1).truncationMode(.middle); Spacer(); badge(c.status) }
                    }
                } else {
                    ForEach(files, id: \.self) { u in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: u.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            switch results[u] {
                            case .success(let h): Text(verbatim: h).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                            case .failure(let e): Text(verbatim: e.localizedDescription).font(.caption).foregroundStyle(.red)
                            case nil: ProgressView().controlSize(.mini)
                            }
                        }
                    }
                }
            }
            .frame(minHeight: 160)
            if let problem { Text(verbatim: problem).foregroundStyle(.red) }
            if sumsFile == nil, files.count == 1 {
                HStack {
                    TextField("Wklej sumę do porównania", text: $expected).textFieldStyle(.roundedBorder).font(.body.monospaced())
                    if let match { Label(match ? "Zgodna" : "Inna", systemImage: match ? "checkmark.circle.fill" : "xmark.octagon.fill").foregroundStyle(match ? .green : .red) }
                }
            }
            HStack {
                if sumsFile == nil {
                    Button("Kopiuj") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(hashes.map { "\($0.1)  \($0.0.lastPathComponent)" }.joined(separator: "\n"), forType: .string)
                    }.disabled(hashes.isEmpty)
                }
                Spacer()
                if !done { ProgressView().controlSize(.small) }
                Button("Zamknij") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 640, height: 380)
        .task { await run() }
    }

    private var match: Bool? {
        let e = expected.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard Checksums.isHash(e), let h = hashes.first?.1 else { return nil }
        return e == h
    }

    @ViewBuilder private func badge(_ s: Checksums.Status?) -> some View {
        switch s {
        case nil: ProgressView().controlSize(.mini)
        case .ok: Label("Zgodna", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .mismatch: Label("Inna treść", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
        case .missing: Label("Brak pliku", systemImage: "questionmark.circle").foregroundStyle(.orange)
        case .invalidName: Label("Niedozwolona nazwa", systemImage: "nosign").foregroundStyle(.orange)
        }
    }

    private func run() async {
        defer { done = true }
        if let sums = sumsFile {
            let text = await Task.detached { () -> String? in
                guard let size = (try? sums.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size < 5_000_000 else { return nil }
                return try? String(contentsOf: sums, encoding: .utf8)
            }.value
            let list = Checksums.parse(text ?? "")
            guard !list.isEmpty else { problem = tr("W tym pliku nie ma sum SHA-256."); return }
            checks = list.map { ($0.name ?? sums.deletingPathExtension().lastPathComponent, nil) }
            for (i, e) in list.enumerated() {
                do { checks[i].status = try await Checksums.verify(e, nextTo: sums) }
                catch { if Task.isCancelled { return }; problem = error.localizedDescription; checks[i].status = .missing }
            }
            return
        }
        for f in files {
            do { results[f] = .success(try await Checksums.sha256(f)) } catch { if Task.isCancelled { return }; results[f] = .failure(error) }
        }
    }
}
