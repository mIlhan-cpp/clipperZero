import AppKit
import Security

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum ClipKind: String, Codable { case text, link, image, files }
struct Clip: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    var kind: ClipKind
    var text: String?
    var image: Data?
    var files: [URL] = []
    var label: String {
        switch kind {
        case .text, .link: return text ?? ""
        case .image: return "Copied image"
        case .files: return files.map(\.lastPathComponent).joined(separator: ", ")
        }
    }
    func expired(at now: Date) -> Bool { now.timeIntervalSince(date) >= 1800 }
}

// Each saved item lives in a directory committed by one rename.
struct Shelf {
    let root: URL
    let fm = FileManager.default
    func load() throws -> [Clip] {
        try fm.createDirectory(at: root, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let dirs = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return try dirs.filter { UUID(uuidString: $0.lastPathComponent) != nil }.map { dir in
            var clip = try JSONDecoder().decode(Clip.self, from: Data(contentsOf: dir.appendingPathComponent("item.json")))
            if clip.kind == .files {
                clip.files = clip.files.enumerated().map { dir.appendingPathComponent("files/\($0.offset)").appendingPathComponent($0.element.lastPathComponent) }
            }
            return clip
        }.sorted { $0.date > $1.date }
    }
    func save(_ source: Clip) throws -> Clip {
        let dest = root.appendingPathComponent(source.id.uuidString)
        let temp = root.appendingPathComponent(".stage-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { if fm.fileExists(atPath: temp.path) { try? fm.removeItem(at: temp) } }
        var result = source
        var files: [URL] = []
        for (index, url) in source.files.enumerated() {
            let folder = "files/\(index)"
            let stage = temp.appendingPathComponent(folder)
            try fm.createDirectory(at: stage, withIntermediateDirectories: true)
            try fm.copyItem(at: url.resolvingSymlinksInPath(), to: stage.appendingPathComponent(url.lastPathComponent))
            files.append(dest.appendingPathComponent(folder).appendingPathComponent(url.lastPathComponent))
        }
        result.files = files
        try JSONEncoder().encode(result).write(to: temp.appendingPathComponent("item.json"), options: .atomic)
        try fm.moveItem(at: temp, to: dest)
        return result
    }
    func remove(_ clip: Clip) throws { try fm.removeItem(at: root.appendingPathComponent(clip.id.uuidString)) }
}
struct Login: Codable, Identifiable {
    var id = UUID()
    var title = ""
    var user = ""
    var password = ""
    var website = ""
}

enum Vault {
    static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "local.clipshelf.vault.v1", kSecAttrAccount as String: "Saved logins"]
    static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw Problem(SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)") }
    }
    static func load() throws -> [Login] {
        var data: CFTypeRef?
        var q = query
        q[kSecReturnData as String] = true
        let status = SecItemCopyMatching(q as CFDictionary, &data)
        if status == errSecItemNotFound { return [] }
        try check(status)
        guard let bytes = data as? Data else { throw Problem("Cannot read saved logins.") }
        return try JSONDecoder().decode([Login].self, from: bytes)
    }
    static func write(_ records: [Login]) throws {
        let bytes = try JSONEncoder().encode(records)
        let values = [kSecValueData as String: bytes]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var q = query
            q[kSecValueData as String] = bytes
            try check(SecItemAdd(q as CFDictionary, nil))
        } else { try check(status) }
    }
}
