import SwiftUI
import OpenCommanderCore

struct SidebarView: View {
    let state: AppState
    /// Gdy włączone w ustawieniach dostępności, stan połączenia nie może być przekazany samym kolorem kropki.
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    /// Standardowe foldery użytkownika nie zmieniają się w trakcie działania — liczymy raz, nie przy każdym odczycie w `body`.
    private static let standardPlaces = Locations.standard()
    private var places: [(String, String, URL)] { Self.standardPlaces }

    /// Kandydaci do podświetlenia w kolejności pierwszeństwa: ulubione, miejsca, woluminy.
    private var candidates: [(id: String, url: URL)] {
        state.favorites.map { ("fav:" + $0.path, $0) }
        + places.map { ("place:" + $0.2.path, $0.2) }
        + state.volumes.map { ("vol:" + $0.url.path, $0.url) }
    }

    /// Pozycja odpowiadająca aktywnemu panelowi: najdłuższy pasujący prefiks; przy remisie wygrywa wcześniejsza sekcja.
    private var currentSelection: String? {
        if let r = state.activePanel.location.remoteLocation { return "conn:" + r.connectionID.uuidString }
        if state.isTrash(state.activePanel) { return "trash" }
        let path = state.activePanel.location.path
        let matching = candidates.filter { VolumeEjector.isInside(path, volume: $0.url.path) }
        let best = matching.map { $0.url.path.count }.max()
        return matching.first { $0.url.path.count == best }?.id
    }

