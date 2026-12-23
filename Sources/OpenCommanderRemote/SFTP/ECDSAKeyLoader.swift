import Foundation
import CryptoKit
import Security
import OpenCommanderCore

/// Wczytuje klucze prywatne ECDSA (P-256, P-384, P-521) do logowania SFTP.
///
/// Kryptografia nie jest tu implementowana: odczytujemy wyłącznie strukturę pliku, a klucz tworzy swift-crypto
/// (zaszyfrowany PKCS#8 odszyfrowuje systemowy Security.framework).
/// - OpenSSH (`BEGIN OPENSSH PRIVATE KEY`) bez szyfrowania. Zaszyfrowanych kluczy ECDSA w tym formacie nie obsługujemy
///   (biblioteka SSH nie udostępnia odszyfrowania dla tego typu) — komunikat podpowiada konwersję.
/// - PEM: `BEGIN EC PRIVATE KEY` (SEC1) i `BEGIN PRIVATE KEY` (PKCS#8) bez szyfrowania;
///   `BEGIN ENCRYPTED PRIVATE KEY` (PKCS#8 z hasłem) — tylko w wariantach, które odszyfrowuje macOS (`SecItemImport`:
///   3DES); szyfrowania AES w PKCS#8 system nie odczytuje, a własnej kryptografii nie dopisujemy.
enum ECDSAKeyLoader {
    enum Key {
        case p256(P256.Signing.PrivateKey)
        case p384(P384.Signing.PrivateKey)
        case p521(P521.Signing.PrivateKey)
    }

    static let encryptedOpenSSHMessage = tr("zaszyfrowane hasłem klucze ECDSA w formacie OpenSSH nie są obsługiwane. Użyj klucza Ed25519 (może mieć hasło) albo RSA.")

    /// `nil` — to nie jest klucz ECDSA (wołający próbuje innych typów).
    static func load(_ text: String, passphrase: String?) throws -> Key? {
        if text.contains("BEGIN OPENSSH PRIVATE KEY") { return try openSSH(text) }
        if text.contains("BEGIN ENCRYPTED PRIVATE KEY") { return try encryptedPKCS8(text, passphrase: passphrase) }
        if text.contains("BEGIN EC PRIVATE KEY") {
            if text.contains("Proc-Type: 4,ENCRYPTED") {
                throw NetworkError.unsupported(tr("zaszyfrowany hasłem klucz ECDSA w starym formacie PEM. Użyj klucza Ed25519 (może mieć hasło) albo RSA."))
            }
            return try pem(text)
        }
        if text.contains("BEGIN PRIVATE KEY") { return try? pem(text) }   // PKCS#8 może też zawierać RSA/Ed25519
        return nil
    }

    // MARK: PEM

    /// `openssl ecparam -genkey` zapisuje przed kluczem blok `EC PARAMETERS`; CryptoKit czyta tylko pierwszy blok pliku.
    private static func pem(_ file: String) throws -> Key {
        let text = file.range(of: "-----BEGIN EC PRIVATE KEY-----").map { String(file[$0.lowerBound...]) } ?? file
        if let k = try? P256.Signing.PrivateKey(pemRepresentation: text) { return .p256(k) }
        if let k = try? P384.Signing.PrivateKey(pemRepresentation: text) { return .p384(k) }
        if let k = try? P521.Signing.PrivateKey(pemRepresentation: text) { return .p521(k) }
        throw NetworkError.invalidProfile(tr("nie można odczytać klucza ECDSA (PEM)."))
    }

    private static func encryptedPKCS8(_ text: String, passphrase: String?) throws -> Key? {
        guard let passphrase, !passphrase.isEmpty else {
            throw NetworkError.invalidProfile(tr("klucz prywatny jest zaszyfrowany — wpisz jego hasło (passphrase) w edycji połączenia."))
        }
        var format = SecExternalFormat.formatWrappedPKCS8
        var type = SecExternalItemType.itemTypePrivateKey
        var params = SecItemImportExportKeyParameters()
        params.version = UInt32(SEC_KEY_IMPORT_EXPORT_PARAMS_VERSION)
        let pass = passphrase as CFString
        params.passphrase = Unmanaged.passUnretained(pass)
        // Klucz trafia tylko do pamięci procesu (bez pęku kluczy); musi dać się odczytać, by przekazać go bibliotece SSH.
        let attributes = [kSecAttrIsExtractable] as CFArray
        params.keyAttributes = Unmanaged.passUnretained(attributes)
        var out: CFArray?
        let status = withExtendedLifetime((pass, attributes)) {
            SecItemImport(Data(text.utf8) as CFData, nil, &format, &type, [], &params, nil, &out)
        }
        guard status == errSecSuccess, let items = out as? [Any], let first = items.first else {
            // -67673: system nie odszyfrował klucza podanym hasłem.
            if status == -67673 || status == errSecAuthFailed || status == errSecPassphraseRequired || status == errSecPkcs12VerifyFailure {
                throw NetworkError.invalidProfile(tr("nieprawidłowe hasło (passphrase) do klucza prywatnego."))
            }
            if status == errSecUnknownFormat {
                throw NetworkError.unsupported(tr("ten sposób szyfrowania klucza (PKCS#8 z AES) — macOS go nie odczytuje. Użyj klucza Ed25519 (może mieć hasło) albo RSA."))
            }
            throw NetworkError.invalidProfile(tr("nie można odczytać zaszyfrowanego klucza (kod \(status))."))
        }
        let key = first as! SecKey   // SecItemImport z itemTypePrivateKey zwraca klucze
        guard let attrs = SecKeyCopyAttributes(key) as? [CFString: Any],
              (attrs[kSecAttrKeyType] as? String) == (kSecAttrKeyTypeECSECPrimeRandom as String) else { return nil }
        var err: Unmanaged<CFError>?
        guard let raw = SecKeyCopyExternalRepresentation(key, &err) as Data? else {
            throw NetworkError.invalidProfile(tr("nie można odczytać klucza ECDSA."))
        }
        // X9.63: 04 || X || Y || D
        switch raw.count {
        case 97: return .p256(try P256.Signing.PrivateKey(x963Representation: raw))
        case 145: return .p384(try P384.Signing.PrivateKey(x963Representation: raw))
        case 199: return .p521(try P521.Signing.PrivateKey(x963Representation: raw))
        default: throw NetworkError.invalidProfile(tr("nieobsługiwana krzywa klucza ECDSA."))
        }
    }

