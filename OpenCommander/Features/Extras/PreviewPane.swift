import SwiftUI
import Quartz
import PDFKit
import ImageIO
import UniformTypeIdentifiers
import OpenCommanderCore

/// Panel podglądu na żywo (F3): podąża za zaznaczeniem aktywnego panelu.
/// Tekst i kod — z prostym kolorowaniem składni, Markdown — sformatowany, reszta (zdjęcia, PDF, wideo, dokumenty
/// pakietu Office) — przez systemowy Quick Look. Pliki są czytane w tle, z limitem rozmiaru.
struct PreviewPane: View {
    let state: AppState
    @State private var content: Content = .none

    enum Content: Equatable {
        case none, message(String), markdown(id: String, String), code(id: String, AttributedString), image(id: String, NSImage), pdf(URL), quickLook(URL)
        static func == (a: Content, b: Content) -> Bool {
            switch (a, b) {
            case (.none, .none): return true
            case let (.message(x), .message(y)): return x == y
            case let (.markdown(x, _), .markdown(y, _)), let (.code(x, _), .code(y, _)), let (.image(x, _), .image(y, _)): return x == y
            case let (.pdf(x), .pdf(y)), let (.quickLook(x), .quickLook(y)): return x == y
            default: return false
            }
        }
    }

    private var panel: PanelState { state.activePanel }
    private var entry: FileEntry? { panel.selectedEntries.first }

    static let textLimit = 400_000
    static let textExtensions: Set<String> = ["md", "markdown", "txt", "log", "csv", "json", "yaml", "yml", "xml", "plist", "toml",
                                              "ini", "conf", "swift", "js", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "c", "h",
                                              "m", "mm", "cpp", "hpp", "java", "kt", "sh", "zsh", "bash", "css", "scss", "html",
                                              "sql", "php", "lua", "r", "pl", "gradle", "dockerfile", "makefile", "env"]

    var body: some View {
        Group {
            switch content {
            case .none: placeholder(tr("Zaznacz plik, aby zobaczyć podgląd."), icon: "eye")
            case .message(let m): placeholder(m, icon: "eye.slash")
            case .markdown(_, let text): scrolling { MarkdownText(source: text) }
            case .code(_, let text): scrolling { Text(text).font(.system(.caption, design: .monospaced)) }
            case .image(_, let img):
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit).padding(10)
            case .pdf(let url): PDFPreview(url: url)
            case .quickLook(let url): QuickLookView(url: url)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panelBackground(opaque: true)   // bez przezroczystości panelu bocznego — tekst ma pełny kontrast
        .task(id: entry?.id ?? "") { await load() }
        .accessibilityLabel("Podgląd pliku")
    }

    /// Obraz zmniejszony przy dekodowaniu (duże zdjęcia nie trafiają do pamięci w pełnej rozdzielczości).
    nonisolated static func downsampled(_ url: URL, max: Int) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: max,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    private func scrolling(@ViewBuilder _ text: () -> some View) -> some View {
        ScrollView([.vertical, .horizontal]) {
            text().textSelection(.enabled).padding(10).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func placeholder(_ text: String, icon: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.largeTitle).foregroundStyle(.tertiary)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding()
    }

    private func load() async {
        guard let e = entry else { content = .none; return }
        if e.url.isRemoteLocation { content = .message(tr("Podgląd plików z serwera jest niedostępny — skopiuj plik na dysk (F5).")); return }
        if e.isNavigable { content = .message(tr("„\(e.name)” to folder.")); return }
        let ext = e.url.pathExtension.lowercased()
        if e.contentType?.conforms(to: .pdf) == true { content = .pdf(e.url); return }
        if e.contentType?.conforms(to: .image) == true {
            let url = e.url, id = e.id
            let img = await Task.detached(priority: .userInitiated) { Self.downsampled(url, max: 1600) }.value
            guard !Task.isCancelled else { return }
            content = img.map { .image(id: id, $0) } ?? .quickLook(url)
            return
        }
        let isText = Self.textExtensions.contains(ext)
            || (e.contentType.map { $0.conforms(to: .sourceCode) || $0.conforms(to: .plainText) || $0.conforms(to: .json) } ?? false)
        guard isText, (e.size ?? 0) <= Int64(Self.textLimit) else { content = .quickLook(e.url); return }
        let url = e.url, id = e.id
        let markdown = ext == "md" || ext == "markdown"
        // Kolorowanie dużego pliku trwa ułamek sekundy, więc też dzieje się w tle — nie przy każdym przeliczeniu widoku.
        let loaded = await Task.detached(priority: .userInitiated) { () -> Content? in
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.contains(0),
                  let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
            return markdown ? .markdown(id: id, text) : .code(id: id, SyntaxHighlighter.highlight(text))
        }.value
        guard !Task.isCancelled else { return }
        content = loaded ?? .quickLook(url)
    }
}

/// `QLPreviewView` z AppKit — ten sam podgląd co Quick Look, osadzony w panelu.
private struct QuickLookView: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let v = QLPreviewView(frame: .zero, style: .normal)!
        v.autostarts = true
        v.shouldCloseWithWindow = false
        return v
    }
    func updateNSView(_ v: QLPreviewView, context: Context) {
        if (v.previewItem as? NSURL) as URL? != url { v.previewItem = url as NSURL }
    }
    static func dismantleNSView(_ v: QLPreviewView, coordinator: ()) { v.close() }
}

