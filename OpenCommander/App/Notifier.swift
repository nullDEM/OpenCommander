import AppKit
import OpenCommanderCore
import UserNotifications

/// Powiadomienia systemowe o zakończeniu dłuższej operacji i o pytaniu, na które czeka transfer — tylko gdy aplikacja jest w tle.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    /// Krótsze udane operacje nie zawracają głowy.
    nonisolated static let minimumDuration: TimeInterval = 10

    /// Treść powiadomienia albo `nil`, gdy nie ma o czym mówić (osobno od wysyłki, żeby dało się to sprawdzić).
    nonisolated static func content(for job: OperationCenter.Job, active: Bool) -> (title: String, body: String)? {
        guard !active, job.state.isFinished, job.state != .cancelled else { return nil }
        let title = job.operation.title
        switch job.state {
        case .completed: return job.elapsed() >= minimumDuration ? (tr("Gotowe"), title) : nil
        default: return (tr("Zakończono z błędami"), title + "\n" + (job.report?.summary ?? ""))
        }
    }

    /// Przy starcie, żeby działało też kliknięcie powiadomienia, które dopiero uruchamia aplikację. O zgodę tu nie pytamy.
    func install() { UNUserNotificationCenter.current().delegate = self }

    func finished(_ job: OperationCenter.Job) { if let c = Self.content(for: job, active: NSApp.isActive) { send(c.title, c.body) } }

    func question(_ job: OperationCenter.Job, _ conflict: Conflict) {
        guard !NSApp.isActive else { return }
        send(tr("Operacja czeka na decyzję"), tr("„\(conflict.source.lastPathComponent)” już istnieje w miejscu docelowym."))
    }

    private func send(_ title: String, _ body: String) {
        #if DEBUG
        if ProcessInfo.processInfo.environment.keys.contains(where: { $0.hasPrefix("OC_UI_") }) { return }   // samotest nie prosi o zgodę systemową
        #endif
        // Zgoda dopiero przy pierwszym powiadomieniu; odmowa = cisza (stan i tak widać na pasku operacji).
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let c = UNMutableNotificationContent()
            c.title = title; c.body = body; c.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { NSApp.activate(ignoringOtherApps: true) }
    }
}