    // MARK: OpenSSH (openssh-key-v1)

    private struct Reader {
        var b: [UInt8]; var i = 0
        mutating func u32() throws -> Int {
            guard i + 4 <= b.count else { throw NetworkError.invalidProfile(tr("uszkodzony plik klucza.")) }
            defer { i += 4 }
            return Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3])
        }
        mutating func bytes() throws -> [UInt8] {
            let n = try u32()
            guard n >= 0, i + n <= b.count else { throw NetworkError.invalidProfile(tr("uszkodzony plik klucza.")) }
            defer { i += n }
            return Array(b[i..<(i + n)])
        }
        mutating func string() throws -> String { String(decoding: try bytes(), as: UTF8.self) }
    }

    /// `nil` — klucz OpenSSH innego typu (Ed25519, RSA — obsługuje je Citadel).
    static func openSSH(_ text: String) throws -> Key? {
        let body = text.components(separatedBy: .newlines).filter { !$0.hasPrefix("-----") }.joined()
        guard let data = Data(base64Encoded: body) else { return nil }
        let magic = Array("openssh-key-v1".utf8) + [0]
        let all = [UInt8](data)
        guard all.count > magic.count, Array(all.prefix(magic.count)) == magic else { return nil }
        var r = Reader(b: Array(all.dropFirst(magic.count)))
        let cipher = try r.string()
        _ = try r.string()          // kdf
        _ = try r.bytes()           // opcje kdf
        guard try r.u32() == 1 else { return nil }
        var pub = Reader(b: try r.bytes())
        let pubType = try pub.string()
        guard pubType.hasPrefix("ecdsa-sha2-") else { return nil }
        guard cipher == "none" else { throw NetworkError.unsupported(encryptedOpenSSHMessage) }
        var priv = Reader(b: try r.bytes())
        guard try priv.u32() == (try priv.u32()) else { throw NetworkError.invalidProfile(tr("uszkodzony plik klucza (suma kontrolna).")) }
        let type = try priv.string()
        guard type == pubType else { throw NetworkError.invalidProfile(tr("uszkodzony plik klucza (typ).")) }
        let curve = try priv.string()
        let q = try priv.bytes()
        var d = try priv.bytes()
        while d.first == 0 && d.count > 1 { d.removeFirst() }    // mpint: wiodące zero dla dodatniej liczby
        func padded(_ n: Int) throws -> Data {
            guard d.count <= n else { throw NetworkError.invalidProfile(tr("uszkodzony klucz ECDSA.")) }
            return Data(repeating: 0, count: n - d.count) + Data(d)
        }
        let key: Key
        let publicX963: Data
        switch curve {
        case "nistp256": let k = try P256.Signing.PrivateKey(rawRepresentation: try padded(32)); key = .p256(k); publicX963 = k.publicKey.x963Representation
        case "nistp384": let k = try P384.Signing.PrivateKey(rawRepresentation: try padded(48)); key = .p384(k); publicX963 = k.publicKey.x963Representation
        case "nistp521": let k = try P521.Signing.PrivateKey(rawRepresentation: try padded(66)); key = .p521(k); publicX963 = k.publicKey.x963Representation
        default: throw NetworkError.unsupported(tr("krzywa „\(curve)”"))
        }
        // Klucz publiczny zapisany w pliku musi odpowiadać prywatnemu.
        guard publicX963 == Data(q) else { throw NetworkError.invalidProfile(tr("klucz publiczny w pliku nie pasuje do prywatnego.")) }
        return key
    }
}
