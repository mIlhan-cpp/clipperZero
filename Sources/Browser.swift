import AppKit

enum BrowserFill {
    static func origin(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let address = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URLComponents(string: address), url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), !host.isEmpty, url.user == nil, url.password == nil,
              !host.contains(where: { $0.isWhitespace }) else { return nil }
        return "https://" + host + (url.port.flatMap { $0 == 443 ? nil : ":\($0)" } ?? "")
    }
    static func fill(_ record: Login, browser: String?) throws -> String {
        guard let origin = origin(record.website) else { throw Problem("Save an HTTPS website for this login first.") }
        let tab: String
        let application: String
        switch browser {
        case "com.apple.Safari":
            application = "com.apple.Safari"
            tab = "current tab of front window"
        case "com.google.Chrome":
            application = "com.google.Chrome"
            tab = "active tab of front window"
        default: throw Problem("Open clipperZero from the sign-in page in Safari or Chrome.")
        }
        let tell = "tell application id \"" + application + "\" to "
        let activeURL = try run(tell + "get URL of " + tab)
        guard activeURL.lowercased().hasPrefix("https://"), Self.origin(activeURL) == origin else {
            throw Problem("Open the saved HTTPS website before filling this login.")
        }
        guard let resource = Bundle.main.url(forResource: "fill", withExtension: "js") else { throw Problem("Missing AutoFill resource.") }
        let function = try String(contentsOf: resource, encoding: .utf8)
        let payload = try JSONEncoder().encode(["origin": origin, "user": record.user, "password": record.password])
        // Serialize values as literals. The origin check runs in the destination
        // document before the credential object is constructed, including after navigation.
        let originLiteral = String(decoding: try JSONEncoder().encode(origin), as: UTF8.self)
        let json = String(decoding: payload, as: UTF8.self)
        let js = "window.location.origin === " + originLiteral + " ? (" + function + ")(" + json + ") : 'Open the saved HTTPS website before filling this login.'"
        let literal = "\"" + js.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        let command = application == "com.apple.Safari" ? "do JavaScript " + literal + " in " + tab : "execute " + tab + " javascript " + literal
        return try run(tell + command)
    }
    private static func run(_ script: String) throws -> String {
        var error: NSDictionary?
        let result = NSAppleScript(source: script)?.executeAndReturnError(&error)
        guard error == nil, let message = result?.stringValue else {
            throw Problem("AutoFill needs browser permission. Enable Allow JavaScript from Apple Events in Safari’s developer settings or Chrome’s View → Developer menu, and allow clipperZero in System Settings → Privacy & Security → Automation.")
        }
        return message
    }
}
