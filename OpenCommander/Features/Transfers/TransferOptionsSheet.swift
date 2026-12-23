import SwiftUI
import OpenCommanderCore

/// Ustawienia transferów: lista pomijanych, limit prędkości, powiadomienia.
struct TransferOptionsSheet: View {
    @Bindable var prefs: Preferences
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    Toggle("Pomijaj pliki z listy", isOn: $prefs.exclusionsEnabled)
                    TextEditor(text: $prefs.exclusionsText)
                        .font(.system(.body, design: .monospaced)).frame(height: 110)
                        .disabled(!prefs.exclusionsEnabled).opacity(prefs.exclusionsEnabled ? 1 : 0.5)
                        .accessibilityLabel("Lista pomijanych nazw")
                } header: { Text("Lista pomijanych") } footer: {
                    Text("Jeden wzorzec w wierszu, np. „node_modules” albo „*.log”; ukośnik na końcu oznacza tylko foldery. Działa przy kopiowaniu na serwer i z serwera oraz w porównaniu z serwerem. Pojedynczy element wybrany wprost i kopie serwera nie są filtrowane.")
                }
                Section {
                    Picker("Limit prędkości", selection: $prefs.speedLimit) {
                        ForEach(choices, id: \.self) { Text(Preferences.speedTitle($0)).tag($0) }
                    }
                } footer: { Text("Wspólny dla wszystkich połączeń z serwerami, w obie strony. Zmiana działa od razu; wysyłanie przez WebDAV przejmuje ją od następnego pliku.") }
                Section {
                    Toggle("Powiadomienia, gdy aplikacja jest w tle", isOn: $prefs.notifications)
                } footer: { Text("Po operacji dłuższej niż 10 s, po błędzie i gdy transfer czeka na decyzję. Przy pierwszym powiadomieniu macOS zapyta o zgodę.") }
            }
            .formStyle(.grouped)
            HStack { Spacer(); Button("Gotowe") { dismiss() }.keyboardShortcut(.defaultAction) }.padding([.horizontal, .bottom], 20)
        }
        .frame(width: 540, height: 560)
    }

    /// Wartość spoza listy (ustawiona inaczej) też musi mieć swoją pozycję.
    private var choices: [Int] { (Preferences.speedChoices + [prefs.speedLimit]).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }.sorted() }
}
