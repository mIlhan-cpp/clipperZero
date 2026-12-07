import Foundation

@main struct Checks {
    static func main() throws {
        let clip = Clip(kind: .text, text: "sample")
        precondition(!clip.expired(at: clip.date.addingTimeInterval(1799)))
        precondition(clip.expired(at: clip.date.addingTimeInterval(1800)))
        precondition(BrowserFill.origin("Example.org:8443/sign-in") == "https://example.org:8443")
        precondition(BrowserFill.origin("https://Example.org:443/login") == "https://example.org")
        precondition(BrowserFill.origin("http://example.org") == nil)
        precondition(BrowserFill.origin("https://example.org@elsewhere.test") == nil)
        precondition(Model.suspect("username: demo\npassword: placeholder"))
        precondition(!Model.suspect("a normal sentence"))
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let shelf = Shelf(root: tmp.appendingPathComponent("library"))
        defer { try? FileManager.default.removeItem(at: tmp) }
        _ = try shelf.load()
        let original = tmp.appendingPathComponent("report.txt")
        try Data("before".utf8).write(to: original)
        let stored = try shelf.save(Clip(kind: .files, files: [original]))
        try Data("after".utf8).write(to: original)
        try FileManager.default.removeItem(at: original)
        let read = try shelf.load()
        let data = try Data(contentsOf: read[0].files[0])
        precondition(read[0].id == stored.id && data == Data("before".utf8))
        try shelf.remove(stored)
        do {
            _ = try shelf.save(Clip(kind: .files, files: [original]))
            fatalError("Missing file should fail")
        } catch {}
        let remaining = try shelf.load()
        precondition(remaining.isEmpty)
        print("Passed expiry, origin matching, login detection, file snapshots and failed-save checks.")
    }
}
