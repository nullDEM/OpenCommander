import Foundation
import UniformTypeIdentifiers

/// Szybkie filtry metadanych panelu (rodzaj, data modyfikacji, rozmiar) — działają na już wczytanych wpisach,
/// bez czytania zawartości plików.
public struct FilterCriteria: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Identifiable, Sendable {
        case any, folders, images, videos, audio, pdf, documents, code, archives
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .any: return tr("Każdy rodzaj")
            case .folders: return tr("Foldery")
            case .images: return tr("Obrazy")
            case .videos: return tr("Wideo")
            case .audio: return "Audio"
            case .pdf: return "PDF"
            case .documents: return tr("Dokumenty")
            case .code: return tr("Kod i tekst")
            case .archives: return tr("Archiwa")
            }
        }
    }
    public enum Age: Int, CaseIterable, Identifiable, Sendable {
        case any = 0, today = 1, week = 7, month = 30, year = 365
        public var id: Int { rawValue }
        public var title: String {
            switch self {
            case .any: return tr("Kiedykolwiek")
            case .today: return tr("Dziś")
            case .week: return tr("Ostatnie 7 dni")
            case .month: return tr("Ostatnie 30 dni")
            case .year: return tr("Ostatni rok")
            }
        }
    }
    public enum MinSize: Int64, CaseIterable, Identifiable, Sendable {
        case any = 0, kb100 = 100_000, mb1 = 1_000_000, mb100 = 100_000_000, gb1 = 1_000_000_000
        public var id: Int64 { rawValue }
        public var title: String {
            switch self {
            case .any: return tr("Dowolny rozmiar")
            case .kb100: return "> 100 KB"
            case .mb1: return "> 1 MB"
            case .mb100: return "> 100 MB"
            case .gb1: return "> 1 GB"
            }
        }
    }

    public var kind: Kind = .any
    public var age: Age = .any
    public var minSize: MinSize = .any
    public init(kind: Kind = .any, age: Age = .any, minSize: MinSize = .any) { self.kind = kind; self.age = age; self.minSize = minSize }

    public var isActive: Bool { kind != .any || age != .any || minSize != .any }

    public func apply(_ entries: [FileEntry], now: Date = Date(), calendar: Calendar = .current) -> [FileEntry] {
        guard isActive else { return entries }
        let since: Date? = {
            switch age {
            case .any: return nil
            case .today: return calendar.startOfDay(for: now)
            default: return now.addingTimeInterval(-Double(age.rawValue) * 86_400)
            }
        }()
        return entries.filter { e in
            if let since, (e.modificationDate ?? .distantPast) < since { return false }
            if minSize != .any, (e.size ?? -1) <= minSize.rawValue { return false }
            return Self.matches(kind, e)
        }
    }

    public static func matches(_ kind: Kind, _ e: FileEntry) -> Bool {
        let t = e.contentType
        func conforms(_ u: UTType) -> Bool { t?.conforms(to: u) ?? false }
        switch kind {
        case .any: return true
        case .folders: return e.isNavigable
        case .images: return conforms(.image)
        case .videos: return conforms(.movie) || conforms(.video)
        case .audio: return conforms(.audio)
        case .pdf: return conforms(.pdf)
        case .documents:
            return !e.isDirectory && (conforms(.pdf) || conforms(.rtf) || conforms(.presentation) || conforms(.spreadsheet)
                || ["doc", "docx", "pages", "odt", "numbers", "key", "xls", "xlsx", "ppt", "pptx", "epub"].contains(e.url.pathExtension.lowercased()))
        case .code: return !e.isDirectory && (conforms(.sourceCode) || conforms(.plainText) || conforms(.json) || conforms(.xml) || conforms(.script))
        case .archives: return !e.isDirectory && (conforms(.archive) || ArchiveTool.isArchive(e.url))
        }
    }
}
