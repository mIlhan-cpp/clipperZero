import SwiftUI

struct Panel: View {
    @ObservedObject var model: Model
    @StateObject private var sharing = Sharing()
    @FocusState private var searching: Bool
    private var clips: [Clip] {
        (model.section == .saved ? model.saved : model.history).filter { model.search.isEmpty || $0.label.localizedCaseInsensitiveContains(model.search) }
    }
    private var matches: [Login] {
        model.logins.filter { model.search.isEmpty || $0.title.localizedCaseInsensitiveContains(model.search) }
    }
    @State private var selected: UUID?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "clipboard").font(.title2)
                Text("clipperZero").font(.title2.bold())
                Spacer()
                if model.section == .logins && model.unlocked {
                    Button("Lock", action: model.lock)
                }
            }
            Picker("Section", selection: $model.section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            if model.candidate != nil {
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("This copy looks like a login.").font(.headline)
                        HStack {
                            Button("Save Login…", action: model.startCandidate)
                            Button("Keep in History") {
                                if let item = model.candidate, !item.expired(at: Date()) { model.history.insert(item, at: 0) }
                                model.candidate = nil
                            }
                            Button("Dismiss") { model.candidate = nil }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
                }
            }
            if model.section == .sharing {
                SharingView(model: model, sharing: sharing)
            } else if model.section == .logins && !model.unlocked {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "lock.fill").font(.largeTitle)
                    Text("Saved logins are locked").font(.headline)
                    Button("Unlock Logins") { model.unlock() }.disabled(model.authenticating)
                }.frame(maxWidth: .infinity)
                Spacer()
            } else {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(model.section == .logins ? "Search nicknames or titles" : "Search clipboard", text: $model.search)
                        .focused($searching).textFieldStyle(.roundedBorder)
                        .onSubmit {
                            if model.section == .logins { selected = matches.first?.id; searching = false }
                            else if let first = clips.first { model.copy(first) }
                        }
                    if model.section == .logins {
                        Button("Save Login…") { model.edit(Login()) }
                    }
                }
                if model.section == .logins {
                    List(matches, selection: $selected) { login in
                        VStack(alignment: .leading) {
                            Text(login.title).fontWeight(.medium)
                            Text(login.website.isEmpty ? login.user : login.website).font(.caption).foregroundStyle(.secondary)
                        }.tag(login.id).padding(.vertical, 3)
                    }
                    if let login = matches.first(where: { $0.id == selected }) {
                        HStack {
                            Button("AutoFill") { model.fill(login) }.disabled(login.website.isEmpty)
                            Button("Copy Password") { model.copyPassword(login) }
                            Button("Copy ID") { model.copy(Clip(kind: .text, text: login.user)) }
                            Spacer()
                            Button("Edit") { model.edit(login) }
                        }
                    }
                } else if clips.isEmpty {
                    Spacer()
                    Text(model.search.isEmpty ? (model.section == .saved ? "Saved items appear here." : "Copy something to add it to history.") : "No matching items.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    List(clips) { clip in
                        HStack {
                            if let bytes = clip.image, let img = NSImage(data: bytes) {
                                Image(nsImage: img).resizable().scaledToFit().frame(width: 44, height: 32)
                            } else {
                                Image(systemName: clip.kind == .files ? "doc" : clip.kind == .link ? "link" : "text.alignleft").frame(width: 32)
                            }
                            Button { model.copy(clip) } label: {
                                Text(clip.label).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if model.section == .history {
                                let kept = model.saved.contains { $0.id == clip.id }
                                Button(kept ? "Saved" : "Save") { model.save(clip) }.disabled(kept)
                            } else {
                                Button("Remove") { model.remove(clip) }
                            }
                        }.padding(.vertical, 3)
                    }
                }
            }
            if !model.message.isEmpty {
                HStack {
                    Text(model.message).font(.callout).textSelection(.enabled)
                    Spacer(); Button("OK") { model.message = "" }
                }
            }
        }.padding(18).frame(minWidth: 520, minHeight: 400)
        .onChange(of: model.section) { model.search = ""; selected = nil; searching = true }
        .onChange(of: model.unlocked) { searching = true }
        .sheet(item: $model.draft) { record in LoginEditor(model: model, entry: record) }
    }
}

struct LoginEditor: View {
    @ObservedObject var model: Model
    @State var entry: Login
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Save login").font(.title2.bold())
            Form {
                TextField("Nickname or title", text: $entry.title)
                TextField("Account ID", text: $entry.user)
                SecureField("Password", text: $entry.password)
                TextField("Website (optional)", text: $entry.website)
            }
            if !model.message.isEmpty { Text(model.message).font(.caption) }
            HStack {
                Spacer()
                Button("Cancel") { model.draft = nil }.keyboardShortcut(.cancelAction)
                Button("Save Login") { model.persist(entry) }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 440)
    }
}
