import Foundation

/// Wstrzymanie operacji na plikach (pomysł za Strata Files, MIT). Silnik czeka przed każdym elementem, a kopiowanie
/// także w trakcie pliku (w wywołaniu zwrotnym `copyfile`). Anulowanie przerywa czekanie.
/// Wstrzymanie nie jest wznawianiem przerwanego transferu: po wznowieniu ta sama operacja po prostu biegnie dalej.
public final class PauseGate: @unchecked Sendable {
    private let lock = NSLock()
    private var paused = false
    public init() {}

    public var isPaused: Bool { lock.withLock { paused } }
    public func pause() { lock.withLock { paused = true } }
    public func resume() { lock.withLock { paused = false } }

    /// Czekanie w kodzie asynchronicznym (granice elementów). Wraca od razu po anulowaniu zadania.
    public func waitWhilePaused() async {
        while isPaused && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// Czekanie na wątku roboczym (w trakcie kopiowania pliku).
    func blockWhilePaused(isCancelled: () -> Bool) {
        while isPaused && !isCancelled() { usleep(50_000) }
    }
}
