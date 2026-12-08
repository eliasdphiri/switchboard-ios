import SwiftUI

struct SheetRouter: View {
    let sheet: Sheet
    var body: some View {
        switch sheet {
        case .command: CommandSheet()
        case .newChat: NewChatSheet()
        case .replies: RepliesSheet()
        case .about: AboutSheet()
        case .report(let text): ReportSheet(text: text)
        case .transcript(let text): ReportSheet(text: text, title: "Transcript", tag: "The messages loaded in this chat",
                                                note: "Scroll up in the chat first to load older messages, then run this again for more.")
        case .tools(let channel, let chat): ToolsSheet(channel: channel, chat: chat)
        case .burner: BurnerSheet()
        case .add(let service): AddChannelSheet(service: service)
        case .edit(let channel): AddChannelSheet(service: channel.service, editing: channel)
        case .remind(let channel, let chat): RemindSheet(channel: channel, chat: chat)
        case .relay(let text): RelaySheet(text: text)
        case .dossier(let channel, let chat): DossierSheet(channel: channel, chat: chat)
        case .passcode(let decoy): PasscodeSheet(decoy: decoy)
        case .link(let report): LinkSheet(report: report)
        }
    }
}

/// Title, close button and a scrolling body, shared by every sheet.
struct SheetFrame<Content: View>: View {
    @EnvironmentObject var store: Store
    let title: String
    let tag: String
    let content: Content

    init(_ title: String, tag: String = "", @ViewBuilder content: () -> Content) {
        self.title = title
        self.tag = tag
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    if !tag.isEmpty { Tag(text: tag, color: store.accent) }
                    Text(title).font(.head(24))
                }
                Spacer()
                Button("Close") { store.sheet = nil }.foregroundStyle(Palette.muted).frame(minHeight: 44)
            }
            ScrollView { VStack(alignment: .leading, spacing: 14) { content } }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(GridBackground())
    }
}

struct CommandSheet: View {
    @EnvironmentObject var store: Store
    @State private var text = ""
    @FocusState private var focused: Bool

    private var commands: [(name: String, help: String, run: () -> Void)] {
        let here = store.route.last
        return [
            ("/new", "Message a number you have not saved", { store.sheet = .newChat }),
            ("/remind", "Remind me about a chat", { store.sheet = .remind(here, here.flatMap { store.openChat[$0] } ?? "") }),
            ("/reply", "Pick a quick reply", { store.sheet = .replies }),
            ("/relay", "Carry text to another chat or channel", { store.sheet = .relay("") }),
            ("/burner", "A throwaway session of any service", { store.sheet = .burner }),
            ("/cloak", "Blur messages until tapped, on or off", { store.setCloak(!store.cloaked); store.sheet = nil; store.flash(store.cloaked ? "Cloak on." : "Cloak off.") }),
            ("/focus everything", "Show every channel", { focus(.everything) }),
            ("/focus work", "Show only work channels", { focus(.work) }),
            ("/focus personal", "Show only personal channels", { focus(.personal) }),
            ("/focus quiet", "Messaging only, no social", { focus(.quiet) }),
            ("/skin", "Switch to the next colour", { nextSkin() }),
            ("/lock", "Lock now", { store.sheet = nil; store.lock() }),
            ("/settings", "Tones, alerts and look", { store.sheet = nil; store.tab = 4 }),
            ("/about", "Version, history and this phone", { store.sheet = .about }),
            ("/panic", "Go to the panic wipe", { store.sheet = nil; store.tab = 3; store.flash("Hold the panic button for 3 seconds.") }),
        ]
    }

