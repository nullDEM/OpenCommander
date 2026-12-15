import Foundation
import OpenCommanderCore

enum ActiveSheet: Identifiable {
    case newFolder
    case rename(FileEntry)
    case saveWorkspace
    case batchRename([FileEntry])
    case compareFolders
    case duplicates(URL)
    case connections
    case editConnection(ConnectionProfile?)
    case trustedHosts
    case palette
    case diskUsage(URL)
    case archive(URL)
    case history
    case importKnownHosts

    var id: String {
        switch self {
        case .saveWorkspace: return "saveWorkspace"
        case .batchRename: return "batchRename"
        case .compareFolders: return "compare"
        case .duplicates(let u): return "dups-\(u.path)"
        case .connections: return "connections"
        case .editConnection(let p): return "edit-\(p?.id.uuidString ?? "new")"
        case .trustedHosts: return "trustedHosts"
        case .palette: return "palette"
        case .history: return "history"
        case .importKnownHosts: return "importKnownHosts"
        case .diskUsage(let u): return "disk-\(u.path)"
        case .archive(let u): return "archive-\(u.path)"
        case .newFolder: return "newFolder"
        case .rename(let e): return "rename-\(e.id)"
        }
    }
}
