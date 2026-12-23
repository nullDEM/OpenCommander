import Darwin
import Foundation

/// Blokada doradcza (`flock`) na osobnym pliku, trzymana do zwolnienia obiektu. Znika razem z procesem, także po awarii.
final class FileLock {
    private let descriptor: Int32

    /// `nil`, gdy blokadę trzyma ktoś inny albo pliku nie da się utworzyć.
    init?(_ url: URL) {
        let fd = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return nil }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { close(fd); return nil }
        descriptor = fd
    }

    deinit { close(descriptor) }
}