    var body: some View {
        let query = text.lowercased().trimmingCharacters(in: .whitespaces)
        let chats = query.isEmpty || query.hasPrefix("/") ? [] : Array(store.items.filter { $0.chat.lowercased().contains(query) }.prefix(6))
        let channels = query.isEmpty || query.hasPrefix("/") ? [] : store.visible.filter { $0.name.lowercased().contains(query) }
        let matches = commands.filter { query.isEmpty || $0.name.contains(query) || $0.help.lowercased().contains(query) }
        return SheetFrame("Command") {
            HStack(spacing: 8) {
                Text(">").foregroundStyle(store.accent)
                TextField("Name or command", text: $text).focused($focused).autocorrectionDisabled().textInputAutocapitalization(.never)
            }
            .font(.mono(17)).padding(.horizontal, 14).frame(minHeight: 52).panel(store.accent)
            if !chats.isEmpty || !channels.isEmpty {
                Tag(text: "Jump to")
                VStack(spacing: 0) {
                    ForEach(channels) { c in row(c.name, c.service.info.name) { store.open(c.id) } }
                    ForEach(chats) { item in row(item.chat, store.channel(item.channel)?.name ?? "") { store.open(item.channel, chat: item.chat) } }
                }
                .panel()
            }
            if !matches.isEmpty {
                Tag(text: "Commands")
                VStack(spacing: 0) {
                    ForEach(matches, id: \.name) { command in
                        Button(action: command.run) {
                            HStack(spacing: 12) {
                                Text(command.name).font(.mono(14)).foregroundStyle(command.name == "/panic" ? Palette.danger : store.accent)
                                    .frame(width: 150, alignment: .leading)
                                Text(command.help).font(.footnote).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                                Spacer()
                            }
                            .padding(.horizontal, 12).frame(minHeight: 48)
                            .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
                        }
                    }
                }
                .panel()
            }
        }
        .onAppear { focused = true }
    }

    private func row(_ title: String, _ tag: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(1)
                Spacer()
                Tag(text: tag)
            }
            .padding(.horizontal, 12).frame(minHeight: 48)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
        }
    }

    private func focus(_ value: Focus) {
        store.settings.focus = value
        store.sheet = nil
        store.flash("Focus: \(value.rawValue).")
    }

    private func nextSkin() {
        let all = Skin.allCases
        store.sheet = nil
        store.settings.skin = all[((all.firstIndex(of: store.settings.skin) ?? 0) + 1) % all.count]
        store.flash("Skin: \(store.settings.skin.rawValue).")
    }
}

/// Dialling codes by region, so the code box starts with the one for the phone's own region.
private let dialCodes = [
    "ZA": "27", "BW": "267", "NA": "264", "ZW": "263", "ZM": "260", "MZ": "258", "MW": "265", "TZ": "255", "KE": "254", "UG": "256",
    "NG": "234", "GH": "233", "EG": "20", "GB": "44", "IE": "353", "US": "1", "CA": "1", "DE": "49", "FR": "33", "NL": "31",
    "ES": "34", "IT": "39", "PT": "351", "AE": "971", "IN": "91", "CN": "86", "SG": "65", "AU": "61", "NZ": "64", "BR": "55",
]

struct NewChatSheet: View {
    @EnvironmentObject var store: Store
    /// The code used last time, so it does not have to be typed again.
    @AppStorage("dialCode") private var lastCode = ""
    @State private var code = ""
    @State private var number = ""
    @State private var line: UUID?
    @State private var reply: UUID?

