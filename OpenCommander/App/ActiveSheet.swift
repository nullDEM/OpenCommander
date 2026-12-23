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
    case importServers
    case transferOptions
    case serverBackups
    case leftovers(URL)
    case permissions([FileEntry])
    case selectPattern
    case checksums([URL])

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
        case .importServers: return "importServers"
        case .transferOptions: return "transferOptions"
        case .serverBackups: return "serverBackups"
        case .leftovers(let u): return "leftovers-\(u.absoluteString)"
        case .permissions(let e): return "permissions-\(e.first?.id ?? "")"
        case .selectPattern: return "selectPattern"
        case .checksums(let u): return "checksums-\(u.first?.path ?? "")"
        case .diskUsage(let u): return "disk-\(u.path)"
        case .archive(let u): return "archive-\(u.path)"
        case .newFolder: return "newFolder"
        case .rename(let e): return "rename-\(e.id)"
        }
    }
}
