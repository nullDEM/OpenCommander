import Darwin
import Foundation

/// Przeniesienie/zmiana nazwy w obrębie woluminu, które **nigdy nie nadpisuje**: `renamex_np(RENAME_EXCL)` sprawdza
/// cel i przenosi w jednym kroku jądra, więc element, który pojawił się pod nazwą docelową po naszym sprawdzeniu,
/// nie zostanie zastąpiony (`FileManager.moveItem` sprawdza i przenosi osobno). Pomysł za Strata Files (MIT).
public enum SafeRename {
    /// Rzuca błąd POSIX (`EEXIST` → `OperationError.nameExists` po `OperationError.map`), gdy cel istnieje.
    /// Na systemach plików bez `RENAME_EXCL` (oraz między woluminami) — dotychczasowe `FileManager.moveItem`.
    public static func move(_ source: URL, to destination: URL) throws {
        let result = source.withUnsafeFileSystemRepresentation { src in
            destination.withUnsafeFileSystemRepresentation { dst -> Int32 in
                guard let src, let dst else { errno = EINVAL; return -1 }
                return renamex_np(src, dst, UInt32(RENAME_EXCL))
            }
        }
        if result == 0 { return }
        let code = errno
        if code == ENOTSUP || code == EXDEV {
            try FileManager.default.moveItem(at: source, to: destination)
            return
        }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code),
                      userInfo: [NSFilePathErrorKey: source.path, NSURLErrorKey: source])
    }
}