    var body: some View {
        let lines = store.visible.filter { $0.service == .whatsapp }
        return SheetFrame("New chat", tag: "No need to save the contact") {
            if lines.isEmpty {
                Text("Add a WhatsApp line in Network first.").foregroundStyle(Palette.muted)
            } else {
                HStack(spacing: 8) {
                    Field(title: "Code", text: $code).frame(width: 84).keyboardType(.phonePad)
                    Field(title: "Phone number", text: $number).keyboardType(.phonePad)
                }
                Tag(text: "Send from")
                ForEach(lines) { c in
                    Button { line = c.id } label: {
                        HStack(spacing: 12) {
                            Mark(text: initials(c.name), color: Color(hex: c.color), size: 34)
                            Text(c.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                            Spacer()
                            Image(systemName: (line ?? lines[0].id) == c.id ? "largecircle.fill.circle" : "circle").foregroundStyle(store.accent)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 52).panel((line ?? lines[0].id) == c.id ? Palette.text : Palette.line)
                    }
                }
                if !store.replies.isEmpty {
                    Tag(text: "Start with")
                    Picker("Start with", selection: $reply) {
                        Text("Nothing").tag(UUID?.none)
                        ForEach(store.replies) { Text($0.title).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.menu).frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).padding(.horizontal, 6).panel()
                }
                Button("Open chat") {
                    let text = store.replies.first { $0.id == reply }?.text ?? ""
                    lastCode = code
                    store.newChat(line: line ?? lines[0].id, phone: code + number, text: text)
                }
                .buttonStyle(PrimaryStyle(accent: store.accent)).disabled(number.filter(\.isNumber).count < 6)
            }
        }
        .onAppear {
            if code.isEmpty { code = lastCode.isEmpty ? "+" + (dialCodes[Locale.current.region?.identifier ?? ""] ?? "") : lastCode }
        }
    }
}

struct RepliesSheet: View {
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var text = ""

