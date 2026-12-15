import Foundation

/// Zajętość woluminu do paska w panelu bocznym.
public struct VolumeUsage: Equatable, Sendable {
    public enum Level: Sendable { case normal, low, critical }

    public let total: Int64
    public let free: Int64

    public init(total: Int64, free: Int64) { self.total = total; self.free = min(max(free, 0), total) }

    public var usedFraction: Double { total > 0 ? Double(total - free) / Double(total) : 0 }

    public var level: Level {
        guard total > 0 else { return .normal }
        let f = Double(free) / Double(total)
        return f < 0.05 ? .critical : f < 0.10 ? .low : .normal
    }

    /// Pyta system plików — wołać poza wątkiem głównym (odłączony udział sieciowy może długo nie odpowiadać).
    public static func read(at url: URL) -> VolumeUsage? {
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
              let total = v.volumeTotalCapacity, total > 0 else { return nil }
        // Ta sama miara wolnego miejsca co w pasku stanu panelu; gdy system jej nie podaje (np. obrazy dysków) — zwykła.
        let free = Locations.freeSpace(at: url).flatMap { $0 > 0 ? $0 : nil } ?? Int64(v.volumeAvailableCapacity ?? 0)
        return VolumeUsage(total: Int64(total), free: free)
    }
}
