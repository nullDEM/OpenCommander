import SwiftUI
import OpenCommanderCore

/// Historia wykonanych operacji (kopiowanie, przenoszenie, Kosz, archiwa, odłożenie z Kosza).
/// Tylko informacja — bez cofania (aplikacja nie obiecuje undo).
struct HistorySheet: View {
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var entries = OperationHistory.shared.entries
    @State private var selection: OperationHistory.Entry.ID?
    @State private var query = ""
    @State private var confirmClear = false

    private var shown: [OperationHistory.Entry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return entries }
        return entries.filter { e in ([e.title, e.result, e.destination ?? "", e.sourceFolder ?? ""] + e.names).contains { FuzzyMatch.score(q, $0) != nil } }
    }
    private var selected: OperationHistory.Entry? { entries.first { $0.id == selection } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Historia operacji").font(.headline)
                Spacer()
                TextField("Szukaj", text: $query).textFieldStyle(.roundedBorder).frame(width: 200)
            }
            Table(shown, selection: $selection) {
                TableColumn("Kiedy") { e in Text(e.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary) }
                    .width(min: 110, ideal: 130)
                TableColumn("Operacja") { e in
                    Label(e.title, systemImage: e.succeeded ? "checkmark.circle" : "exclamationmark.triangle")
                        .foregroundStyle(e.succeeded ? Color.primary : .orange).lineLimit(1)
                }
                .width(min: 180, ideal: 260)
                TableColumn("Elementy") { e in
                    Text(e.names.joined(separator: ", ") + (e.itemCount > e.names.count ? " …(+\(e.itemCount - e.names.count))" : ""))
                        .lineLimit(1).truncationMode(.tail).help(e.names.joined(separator: "\n"))
                }
                TableColumn("Wynik") { e in Text(e.result).foregroundStyle(.secondary).lineLimit(1).help(e.result) }
            }
            .frame(minHeight: 300)
            .overlay { if entries.isEmpty { Text("Historia jest pusta.").foregroundStyle(.secondary) } }
            if let e = selected {
                VStack(alignment: .leading, spacing: 2) {
                    if let s = e.sourceFolder { Text("Skąd: \(s)").font(.caption).textSelection(.enabled) }
                    if let d = e.destination { Text("Dokąd: \(d)").font(.caption).textSelection(.enabled) }
                }
                .foregroundStyle(.secondary)
            }
            HStack {
                Button("Wyczyść historię…", role: .destructive) { confirmClear = true }.disabled(entries.isEmpty)
                Text("Historia to zapis zdarzeń — operacji nie da się z niej cofnąć.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Pokaż źródło") { if let s = selected?.sourceFolder { state.showInPanel(path: s); dismiss() } }
                    .disabled(selected?.sourceFolder.map { $0.hasPrefix("/") } != true)
                Button("Pokaż cel") { if let d = selected?.destination { state.showInPanel(path: d); dismiss() } }
                    .disabled(selected?.destination.map { $0.hasPrefix("/") } != true)
                Button("Zamknij") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(minWidth: 820, minHeight: 480)
        .confirmationDialog("Wyczyścić historię operacji?", isPresented: $confirmClear) {
            Button("Wyczyść", role: .destructive) { OperationHistory.shared.clear(); entries = [] }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Usunięty zostanie tylko zapis historii; pliki nie są zmieniane.") }
    }
}
