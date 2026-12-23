import OpenCommanderCore

enum ConnectionIcons {
    static func symbol(_ p: ConnectionProfile) -> String {
        p.isEncrypted ? "externaldrive.connected.to.line.below" : "externaldrive.badge.exclamationmark"
    }
    static func statusText(_ s: ConnectionManager.State) -> String {
        switch s {
        case .disconnected: return tr("rozłączono")
        case .connecting: return tr("łączenie…")
        case .connected: return tr("połączono")
        case .failed: return tr("błąd")
        }
    }
}
