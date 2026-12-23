import AppKit
import OpenCommanderCore
import UniformTypeIdentifiers

/// Element z serwera przeciągany z listy. W aplikacji działa jak dotąd (adres elementu), a dla Findera jest obietnicą pliku:
/// pobieranie zaczyna się dopiero po upuszczeniu.
final class RemoteFilePromise: NSFilePromiseProvider, NSFilePromiseProviderDelegate {
    private var url = URL(fileURLWithPath: "/", isDirectory: true)
    private var name = ""
    private var internalType = NSPasteboard.PasteboardType("")
    private weak var state: AppState?

    convenience init(entry: FileEntry, internalType: NSPasteboard.PasteboardType, state: AppState) {
        self.init()
        fileType = (entry.isDirectory ? UTType.folder : (entry.contentType ?? .data)).identifier
        url = entry.url; name = entry.name; self.internalType = internalType; self.state = state
        delegate = self
    }

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] { super.writableTypes(for: pasteboard) + [internalType] }
    override func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions {
        type == internalType ? [] : super.writingOptions(forType: type, pasteboard: pasteboard)
    }
    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        type == internalType ? url.absoluteString : super.pasteboardPropertyList(forType: type)
    }

    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { name }
    func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { .main }   // tylko dodaje zadanie do kolejki
    func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo target: URL, completionHandler: @escaping (Error?) -> Void) {
        MainActor.assumeIsolated {
            guard let state else { completionHandler(CocoaError(.userCancelled)); return }
            state.fulfilPromise(url, at: target, completion: completionHandler)
        }
    }
}
