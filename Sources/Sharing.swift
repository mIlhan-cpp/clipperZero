import AuthenticationServices
import CryptoKit
import SwiftUI

struct ShareFile: Decodable, Identifiable {
  let id: String
  let name: String
  let team: Bool
  let mine: Bool
}
struct Library: Decodable {
  let files: [ShareFile]
  let member: Bool
  let owner: Bool
}
struct GuestLink: Decodable, Identifiable {
  let id: String
  let email: String?
  let expires: String
}
struct Member: Decodable, Identifiable {
  let email: String
  let owner: Bool
  var id: String { email }
}
private struct Session: Decodable {
  let access_token: String
  let provider_token: String
}
private struct Created: Decodable { let id: String }

@MainActor
final class Sharing: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
  @Published var project = UserDefaults.standard.string(forKey: "share.project") ?? ""
  @Published var key = UserDefaults.standard.string(forKey: "share.key") ?? ""
  @Published var portal = UserDefaults.standard.string(forKey: "share.portal") ?? ""
  @Published var token = ""
  @Published var library: Library?
  @Published var busy = false
  @Published var status = ""
  @Published var links: [GuestLink] = []
  @Published var members: [Member] = []
  var auth: ASWebAuthenticationSession?
  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    NSApp.keyWindow ?? NSWindow()
  }
  func run(_ operation: @escaping () async throws -> Void) {
    guard !busy else { return }
    busy = true
    status = ""
    Task {
      defer { busy = false }
      do { try await operation() } catch { status = error.localizedDescription }
    }
  }
  func checked(_ req: URLRequest) async throws -> Data {
    let (data, response) = try await URLSession.shared.data(for: req)
    guard let http = response as? HTTPURLResponse else { throw Problem("Missing response.") }
    if http.statusCode == 401 {
      token = ""
      library = nil
    }
    guard (200..<300).contains(http.statusCode) else {
      throw Problem(String(decoding: data.prefix(350), as: UTF8.self))
    }
    return data
  }
  func signIn() async throws {
    guard
      project.range(of: #"^https://[a-z0-9-]+\.supabase\.co$"#, options: .regularExpression) != nil,
      key.hasPrefix("sb_publishable_"), let page = URL(string: portal), page.scheme == "https",
      page.host != nil,
      page.fragment == nil, page.query == nil
    else {
      throw Problem(
        "Enter your HTTPS Supabase project URL, publishable key, and HTTPS receiver page URL.")
    }
    let verifier = UUID().uuidString + UUID().uuidString
    let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
    let callback = "clipperzero-sharing://auth/callback"
    var url = URLComponents(string: project + "/auth/v1/authorize")!
    url.queryItems = [
      "provider": "google", "redirect_to": callback, "code_challenge": challenge,
      "code_challenge_method": "s256",
    ].map(URLQueryItem.init)
    let reply: URL = try await withCheckedThrowingContinuation { continuation in
      auth = ASWebAuthenticationSession(url: url.url!, callbackURLScheme: "clipperzero-sharing") {
        url, error in
        if let url {
          continuation.resume(returning: url)
        } else {
          continuation.resume(throwing: error ?? Problem("Sign-in cancelled."))
        }
      }
      auth?.presentationContextProvider = self
      if auth?.start() != true { continuation.resume(throwing: Problem("Could not open sign-in.")) }
    }
    defer { auth = nil }
    guard reply.host == "auth", reply.path == "/callback",
      let code = URLComponents(url: reply, resolvingAgainstBaseURL: false)?.queryItems?.first(
        where: { $0.name == "code" })?.value
    else { throw Problem("Google sign-in did not finish.") }
    var req = URLRequest(url: URL(string: project + "/auth/v1/token?grant_type=pkce")!)
    req.httpMethod = "POST"
    req.setValue(key, forHTTPHeaderField: "apikey")
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try JSONSerialization.data(withJSONObject: [
      "auth_code": code, "code_verifier": verifier,
    ])
    let session = try JSONDecoder().decode(Session.self, from: try await checked(req))
    token = session.access_token
    do {
      _ = try await api("verify", ["providerToken": session.provider_token])
      try await refresh()
    } catch {
      token = ""
      throw error
    }
    for (name, value) in [("project", project), ("key", key), ("portal", portal)] {
      UserDefaults.standard.set(value, forKey: "share." + name)
    }
  }
  func api(
    _ op: String, _ body: [String: Any] = [:], params: [String: String] = [:], bytes: Data? = nil
  ) async throws -> Data {
    guard !token.isEmpty, var url = URLComponents(string: project + "/functions/v1/share") else {
      throw Problem("Sign in to Sharing.")
    }
    url.queryItems = (params.merging(["op": op]) { _, new in new }).map(URLQueryItem.init)
    var req = URLRequest(url: url.url!)
    req.httpMethod = "POST"
    req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    req.setValue(key, forHTTPHeaderField: "apikey")
    req.setValue(
      bytes == nil ? "application/json" : "application/octet-stream",
      forHTTPHeaderField: "Content-Type")
    if let bytes {
      req.httpBody = bytes
    } else {
      req.httpBody = try JSONSerialization.data(withJSONObject: body)
    }
    return try await checked(req)
  }
  func refresh() async throws {
    library = try JSONDecoder().decode(Library.self, from: try await api("list"))
  }
  func copyLink(_ name: String, _ id: String) {
    guard var c = URLComponents(string: portal) else { return }
    c.fragment = name + "=" + id
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(c.string!, forType: .string)
    status = "Link copied."
  }
  func upload(_ data: Data, name: String, team: Bool, keep: Bool) async throws {
    guard (1...25_000_000).contains(data.count) else {
      throw Problem("Choose a file from 1 byte to 25 MB.")
    }
    _ = try await api(
      "upload", params: ["name": name, "team": String(team), "keep": String(keep)], bytes: data)
    try await refresh()
    status = "Uploaded " + name
  }
}

