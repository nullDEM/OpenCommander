import Foundation

/// Wspólny limit prędkości transferów z serwerami (suma wszystkich połączeń). `nil` = bez limitu.
public final class TransferLimiter: @unchecked Sendable {
    public static let shared = TransferLimiter()
    private let lock = NSLock()
    private var rate: Int64?
    /// Chwila (czas systemowy), do której „wykupione” są już przesłane bajty.
    private var paidUntil: TimeInterval = 0
    /// Tyle zaległości wolno nadrobić po przestoju — bez tego po pauzie limit chwilowo by nie działał.
    private static let burst: TimeInterval = 0.25

    public init(bytesPerSecond: Int64? = nil) { rate = bytesPerSecond }

    public var bytesPerSecond: Int64? {
        get { lock.withLock { rate } }
        set { lock.withLock { rate = newValue.flatMap { $0 > 0 ? $0 : nil }; paidUntil = 0 } }
    }

    /// Dolicza `bytes` i zwraca, ile sekund trzeba odczekać, żeby zmieścić się w limicie.
    func reserve(_ bytes: Int, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        lock.withLock {
            guard let rate, bytes > 0 else { return 0 }
            paidUntil = max(paidUntil, now - Self.burst) + Double(bytes) / Double(rate)
            return max(0, paidUntil - now)
        }
    }

    public func wait(_ bytes: Int) async throws {
        let delay = reserve(bytes)
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
    }

    /// Wersja dla bibliotek z wywołaniami zwrotnymi na własnym wątku (libcurl, URLSession) — nigdy na wątku puli współbieżności.
    public func block(_ bytes: Int, isCancelled: () -> Bool = { false }) {
        var left = reserve(bytes)
        while left > 0, !isCancelled() { Thread.sleep(forTimeInterval: min(left, 0.1)); left -= 0.1 }
    }
}
