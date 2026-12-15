import Foundation

/// Skala pasków w kolumnie Rozmiar: największy widoczny element = pełny pasek, reszta proporcjonalnie (liniowo).
public struct SizeScale: Equatable, Sendable {
    public let largest: Int64

    public init(largest: Int64) { self.largest = largest }

    public init(entries: [FileEntry], folderSizes: [FileEntry.ID: Int64]) {
        var top: Int64 = 0
        for e in entries {
            // Słownik pytamy tylko o foldery — pliki mają rozmiar we wpisie (szybko także przy 50 tys. wpisów).
            if let s = e.size { if s > top { top = s } }
            else if !folderSizes.isEmpty, let s = folderSizes[e.id], s > top { top = s }
        }
        largest = top
    }

    /// 0…1; nieznany lub zerowy rozmiar nie ma paska.
    public func fraction(_ size: Int64?) -> Double {
        guard let size, size > 0, largest > 0 else { return 0 }
        return min(1, Double(size) / Double(largest))
    }
}