struct SharingView: View {
  @ObservedObject var model: Model
  @ObservedObject var sharing: Sharing
  @State private var team = false
  @State private var keep = false
  @State private var verify = false
  @State private var days = 1
  @State private var email = ""
  @State private var invitation = ""
  @State private var selection: String?
  private func send(_ file: URL) async throws {
    let info = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard info.isRegularFile == true, let size = info.fileSize, size <= 25_000_000 else {
      throw Problem("Choose a regular file up to 25 MB.")
    }
    try await sharing.upload(
      Data(contentsOf: file, options: .mappedIfSafe), name: file.lastPathComponent, team: team,
      keep: keep)
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        if sharing.token.isEmpty {
          Text("Connect your sharing project").font(.headline)
          Text("Enter your own project for personal sharing, or use the project settings your team owner provided.").font(.callout)
          TextField("Supabase project URL", text: $sharing.project)
          TextField("Publishable key (sb_publishable_…)", text: $sharing.key)
          TextField("Receiver page URL", text: $sharing.portal)
          Button("Sign in with Google") { sharing.run { try await sharing.signIn() } }
          Button("Open setup walkthrough") {
            if let url = Bundle.main.url(forResource: "SHARING", withExtension: "txt") {
              NSWorkspace.shared.open(url)
            }
          }
        } else {
          HStack {
            Button("Refresh") { sharing.run { try await sharing.refresh() } }
            Button("Sign out") {
              sharing.token = ""
              sharing.library = nil
              sharing.links = []
              sharing.members = []
              selection = nil
              team = false
            }
          }
          if sharing.library?.member == true { Toggle("Share to Team library", isOn: $team) }
          Toggle("Keep permanently", isOn: $keep)
          Button("Upload a file…") {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = false
            if panel.runModal() == .OK, let url = panel.url { sharing.run { try await send(url) } }
          }
          Menu("Upload from History or Saved") {
            ForEach(
              (model.history
                + model.saved.filter { saved in
                  !model.history.contains(where: { $0.id == saved.id })
                }).filter { $0.kind == .files || $0.kind == .image }
            ) { clip in
              if clip.kind == .image, let bytes = clip.image {
                Button("Image · " + clip.date.formatted()) {
                  sharing.run {
                    guard
                      let png = NSBitmapImageRep(data: bytes)?.representation(
                        using: .png, properties: [:])
                    else { throw Problem("Cannot read image.") }
                    try await sharing.upload(
                      png, name: "Clipboard image.png", team: team, keep: keep)
                  }
                }
              } else {
                ForEach(clip.files, id: \.self) { url in
                  Button(url.lastPathComponent) { sharing.run { try await send(url) } }
                }
              }
            }
          }
          ForEach(sharing.library?.files ?? []) { file in
            VStack(alignment: .leading) {
              Text(file.name).font(.headline)
              HStack {
                Text(file.team ? "Team library" : "Personal")
                if file.team { Button("Copy team link") { sharing.copyLink("file", file.id) } }
                if file.mine {
                  Button("Manage") {
                    sharing.run {
                      sharing.links = try JSONDecoder().decode(
                        [GuestLink].self, from: try await sharing.api("links", ["file": file.id]))
                      selection = file.id
                    }
                  }
                }
              }
              if selection == file.id { guestSettings(file) }
            }.padding(.vertical, 3)
          }
          if sharing.library?.owner == true { memberSettings }
        }
        if !sharing.status.isEmpty { Text(sharing.status).textSelection(.enabled) }
      }.disabled(sharing.busy).frame(maxWidth: .infinity, alignment: .leading).padding(4)
    }
  }
  private func guestSettings(_ file: ShareFile) -> some View {
    VStack(alignment: .leading) {
      Picker("Guest link", selection: $days) {
        Text("1 day").tag(1)
        Text("7 days").tag(7)
      }.pickerStyle(.segmented)
      Toggle("Require invited Google email", isOn: $verify)
      if verify { TextField("Guest email", text: $email) }
      Button("Create and copy guest link") {
        sharing.run {
          let recipient = email.trimmingCharacters(in: .whitespacesAndNewlines)
          if verify && recipient.isEmpty { throw Problem("Enter the invited email.") }
          let data = try await sharing.api(
            "guest", ["file": file.id, "days": days, "email": verify ? recipient : ""])
          let link = try JSONDecoder().decode(Created.self, from: data)
          sharing.copyLink("guest", link.id)
          sharing.links = try JSONDecoder().decode(
            [GuestLink].self, from: try await sharing.api("links", ["file": file.id]))
        }
      }
      ForEach(sharing.links) { link in
        HStack {
          Text((link.email ?? "Anyone") + " · " + String(link.expires.prefix(10)))
          Button("Copy") { sharing.copyLink("guest", link.id) }
          Button("Revoke") {
            sharing.run {
              _ = try await sharing.api("revoke", ["file": file.id, "link": link.id])
              sharing.links.removeAll { $0.id == link.id }
            }
          }
        }
      }
      Button("Remove uploaded copy") {
        sharing.run {
          _ = try await sharing.api("delete", ["file": file.id])
          selection = nil
          try await sharing.refresh()
        }
      }
    }
  }
  private var memberSettings: some View {
    VStack(alignment: .leading) {
      TextField("Gmail or Workspace address", text: $invitation)
      HStack {
        Button("Invite member") {
          sharing.run {
            _ = try await sharing.api("invite", ["email": invitation])
            invitation = ""
            sharing.status = "Invite saved. Send your project settings to the teammate."
          }
        }
        Button("Show members") {
          sharing.run {
            sharing.members = try JSONDecoder().decode(
              [Member].self, from: try await sharing.api("members"))
          }
        }
      }
      ForEach(sharing.members.filter { !$0.owner }) { m in
        HStack {
          Text(m.email)
          Button("Remove") {
            sharing.run {
              _ = try await sharing.api("removeMember", ["email": m.email])
              sharing.members.removeAll { $0.id == m.id }
            }
          }
        }
      }
    }
  }
}
