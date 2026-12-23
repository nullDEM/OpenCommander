import AppKit
import OpenCommanderCore

/// Cofanie zmiany nazwy i przeniesienia, zaznaczanie według wzorca, sumy kontrolne, usługi systemowe.
extension AppState {
    static let maxUndoSteps = 20

    // MARK: - Cofnij

    func recordUndo(_ title: String, _ pairs: [(from: URL, to: URL)]) {
        guard !pairs.isEmpty else { return }
        Task {
            guard let step = await Task.detached(operation: { UndoStep.capture(title, pairs) }).value else { return }
            undoSteps.append(step)
            if undoSteps.count > Self.maxUndoSteps { undoSteps.removeFirst() }
        }
    }

    func recordUndo(for job: OperationCenter.Job) {
        guard job.operation.kind == .move, let results = job.report?.results else { return }
        recordUndo(tr("przeniesienie: \(Polish.items(job.report?.completedCount ?? 0))"), results.compactMap { r in
            if case .completed(let to?) = r.outcome { return (r.source, to) } else { return nil }
        })
    }

    var undoTitle: String { undoSteps.last.map { tr("Cofnij: \($0.title)") } ?? tr("Cofnij") }

    /// ⌘Z: w polu tekstowym cofa pisanie, poza nim — ostatnią zmianę nazwy lub przeniesienie.
    func undo() {
        if textFieldHasFocus { NSApp.sendAction(Selector(("undo:")), to: nil, from: nil); return }
        guard !isBusyWithDialog, let step = undoSteps.popLast() else { NSSound.beep(); return }
        let journal = self.journal
        Task {
            let r = await Task.detached { step.run(journal: journal) }.value
            if let retry = r.retry { undoSteps.append(retry) }   // np. odłączony dysk: krok nie przepada po nieudanej próbie
            recordHistory(undoHistoryTitle(step), names: step.moves.map(\.original.lastPathComponent), source: step.moves.first?.current.deletingLastPathComponent(),
                          destination: step.moves.first?.original.deletingLastPathComponent(),
                          result: r.failures.isEmpty ? tr("cofnięto") : tr("cofnięto: \(r.restored.count), pominięto: \(r.failures.count)"), ok: r.failures.isEmpty)
            refreshAll()
            for p in [left, right] {
                let here = r.restored.filter { $0.deletingLastPathComponent().path == p.location.path }
                if !here.isEmpty { p.reload(selecting: here) }
            }
            if !r.failures.isEmpty { alertMessage = tr("Nie wszystko dało się cofnąć:") + "\n" + r.failures.prefix(8).joined(separator: "\n")
                + (r.retry == nil ? "" : "\n\n" + tr("Gdy usuniesz przeszkodę, możesz użyć Cofnij jeszcze raz.")) }
        }
    }

    private func undoHistoryTitle(_ step: UndoStep) -> String { tr("Cofnięcie: \(step.title)") }

    // MARK: - Zaznaczanie i sumy

    func requestPattern() { if !isBusyWithDialog { sheet = .selectPattern } }

    func requestChecksums() {
        let files = activePanel.selectedEntries.filter { !$0.isDirectory && $0.url.isFileURL }.map(\.url)
        if !files.isEmpty { sheet = .checksums(files) }
    }

    // MARK: - Otwieranie z zewnątrz (Usługi, Skróty, „Otwórz za pomocą”)

    /// Folder otwiera w aktywnym panelu, plik — pokazuje w jego folderze.
    func openExternally(_ urls: [URL]) {
        guard let url = urls.first(where: \.isFileURL) else { return }
        Task {
            let isFolder = await Task.detached { (try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])).map { $0.isDirectory == true && $0.isPackage != true } }.value
            guard let isFolder else { alertMessage = tr("Nie znaleziono „\(url.lastPathComponent)”."); return }
            if isFolder { activePanel.navigate(to: PathSpelling.standardized(url)) } else { reveal(PathSpelling.standardized(url)) }
        }
        NSApp.activate(ignoringOtherApps: true)
        for w in NSApp.windows where w.identifier?.rawValue.contains("main") == true { w.makeKeyAndOrderFront(nil) }
    }
}