/// PDF w procesie aplikacji (PDFKit): przewijanie stron, dopasowanie do szerokości.
private struct PDFPreview: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        return v
    }
    func updateNSView(_ v: PDFView, context: Context) {
        guard v.document?.documentURL != url else { return }
        let target = url
        Task.detached(priority: .userInitiated) {
            let doc = PDFDocument(url: target)
            await MainActor.run { if v.document?.documentURL != target { v.document = doc } }
        }
    }
}

/// Prosty Markdown: nagłówki, listy, cytaty, bloki kodu; formatowanie w linii (pogrubienie, kursywa, kod, linki) przez Foundation.
private struct MarkdownText: View {
    let source: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in block }
        }
    }

    private var blocks: [AnyView] {
        var out: [AnyView] = []
        var code: [String]? = nil
        for line in source.components(separatedBy: "\n").prefix(4000) {
            if line.hasPrefix("```") {
                if let c = code {
                    out.append(AnyView(Text(c.joined(separator: "\n")).font(.system(.caption, design: .monospaced))
                        .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))))
                    code = nil
                } else { code = [] }
                continue
            }
            if code != nil { code!.append(line); continue }
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            if let level = t.prefix(while: { $0 == "#" }).count as Int?, level > 0, level <= 6, t.dropFirst(level).hasPrefix(" ") {
                let font: Font = level == 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline
                out.append(AnyView(Text(inline(String(t.dropFirst(level + 1)))).font(font).padding(.top, 4)))
            } else if t.hasPrefix("- ") || t.hasPrefix("* ") || t.hasPrefix("+ ") {
                out.append(AnyView(HStack(alignment: .firstTextBaseline, spacing: 6) { Text("•"); Text(inline(String(t.dropFirst(2)))) }))
            } else if t.hasPrefix(">") {
                out.append(AnyView(Text(inline(String(t.dropFirst().trimmingCharacters(in: .whitespaces)))).italic()
                    .foregroundStyle(.secondary).padding(.leading, 8)
                    .overlay(alignment: .leading) { Rectangle().fill(Color.secondary.opacity(0.4)).frame(width: 2) }))
            } else {
                out.append(AnyView(Text(inline(t))))
            }
        }
        if let c = code { out.append(AnyView(Text(c.joined(separator: "\n")).font(.system(.caption, design: .monospaced)))) }
        return out
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// Kolorowanie składni wspólne dla popularnych języków: komentarze, napisy, liczby, słowa kluczowe.
enum SyntaxHighlighter {
    static let keywords: Set<String> = [
        "func", "let", "var", "if", "else", "for", "while", "return", "import", "struct", "class", "enum", "case", "switch",
        "guard", "in", "init", "self", "nil", "true", "false", "public", "private", "static", "protocol", "extension", "async",
        "await", "try", "throw", "throws", "catch", "do", "def", "elif", "None", "True", "False", "from", "as", "with", "pass",
        "function", "const", "new", "this", "null", "undefined", "export", "default", "interface", "type", "void", "int",
        "char", "float", "double", "bool", "include", "define", "package", "fn", "pub", "mut", "impl", "use", "match", "where",
        "break", "continue", "lambda", "yield", "select", "insert", "update", "delete", "where", "and", "or", "not",
    ]

    static func highlight(_ text: String) -> AttributedString {
        let limited = text.count > PreviewPane.textLimit ? String(text.prefix(PreviewPane.textLimit)) : text
        var out = AttributedString()
        let chars = Array(limited)
        var i = 0
        var plain = ""
        func flush() { if !plain.isEmpty { out += AttributedString(plain); plain = "" } }
        func add(_ s: String, _ color: NSColor) {
            flush()
            var a = AttributedString(s)
            a.foregroundColor = Color(nsColor: color)      // SwiftUI
            a.appKit.foregroundColor = color               // zaznaczalny tekst na macOS rysuje AppKit
            out += a
        }
        while i < chars.count {
            let c = chars[i]
            // Komentarze: // … , # … (na początku słowa), /* … */
            if c == "/" && i + 1 < chars.count && chars[i + 1] == "/" || c == "#" && (i == 0 || chars[i - 1].isWhitespace) {
                var j = i; while j < chars.count && chars[j] != "\n" { j += 1 }
                add(String(chars[i..<j]), .systemGray); i = j; continue
            }
            if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                var j = i + 2; while j + 1 < chars.count && !(chars[j] == "*" && chars[j + 1] == "/") { j += 1 }
                j = min(j + 2, chars.count); add(String(chars[i..<j]), .systemGray); i = j; continue
            }
            if c == "\"" || c == "'" || c == "`" {
                var j = i + 1
                while j < chars.count && chars[j] != c && chars[j] != "\n" { if chars[j] == "\\" { j += 1 }; j += 1 }
                j = min(j + 1, chars.count); add(String(chars[i..<j]), .systemRed); i = j; continue
            }
            if c.isNumber && (i == 0 || !(chars[i - 1].isLetter || chars[i - 1] == "_")) {
                var j = i; while j < chars.count && (chars[j].isHexDigit || chars[j] == "." || chars[j] == "x" || chars[j] == "_") { j += 1 }
                add(String(chars[i..<j]), .systemBlue); i = j; continue
            }
            if c.isLetter || c == "_" {
                var j = i; while j < chars.count && (chars[j].isLetter || chars[j].isNumber || chars[j] == "_") { j += 1 }
                let word = String(chars[i..<j])
                if keywords.contains(word) { add(word, .systemPurple) } else { plain += word }
                i = j; continue
            }
            plain.append(c); i += 1
        }
        flush()
        return out
    }
}
