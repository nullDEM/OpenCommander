import SwiftUI
import OpenCommanderCore

/// Mapa zajętości (treemap) wybranego folderu i lista największych plików. Skan tylko na żądanie, przerywalny.
struct DiskUsageSheet: View {
    let root: URL
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var result: DiskUsageResult?
    @State private var path: [DiskNode] = []
    @State private var scanned = 0
    @State private var failure: String?
    @State private var hovered: DiskNode?
    @State private var task: Task<Void, Never>?

    private var current: DiskNode? { path.last ?? result?.root }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Mapa zajętości").font(.headline)
                Spacer()
                if let r = result { Text("\(ProgressFormat.bytes(r.root.size)) · \(r.root.fileCount.formatted()) plików").foregroundStyle(.secondary) }
            }
            breadcrumb
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    if let node = current {
                        TreemapCanvas(node: node, hovered: $hovered) { child in
                            if child.isDirectory && !child.children.isEmpty { path.append(child) }
                        }
                    } else if let failure {
                        Text(failure).foregroundStyle(.red).multilineTextAlignment(.center).padding()
                    } else {
                        VStack(spacing: 8) {
                            ProgressView()
                            Text("Skanowanie… \(scanned.formatted()) elementów").foregroundStyle(.secondary).monospacedDigit()
                            Button("Przerwij") { task?.cancel() }
                        }
                    }
                }
                .frame(minWidth: 460, maxWidth: .infinity, minHeight: 380, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                largestFiles.frame(width: 280)
            }
            HStack {
                Text(hoverText).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                if let r = result, r.unreadableFolders > 0 {
                    Label("Nieczytelne foldery: \(r.unreadableFolders)", systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption)
                }
                Button("Zamknij") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(minWidth: 820, minHeight: 560)
        .onAppear(perform: scan)
        .onDisappear { task?.cancel() }
    }

    private var hoverText: String {
        guard let h = hovered else { return tr("Kliknij folder, aby wejść głębiej. Rozmiary logiczne plików; dowiązania i inne woluminy pominięte.") }
        return "\(h.name) — \(ProgressFormat.bytes(h.size))" + (h.isDirectory ? tr(" · \(h.fileCount.formatted()) plików") : "")
    }

    private var breadcrumb: some View {
        HStack(spacing: 4) {
            Button(root.lastPathComponent.isEmpty ? "/" : root.lastPathComponent) { path = [] }.buttonStyle(.link)
            ForEach(Array(path.enumerated()), id: \.element.id) { i, node in
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                Button(node.name) { path = Array(path.prefix(i + 1)) }.buttonStyle(.link)
            }
            Spacer()
            if !path.isEmpty { Button("W górę") { path.removeLast() }.keyboardShortcut(.upArrow, modifiers: .command) }
        }
        .font(.callout)
    }

    private var largestFiles: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Największe pliki").font(.subheadline.weight(.semibold))
            List(result?.largestFiles ?? [], id: \.url) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Text(relative(item.url)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                    }
                    Spacer()
                    Text(ProgressFormat.bytes(item.size)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                .contextMenu {
                    Button("Pokaż w panelu") { state.reveal(item.url); dismiss() }
                    Button("Pokaż w Finderze") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                }
                .onTapGesture(count: 2) { state.reveal(item.url); dismiss() }
            }
            .listStyle(.inset)
            Text("Dwuklik — pokaż plik w panelu (tam można go np. przenieść do Kosza).").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func relative(_ url: URL) -> String {
        let parent = url.deletingLastPathComponent().path
        return parent.hasPrefix(root.path) ? "." + parent.dropFirst(root.path.count) : parent
    }

    private func scan() {
        let url = root
        task = Task {
            do {
                result = try await DiskUsage.scan(url) { n in Task { @MainActor in scanned = n } }
            } catch is CancellationError {
                failure = tr("Przerwano skanowanie.")
            } catch {
                failure = tr("Nie udało się przeskanować: \(error.localizedDescription)")
            }
        }
    }
}

/// Rysunek mapy: dzieci bieżącego folderu (pole ∝ rozmiar), w folderach — ich zawartość o poziom niżej.
private struct TreemapCanvas: View {
    let node: DiskNode
    @Binding var hovered: DiskNode?
    let onOpen: (DiskNode) -> Void

    struct Tile { let node: DiskNode; let rect: CGRect; let depth: Int }

    private func tiles(in size: CGSize) -> [Tile] {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
        let top = node.children.filter { $0.size > 0 }
        var out: [Tile] = []
        for (child, rect) in zip(top, Treemap.layout(top.map { Double($0.size) }, in: bounds)) where rect.width > 1 && rect.height > 1 {
            out.append(Tile(node: child, rect: rect, depth: 0))
            let inner = rect.insetBy(dx: 2, dy: 2).offsetBy(dx: 0, dy: 8).insetBy(dx: 0, dy: 8)
            if child.isDirectory, inner.width > 24, inner.height > 24 {
                let kids = child.children.filter { $0.size > 0 }
                for (k, r) in zip(kids, Treemap.layout(kids.map { Double($0.size) }, in: inner)) where r.width > 2 && r.height > 2 {
                    out.append(Tile(node: k, rect: r, depth: 1))
                }
            }
        }
        return out
    }

    private static let palette: [Color] = [.blue, .teal, .indigo, .purple, .pink, .orange, .green, .cyan, .mint, .brown]

    var body: some View {
        GeometryReader { geo in
            let all = tiles(in: geo.size)
            Canvas { ctx, _ in
                var topIndex = -1
                for t in all {
                    if t.depth == 0 { topIndex += 1 }
                    let base = t.node.isAggregate ? Color.gray : Self.palette[max(topIndex, 0) % Self.palette.count]
                    let isHover = hovered === t.node
                    let path = Path(roundedRect: t.rect.insetBy(dx: 1, dy: 1), cornerRadius: t.depth == 0 ? 4 : 2)
                    let opacity = t.depth == 0 ? (t.node.isDirectory ? 0.28 : 0.55) : (t.node.isDirectory ? 0.45 : 0.6)
                    ctx.fill(path, with: .color(base.opacity(isHover ? min(opacity + 0.3, 1) : opacity)))
                    ctx.stroke(path, with: .color(.primary.opacity(isHover ? 0.8 : 0.15)), lineWidth: isHover ? 2 : 0.5)
                    if t.depth == 0, t.rect.width > 46, t.rect.height > 16 {
                        let label = Text(t.node.name + "  " + ProgressFormat.bytes(t.node.size)).font(.caption2.weight(.medium))
                        ctx.draw(label, in: t.rect.insetBy(dx: 4, dy: 2))
                    }
                }
            }
            .onContinuousHover { phase in
                switch phase {
                case .active(let pt):
                    hovered = all.last(where: { $0.depth == 0 && $0.rect.contains(pt) }).map(\.node)
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { tap in
                if let t = all.last(where: { $0.depth == 0 && $0.rect.contains(tap.location) }) { onOpen(t.node) }
            })
            .accessibilityElement()
            .accessibilityLabel("Mapa zajętości folderu \(node.name)")
            .accessibilityValue(node.children.prefix(5).map { "\($0.name): \(ProgressFormat.bytes($0.size))" }.joined(separator: ", "))
        }
    }
}