    var body: some View {
        List(selection: Binding<String?>(
            get: { currentSelection },
            set: { id in
                guard let id else { return }
                if id == "trash" { state.openTrash(); return }
                if id.hasPrefix("conn:") {
                    if let uuid = UUID(uuidString: String(id.dropFirst("conn:".count))) { state.openConnection(uuid) }
                    return
                }
                if id.hasPrefix("ws:") {
                    if let w = state.workspaces.first(where: { "ws:" + $0.id.uuidString == id }) { state.applyWorkspace(w) }
                    return
                }
                guard let url = candidates.first(where: { $0.id == id })?.url ?? recentURL(id) else { return }
                if id.hasPrefix("vol:") {
                    // Dyski i woluminy otwierają się w prawym panelu (a gdy jest ukryty — w widocznym).
                    state.openVolume(url)
                } else {
                    state.activePanel.navigate(to: url)
                }
            }
        )) {
            if !state.favorites.isEmpty {
                Section(header: SidebarHeader(title: "Ulubione")) {
                    ForEach(state.favorites, id: \.path) { url in
                        let exists = state.availableFavorites.contains(url.path)
                        Label(url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent, systemImage: "star.fill")
                            .foregroundStyle(exists ? .primary : .secondary)
                            .lineLimit(1).truncationMode(.middle)
                            .tag("fav:" + url.path)
                            .help(exists ? url.path : "\(url.path) — folder niedostępny")
                    }
                }
            }
            if !state.workspaces.isEmpty {
                Section(header: SidebarHeader(title: "Przestrzenie")) {
                    ForEach(state.workspaces) { w in
                        Label(w.name, systemImage: "rectangle.split.2x1")
                            .lineLimit(1).tag("ws:" + w.id.uuidString)
                            .help("Karty i lokalizacje obu paneli: \(w.left.count) + \(w.right.count)")
                    }
                }
            }
            Section(header: SidebarHeader(title: "Miejsca")) {
                ForEach(places, id: \.2) { title, icon, url in
                    Label(title, systemImage: icon).tag("place:" + url.path).help(url.path)
                }
                Label("Kosz", systemImage: "trash").tag("trash")
                    .help("Elementy przeniesione do Kosza. Te wyrzucone z OpenCommandera można odłożyć z powrotem.")
            }
            Section {
                ForEach(state.connections.profiles) { p in
                    let st = state.connections.state(p.id)
                    HStack(spacing: 4) {
                        Label {
                            Text(p.name).lineLimit(1).truncationMode(.middle)
                        } icon: {
                            Image(systemName: ConnectionIcons.symbol(p)).foregroundStyle(p.color.style)
                        }
                        Spacer(minLength: 4)
                        statusIndicator(st)
                    }
                    .tag("conn:" + p.id.uuidString)
                    .help("\(p.proto.title) · \(p.displayAddress) — \(ConnectionIcons.statusText(st))")
                }
            } header: {
                HStack {
                    SidebarHeader(title: "Połączenia")
                    Spacer()
                    Button { state.sheet = .connections } label: { Image(systemName: "gearshape") }
                        .buttonStyle(.borderless).help("Menedżer połączeń").accessibilityLabel("Menedżer połączeń")
                    Button { state.sheet = .editConnection(nil) } label: { Image(systemName: "plus") }
                        .buttonStyle(.borderless).help("Nowe połączenie").accessibilityLabel("Nowe połączenie")
                }
            }
            Section(header: SidebarHeader(title: "Woluminy")) {
                ForEach(state.volumes) { volume in
                    HStack(spacing: 4) {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(volume.name).lineLimit(1).truncationMode(.middle)
                                if let usage = state.volumeUsage[volume.id] { VolumeUsageBar(usage: usage) }
                            }
                        } icon: {
                            Image(systemName: volume.isInternal ? "internaldrive" : "externaldrive")
                        }
                        Spacer(minLength: 4)
                        if state.ejecting.contains(volume.id) {
                            ProgressView().controlSize(.small).accessibilityLabel("Wysuwanie")
                        } else if volume.canEject {
                            Button { state.eject(volume) } label: { Image(systemName: "eject.fill") }
                                .buttonStyle(.borderless)
                                .help("Wysuń „\(volume.name)”")
                                .accessibilityLabel("Wysuń \(volume.name)")
                        }
                    }
                    .tag("vol:" + volume.url.path)
                    .help(volume.url.path + (state.volumeUsage[volume.id].map { "\nWolne: \(ProgressFormat.bytes($0.free)) z \(ProgressFormat.bytes($0.total))" } ?? ""))
                }
            }
            if !state.recents.isEmpty {
                Section(header: SidebarHeader(title: "Ostatnie")) {
                    ForEach(state.recents.prefix(8), id: \.path) { url in
                        Label(url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent, systemImage: "clock")
                            .lineLimit(1).truncationMode(.middle)
                            .tag("recent:" + url.path).help(url.path)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .themedSidebar()
        // Jedno menu dla całej listy zamiast `.contextMenu` na każdym wierszu: prawy klik poza wierszem (pusty obszar,
        // nagłówek sekcji) dawał w SwiftUI `Row index -1 out of row range`; tu dostaje po prostu pusty zbiór.
        .contextMenu(forSelectionType: String.self) { ids in rowMenu(ids) }
        .accessibilityLabel("Pasek boczny: ulubione, miejsca, woluminy i ostatnie lokalizacje")
    }

    /// Kropka w kolorze stanu; przy „Rozróżniaj bez użycia koloru” — symbol o innym kształcie dla każdego stanu.
    @ViewBuilder
    private func statusIndicator(_ s: ConnectionManager.State) -> some View {
        if differentiateWithoutColor {
            Image(systemName: statusSymbol(s)).font(.caption2).foregroundStyle(statusColor(s))
                .accessibilityLabel(ConnectionIcons.statusText(s))
        } else {
            Circle().fill(statusColor(s)).frame(width: 7, height: 7)
                .accessibilityLabel(ConnectionIcons.statusText(s))
        }
    }

    private func statusSymbol(_ s: ConnectionManager.State) -> String {
        switch s {
        case .connected: return "checkmark.circle.fill"
        case .connecting: return "ellipsis.circle.fill"
        case .failed: return "exclamationmark.circle.fill"
        case .disconnected: return "circle"
        }
    }

    private func statusColor(_ s: ConnectionManager.State) -> Color {
        switch s {
        case .connected: return .green
        case .connecting: return .yellow
        case .failed: return .red
        case .disconnected: return .secondary.opacity(0.4)
        }
    }

    private func recentURL(_ id: String) -> URL? {
        id.hasPrefix("recent:") ? URL(fileURLWithPath: String(id.dropFirst("recent:".count)), isDirectory: true) : nil
    }

    @ViewBuilder
    private func rowMenu(_ ids: Set<String>) -> some View {
        if ids.count == 1, let id = ids.first {
            if id.hasPrefix("fav:") || id.hasPrefix("place:") || id.hasPrefix("recent:") {
                if let url = candidates.first(where: { $0.id == id })?.url ?? recentURL(id) { favoriteButton(url) }
            } else if id.hasPrefix("ws:") {
                if let w = state.workspaces.first(where: { "ws:" + $0.id.uuidString == id }) {
                    Button("Usuń przestrzeń", role: .destructive) { state.deleteWorkspace(w) }
                }
            } else if id.hasPrefix("conn:") {
                if let p = state.connections.profiles.first(where: { "conn:" + $0.id.uuidString == id }) {
                    if state.connections.state(p.id) == .connected { Button("Rozłącz") { state.disconnect(p.id) } }
                    else { Button("Połącz") { state.openConnection(p.id) } }
                    Button("Edytuj…") { state.sheet = .editConnection(p) }
                }
            } else if id.hasPrefix("vol:") {
                if let v = state.volumes.first(where: { "vol:" + $0.url.path == id }), v.canEject {
                    Button("Wysuń „\(v.name)”") { state.eject(v) }
                }
            }
        }
    }

    @ViewBuilder
    private func favoriteButton(_ url: URL) -> some View {
        if state.isFavorite(url) {
            Button("Usuń z ulubionych") { state.removeFavorite(url) }
        } else {
            Button("Dodaj do ulubionych") { state.addFavorite(url) }
        }
    }
}

/// Nagłówek sekcji; na kolorowym tle motywu systemowy szary jest za słaby, więc dostaje mocniejszy kolor.
private struct SidebarHeader: View {
    let title: String
    @Environment(\.theme) private var theme

    var body: some View {
        if theme.palette == nil { Text(title) } else { Text(title).foregroundStyle(Color.primary.opacity(0.7)) }
    }
}
