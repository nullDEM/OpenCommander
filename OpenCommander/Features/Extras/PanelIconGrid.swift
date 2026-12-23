import SwiftUI
import QuickLookThumbnailing
import OpenCommanderCore

/// Widok ikon: siatka miniatur (zdjęcia, PDF, wideo… przez Quick Look; foldery i inne pliki — ikony).
/// Zaznaczanie jak w liście: klik, ⌘-klik, ⇧-klik; dwuklik / Return otwiera; strzałki przesuwają zaznaczenie; Spacja — Quick Look.
struct PanelIconGrid: View {
    let panel: PanelState
    let state: AppState
    var focus: FocusState<PanelSide?>.Binding
    @State private var quickLookURL: URL?
    @State private var anchor: Int?
    @State private var columns = 1

    static let cellWidth: CGFloat = 112
    static let spacing: CGFloat = 8

    var body: some View {
        let entries = panel.visibleEntries
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cellWidth, maximum: Self.cellWidth + 30), spacing: Self.spacing)],
                              spacing: Self.spacing) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            IconCell(entry: entry, selected: panel.selection.contains(entry.id), tags: panel.tags[entry.id] ?? [],
                                     folderSize: panel.folderSizes[entry.id], remote: panel.isRemote)
                                .id(entry.id)
                                .gesture(TapGesture().onEnded { click(index, entries) })
                                .simultaneousGesture(TapGesture(count: 2).onEnded { open([entry]) })
                                .contextMenu {
                                    PanelContextMenu(panel: panel, state: state, ids: targetIDs(entry), quickLookURL: $quickLookURL)
                                }
                        }
                    }
                    .padding(10)
                }
                .contentShape(Rectangle())
                .onTapGesture { panel.selection = []; state.active = panel.side; focus.wrappedValue = panel.side }
                .contextMenu { PanelContextMenu(panel: panel, state: state, ids: [], quickLookURL: $quickLookURL) }
                .focusable()
                .focusEffectDisabled()
                .focused(focus, equals: panel.side)
                .onKeyPress(.leftArrow) { move(-1, entries, proxy); return .handled }
                .onKeyPress(.rightArrow) { move(1, entries, proxy); return .handled }
                .onKeyPress(.upArrow) { move(-columns, entries, proxy); return .handled }
                .onKeyPress(.downArrow) { move(columns, entries, proxy); return .handled }
                .onKeyPress(.return) { open(panel.selectedEntries); return .handled }
                .onKeyPress(.space) { toggleQuickLook(); return .handled }
                .onAppear { columns = Self.columns(for: geo.size.width) }
                .onChange(of: geo.size.width) { _, w in columns = Self.columns(for: w) }
            }
        }
        .quickLookPreview($quickLookURL, in: (panel.isRemote || quickLookURL == nil) ? [] : panel.selectedEntries.map(\.url))
        .overlay { PanelEmptyOverlay(panel: panel) }
        .accessibilityLabel(panel.side == .left ? "Miniatury, panel lewy" : "Miniatury, panel prawy")
    }

    static func columns(for width: CGFloat) -> Int {
        max(1, Int((width - 20 + spacing) / (cellWidth + spacing)))
    }

    private func targetIDs(_ entry: FileEntry) -> Set<FileEntry.ID> {
        panel.selection.contains(entry.id) ? panel.selection : [entry.id]
    }

    private func click(_ index: Int, _ entries: [FileEntry]) {
        state.active = panel.side
        focus.wrappedValue = panel.side
        let id = entries[index].id
        let mods = NSEvent.modifierFlags
        if mods.contains(.command) {
            if panel.selection.contains(id) { panel.selection.remove(id) } else { panel.selection.insert(id) }
            anchor = index
        } else if mods.contains(.shift), let a = anchor, a < entries.count {
            panel.selection = Set(entries[min(a, index)...max(a, index)].map(\.id))
        } else {
            panel.selection = [id]
            anchor = index
        }
    }

    private func move(_ delta: Int, _ entries: [FileEntry], _ proxy: ScrollViewProxy) {
        guard !entries.isEmpty else { return }
        let current = entries.lastIndex { panel.selection.contains($0.id) }
        let next = current.map { min(max($0 + delta, 0), entries.count - 1) } ?? 0
        if NSEvent.modifierFlags.contains(.shift) {
            panel.selection.insert(entries[next].id)
        } else {
            panel.selection = [entries[next].id]
            anchor = next
        }
        proxy.scrollTo(entries[next].id)
    }

    private func open(_ list: [FileEntry]) {
        guard !list.isEmpty else { return }
        state.active = panel.side
        state.open(list, in: panel)
    }

    private func toggleQuickLook() {
        guard !panel.isRemote else { return }
        quickLookURL = quickLookURL == nil ? panel.selectedEntries.first?.url : nil
    }
}

/// Komórka siatki: miniatura (lub ikona), nazwa, rozmiar.
private struct IconCell: View {
    let entry: FileEntry
    let selected: Bool
    let tags: [String]
    let folderSize: Int64?
    let remote: Bool
    @State private var thumbnail: NSImage?
    @Environment(\.theme) private var theme
    @Environment(\.typeColors) private var typeColors

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit)
                        .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                } else {
                    Image(nsImage: IconCache.typeIcon(for: entry)).resizable().aspectRatio(contentMode: .fit).padding(6)
                }
            }
            .frame(width: 80, height: 72)
            HStack(spacing: 3) {
                if !tags.isEmpty { TagDots(tags: tags) }
                Text(entry.name).modifier(TypeColoredName(entry: entry, enabled: typeColors && !selected)).font(.caption).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
            }
            Text((entry.size ?? folderSize).map { ProgressFormat.bytes($0) } ?? " ")
                .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(width: PanelIconGrid.cellWidth - 8, height: 124)
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? theme.accent.opacity(0.28) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? theme.accent : .clear, lineWidth: 1))
        .opacity(entry.isHidden ? 0.6 : 1)
        .contentShape(Rectangle())
        .help(entry.name)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(entry.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .task(id: entry.id) { await loadThumbnail() }
    }

    private func loadThumbnail() async {
        thumbnail = nil
        guard !remote, entry.url.isFileURL, !entry.isNavigable || entry.isPackage else { return }
        if entry.isPackage { thumbnail = await IconCache.packageIcon(at: entry.url); return }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: entry.url, size: CGSize(width: 80, height: 72), scale: scale,
                                                   representationTypes: .thumbnail)
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request), !Task.isCancelled {
            thumbnail = rep.nsImage
        }
    }
}