    var body: some View {
        SheetFrame("Quick replies", tag: "Tap one to place it in the message box") {
            if store.replies.isEmpty {
                Text("No quick replies yet. Add your first one below.").foregroundStyle(Palette.muted)
            } else {
                VStack(spacing: 0) {
                    ForEach(store.replies) { reply in
                        HStack(spacing: 4) {
                            Button {
                                store.sheet = nil
                                store.insert(filled(reply.text))
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(reply.title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                                    Text(reply.text).font(.footnote).foregroundStyle(Palette.muted).lineLimit(2).multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Button { store.saved.replies.removeAll { $0.id == reply.id } } label: {
                                Image(systemName: "trash").frame(width: 44, height: 44)
                            }
                            .foregroundStyle(Palette.muted).accessibilityLabel("Delete \(reply.title)")
                        }
                        .padding(.leading, 12).frame(minHeight: 60)
                        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
                    }
                }
                .panel()
            }
            Tag(text: "New quick reply")
            Text("Write {name}, {date} or {time} in a reply and it is filled in when you insert it.").font(.footnote).foregroundStyle(Palette.muted)
            Field(title: "Short name", text: $title)
            TextField("The message", text: $text, axis: .vertical).lineLimit(3...6).padding(12).panel(Palette.edge)
            Button("Save reply") {
                store.saved.replies.append(Reply(title: title.isEmpty ? String(text.prefix(24)) : title, text: text))
                title = ""; text = ""
            }
            .buttonStyle(OutlineStyle(color: store.accent)).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}

extension RepliesSheet {
    /// Fills {name} with the open chat's first name, {date} and {time} with now.
    func filled(_ text: String) -> String {
        let chat = store.route.last.flatMap { store.openChat[$0] } ?? ""
        let first = chat.contains(where: \.isLetter) ? String(chat.split(separator: " ").first ?? "") : ""
        return text.replacingOccurrences(of: "{name}", with: first)
            .replacingOccurrences(of: "{date}", with: Date().formatted(date: .abbreviated, time: .omitted))
            .replacingOccurrences(of: "{time}", with: Date().formatted(date: .omitted, time: .shortened))
    }
}

/// Every tool for the open chat. The strip under the chat keeps the four used most.
struct ToolsSheet: View {
    @EnvironmentObject var store: Store
    let channel: UUID
    let chat: String
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        let whatsapp = store.channel(channel)?.service == .whatsapp
        return SheetFrame("Tools", tag: chat.isEmpty ? (store.channel(channel)?.name ?? "") : chat) {
            LazyVGrid(columns: columns, spacing: 8) {
                tile("Relay", "Carry text to another chat or channel", "arrow.left.arrow.right") {
                    Task { store.sheet = .relay(await store.run("return String(window.getSelection())") as? String ?? "") }
                }
                tile("New chat", "Message a number you have not saved", "plus.bubble") { store.sheet = .newChat }
                if whatsapp {
                    tile(store.cloaked ? "Cloak off" : "Cloak on", "Blur messages until tapped", store.cloaked ? "eye" : "eye.slash") {
                        store.setCloak(!store.cloaked); store.sheet = nil
                    }
                    tile("Transcript", "Copy or share the loaded messages", "doc.plaintext") {
                        Task {
                            let text = await store.run("return window.__sbTranscript ? window.__sbTranscript() : ''") as? String ?? ""
                            if text.isEmpty { store.sheet = nil; store.flash("Open a chat with messages first.") } else { store.sheet = .transcript(text) }
                        }
                    }
                    tile("Save my draft", "Keep what I typed as a quick reply", "tray.and.arrow.down") {
                        Task {
                            let text = await store.run("return window.__sbDraft ? window.__sbDraft() : ''") as? String ?? ""
                            store.sheet = nil
                            if text.isEmpty { store.flash("Type something in the message box first.") }
                            else { store.saved.replies.append(Reply(title: String(text.prefix(24)), text: text)); store.flash("Saved to quick replies.") }
                        }
                    }
                    if !chat.isEmpty {
                        let pinned = store.pins.contains("\(channel)|\(chat)")
                        tile(pinned ? "Unpin" : "Pin to the deck", "One tap from the deck to this chat", pinned ? "pin.slash" : "pin") {
                            store.togglePin(channel, chat); store.sheet = nil
                        }
                    }
                }
                tile("Screen report", "Layout facts for a screen that looks wrong", "ruler") { store.report() }
                tile("Reload", "Load this channel's page again", "arrow.clockwise") { store.sheet = nil; store.reload(channel) }
            }
            if whatsapp {
                Tag(text: "Style my draft")
                HStack(spacing: 8) {
                    ForEach([("Bold", "*"), ("Italic", "_"), ("Strike", "~"), ("Plain type", "`")], id: \.0) { name, mark in
                        Button(name) {
                            Task {
                                let done = await store.run("return window.__sbWrap ? window.__sbWrap(mark) : false", ["mark": mark]) as? Bool ?? false
                                store.sheet = nil
                                if !done { store.flash("Type something in the message box first.") }
                            }
                        }
                        .buttonStyle(OutlineStyle())
                    }
                }
                Text("Styles the part of the draft you selected, or all of it.").font(.footnote).foregroundStyle(Palette.muted)
            }
        }
    }

    private func tile(_ title: String, _ sub: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).foregroundStyle(store.accent)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                Text(sub).font(.caption).foregroundStyle(Palette.muted).multilineTextAlignment(.leading)
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading).panel()
        }
    }
}

/// A throwaway session of any service.
struct BurnerSheet: View {
    @EnvironmentObject var store: Store
    @State private var address = ""
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        SheetFrame("Burner", tag: "Erased when the app locks or closes") {
            Text("A burner is a session that is never saved. Sign in, use it, and it is gone from this phone once Switchboard locks or closes. Each service still asks for its own sign-in: WhatsApp and WeChat a code scanned from the phone that holds the account, the others a name and password.")
                .font(.footnote).foregroundStyle(Palette.muted)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Service.allCases.filter { $0 != .web }) { service in
                    Button { store.burner(service) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "flame").foregroundStyle(store.accent)
                            Text(service.info.name).foregroundStyle(Palette.text)
                            Spacer()
                        }
                        .padding(.horizontal, 12).frame(minHeight: 46).panel()
                    }
                }
            }
            Tag(text: "Any other site")
            HStack(spacing: 8) {
                Field(title: "Address, for example discord.com/app", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Open") { store.burner(.web, address: address) }
                    .font(.subheadline.weight(.semibold)).frame(width: 64, height: 46).panel(store.accent)
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

struct AddChannelSheet: View {
    @EnvironmentObject var store: Store
    let service: Service
    var editing: Channel?
    @State private var name = ""
    @State private var color = ""
    @State private var group = "work"
    @State private var removing = false
    @State private var address = ""

    var body: some View {
        SheetFrame(editing.map { "Edit \($0.name)" } ?? (service == .whatsapp ? "Link a WhatsApp line" : "Add \(service.info.name)"), tag: "Sealed in its own profile") {
            Field(title: service == .whatsapp ? "Line name, for example Work" : "Name, for example \(service.info.name) personal", text: $name)
            if service == .web, editing == nil {
                Field(title: "Address, for example discord.com/app", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            Tag(text: "Tag")
            HStack(spacing: 8) {
                ForEach(tagColors, id: \.self) { c in
                    Button { color = c } label: {
                        Rectangle().fill(Color(hex: c)).frame(width: 26, height: 26).frame(width: 40, height: 44)
                            .overlay(Rectangle().strokeBorder(color == c ? Palette.text : Color.clear, lineWidth: 2))
                    }
                    .accessibilityLabel("Tag colour \(c)")
                }
            }
            Picker("Group", selection: $group) {
                Text("Work").tag("work")
                Text("Personal").tag("personal")
            }
            .pickerStyle(.segmented)
            if let editing {
                Button("Save") {
                    let title = name.trimmingCharacters(in: .whitespaces)
                    store.update(editing.id) { $0.name = title.isEmpty ? editing.name : String(title.prefix(24)); $0.color = color; $0.group = group }
                    store.sheet = nil
                }
                .buttonStyle(PrimaryStyle(accent: store.accent))
                Button("Remove from this phone") { removing = true }.buttonStyle(OutlineStyle(color: Palette.danger))
                    .confirmationDialog("Remove \(editing.name)? Its sign-in on this phone is erased.", isPresented: $removing, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) { store.sheet = nil; Task { await store.remove(editing.id) } }
                    }
            } else if service == .whatsapp {
                Text("After you add it, WhatsApp shows a pairing code. On the phone for that number open WhatsApp, Settings, Linked devices, Link a device, and scan it.")
                    .font(.footnote).foregroundStyle(Palette.muted)
            } else {
                Text("After you add it, sign in on the page that opens. The sign-in stays on this phone, inside this channel only.")
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
            if editing == nil {
                Button("Add channel") { store.open(store.add(service, name: name, color: color, group: group, address: address)) }
                    .buttonStyle(PrimaryStyle(accent: store.accent))
                    .disabled(service == .web && address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            if let editing { name = editing.name; color = editing.color; group = editing.group }
            else { color = tagColors.first { c in !store.channels.contains { $0.color == c } } ?? tagColors[0] }
        }
    }
}

struct RemindSheet: View {
    @EnvironmentObject var store: Store
    @State var channel: UUID?
    @State var chat: String
    @State private var note = ""
    @State private var message = ""
    @State private var due = Date().addingTimeInterval(3600)

    var body: some View {
        SheetFrame("Follow-up", tag: "An alert on this phone at the time you pick") {
            if store.visible.isEmpty {
                Text("Add a channel in Network first.").foregroundStyle(Palette.muted)
            } else {
                Picker("Channel", selection: $channel) {
                    ForEach(store.visible) { Text($0.name).tag(Optional($0.id)) }
                }
                .pickerStyle(.menu).frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).padding(.horizontal, 6).panel()
                Field(title: "Chat or person", text: $chat)
                Field(title: "What to do, for example Confirm the quote", text: $note)
                TextField("Optional: a message to have ready", text: $message, axis: .vertical).lineLimit(2...5).padding(12).panel(Palette.edge)
                HStack(spacing: 8) {
                    quick("In 1 hour", Date().addingTimeInterval(3600))
                    quick(day(next(hour: 18)) + " 18:00", next(hour: 18))
                    quick(day(next(hour: 8)) + " 08:00", next(hour: 8))
                }
                DatePicker("When", selection: $due, in: Date()...).padding(.horizontal, 12).frame(minHeight: 52).panel()
                Button("Set follow-up") {
                    guard let id = channel ?? store.visible.first?.id else { return }
                    store.addFollowUp(FollowUp(channel: id, chat: chat, note: note, message: message, due: due))
                    store.sheet = nil
                    store.flash("Follow-up set.")
                }
                .buttonStyle(PrimaryStyle(accent: store.accent))
            }
        }
        .onAppear { if channel == nil { channel = store.visible.first?.id } }
    }

    private func quick(_ title: String, _ date: Date) -> some View {
        Button(title) { due = date }.buttonStyle(OutlineStyle())
    }

    private func day(_ date: Date) -> String { Calendar.current.isDateInToday(date) ? "Today" : "Tomorrow" }

    /// The next time the clock shows this hour.
    private func next(hour: Int) -> Date {
        let today = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return today > Date() ? today : today.addingTimeInterval(86400)
    }
}

struct RelaySheet: View {
    @EnvironmentObject var store: Store
    @State var text: String

    var body: some View {
        SheetFrame("Relay", tag: "Carry text to another chat or channel") {
            TextField("Type or paste the text to carry over", text: $text, axis: .vertical).lineLimit(4...10).padding(12).panel(Palette.edge)
            Tag(text: "Send on")
            VStack(spacing: 0) {
                ForEach(store.visible) { c in
                    Button {
                        store.pendingText = text
                        store.open(c.id)
                    } label: {
                        HStack(spacing: 12) {
                            Mark(text: c.service.info.tag, color: Color(hex: c.color), size: 34)
                            Text(c.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                            Spacer()
                            Tag(text: c.service.info.name)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 52)
                        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .panel()
            Text("The channel opens with the text ready. Pick the chat, then tap Insert.").font(.footnote).foregroundStyle(Palette.muted)
        }
    }
}

struct DossierSheet: View {
    @EnvironmentObject var store: Store
    let channel: UUID
    let chat: String
    @State private var note = ""

    var body: some View {
        let item = store.feed[channel]?.first { $0.chat == chat }
        let due = store.followUps.filter { $0.channel == channel && $0.chat == chat }
        return SheetFrame(chat, tag: "Dossier // kept on this phone only") {
            HStack(spacing: 8) {
                stat(item.map { store.waits($0) ? $0.waited : "No" } ?? "-", "Waiting on you")
                stat(item?.when ?? "-", "Last message")
                stat("\(due.count)", "Open follow-ups")
            }
            Tag(text: "Your notes")
            HStack(spacing: 8) {
                Field(title: "Add a note", text: $note)
                Button("Add") { store.addNote(channel, chat, note); note = "" }
                    .font(.subheadline.weight(.semibold)).frame(width: 64, height: 46).panel(store.accent)
            }
            VStack(spacing: 0) {
                ForEach(store.notes(channel, chat)) { n in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(n.text).frame(maxWidth: .infinity, alignment: .leading)
                            Tag(text: n.date.formatted(.dateTime.day().month(.abbreviated)))
                        }
                        Button { store.saved.notes.removeAll { $0.id == n.id } } label: { Image(systemName: "trash").frame(width: 44, height: 44) }
                            .foregroundStyle(Palette.muted).accessibilityLabel("Delete note")
                    }
                    .padding(.leading, 12).padding(.vertical, 8)
                    .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
                }
            }
            .panel()
            if let first = due.first {
                Tag(text: "Next follow-up")
                HStack(spacing: 12) {
                    Text(first.due.formatted(date: .omitted, time: .shortened)).font(.head(20)).foregroundStyle(store.accent)
                    Text(first.note.isEmpty ? "Follow up" : first.note)
                    Spacer()
                    Tag(text: first.due.formatted(.dateTime.day().month(.abbreviated)))
                }
                .padding(12).panel()
            }
            HStack(spacing: 8) {
                Button("Message") { store.open(channel, chat: chat) }.buttonStyle(PrimaryStyle(accent: store.accent))
                Button("Remind") { store.sheet = .remind(channel, chat) }.buttonStyle(OutlineStyle()).frame(width: 110)
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.head(20)).foregroundStyle(store.accent).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(Palette.muted)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading).panel()
    }
}

struct PasscodeSheet: View {
    @EnvironmentObject var store: Store
    let decoy: Bool
    @State private var first: String?
    @State private var problem = ""

    var body: some View {
        SheetFrame(decoy ? "Decoy passcode" : "App passcode", tag: decoy ? "Opens an empty deck" : "Six digits") {
            VStack(spacing: 18) {
                Text(problem.isEmpty ? (first == nil ? "Choose a code" : "Enter it again") : problem)
                    .font(.head(20)).foregroundStyle(problem.isEmpty ? Palette.text : Palette.danger)
                PasscodePad { code in
                    if decoy, Passcode.check(code) == 1 {
                        problem = "Use a different code from your main one"
                        first = nil
                    } else if first == nil {
                        first = code
                        problem = ""
                    } else if first == code {
                        store.setCode(code, decoy: decoy)
                        store.sheet = nil
                        store.flash(decoy ? "Decoy passcode set." : "Passcode set.")
                    } else {
                        problem = "The two codes did not match"
                        first = nil
                    }
                }
            }
            .frame(maxWidth: .infinity).padding(.top, 20)
        }
    }
}

struct LinkSheet: View {
    @EnvironmentObject var store: Store
    let report: LinkReport

    var body: some View {
        let bad = !report.flags.isEmpty
        return SheetFrame(report.host, tag: bad ? "Link check // looks wrong" : "Link check // nothing odd found") {
            VStack(alignment: .leading, spacing: 8) {
                if bad {
                    ForEach(report.flags, id: \.self) { flag in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.danger)
                            Text(flag)
                        }
                    }
                } else {
                    Text("This check looks at the name only. It cannot tell you the site is safe.").foregroundStyle(Palette.muted)
                }
                if report.removed > 0 { Text("Removed \(report.removed) tracking tag\(report.removed == 1 ? "" : "s") from the link.").foregroundStyle(Palette.muted) }
                Text(report.clean.absoluteString).font(.mono(12)).foregroundStyle(Palette.muted).lineLimit(4).textSelection(.enabled)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).panel(bad ? Palette.danger : Palette.line)
            Button(bad ? "Don't open" : "Open in Safari") {
                store.sheet = nil
                if !bad { UIApplication.shared.open(report.clean) }
            }
            .buttonStyle(PrimaryStyle(accent: store.accent))
            HStack(spacing: 8) {
                if bad {
                    Button("Open anyway") { store.sheet = nil; UIApplication.shared.open(report.clean) }.buttonStyle(OutlineStyle(color: Palette.danger))
                }
                Button("Copy link") { UIPasteboard.general.string = report.clean.absoluteString; store.sheet = nil }.buttonStyle(OutlineStyle())
            }
        }
    }
}

struct ReportSheet: View {
    @EnvironmentObject var store: Store
    let text: String
    var title = "Screen report"
    var tag = "Layout only // no names or messages"
    var note = "Sizes, positions and icon names from the open page. Send it along with a screenshot when a screen looks wrong."

    var body: some View {
        SheetFrame(title, tag: tag) {
            Text(note).font(.footnote).foregroundStyle(Palette.muted)
            ShareLink(item: text) { Text("Share") }.buttonStyle(PrimaryStyle(accent: store.accent))
            Button("Copy") { UIPasteboard.general.string = text; store.sheet = nil; store.flash("Copied.") }.buttonStyle(OutlineStyle())
            Text(text).font(.mono(10)).foregroundStyle(Palette.muted).lineLimit(14).padding(10).frame(maxWidth: .infinity, alignment: .leading).panel()
        }
    }
}
