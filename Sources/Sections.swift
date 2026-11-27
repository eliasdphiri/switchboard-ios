import SwiftUI
import LocalAuthentication

struct FollowUpsView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Tag(text: "Alerts arrive even when the app is closed", color: store.accent)
                    Text("Follow-ups").font(.head(30))
                }
                Spacer()
                Button { store.sheet = .remind(nil, "") } label: { Image(systemName: "plus").frame(width: 44, height: 44).panel() }
                    .foregroundStyle(store.accent).accessibilityLabel("New follow-up")
            }
            if store.followUps.isEmpty {
                Text("Nothing scheduled. Use Remind inside a chat, or the plus button.")
                    .foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 10) { ForEach(store.followUps) { card($0) } }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    private func card(_ item: FollowUp) -> some View {
        let name = store.channel(item.channel)?.name ?? ""
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(item.due.formatted(date: .omitted, time: .shortened)).font(.head(22))
                    .foregroundStyle(item.due < Date() ? Palette.danger : Palette.text)
                Tag(text: item.due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                Spacer()
                Tag(text: item.message.isEmpty ? "Reply" : "Message ready", color: Palette.text)
            }
            HStack(spacing: 8) {
                Rectangle().fill(store.color(item.channel)).frame(width: 10, height: 10)
                Text(item.chat.isEmpty ? name : item.chat).font(.headline).lineLimit(1)
                Spacer()
                Tag(text: name)
            }
            if !item.note.isEmpty { Text(item.note).foregroundStyle(Palette.muted) }
            if !item.message.isEmpty {
                Text(item.message).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Palette.raised)
            }
            HStack(spacing: 8) {
                Button(item.message.isEmpty ? "Open chat" : "Open and insert") { store.act(on: item) }
                    .buttonStyle(OutlineStyle(color: store.accent))
                Button("Done") { store.finish(item) }.buttonStyle(OutlineStyle())
            }
        }
        .padding(14).panel()
    }
}

struct NetworkView: View {
    @EnvironmentObject var store: Store
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Tag(text: "Each channel sealed in its own profile", color: store.accent)
                Text("Network").font(.head(30))
                section("WhatsApp lines", store.visible.filter { $0.service == .whatsapp })
                section("Social and mail", store.visible.filter { $0.service != .whatsapp })
                Tag(text: "Add a channel").padding(.top, 6)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(Service.allCases) { service in
                        Button { store.sheet = .add(service) } label: {
                            HStack {
                                Image(systemName: "plus")
                                Text(service == .whatsapp ? "WhatsApp line" : service.info.name)
                                Spacer()
                            }
                            .padding(.horizontal, 12).frame(minHeight: 46)
                            .overlay(Rectangle().strokeBorder(Palette.edge, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                        }
                        .foregroundStyle(Palette.muted)
                    }
                }
                Button { store.sheet = .burner } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "flame").foregroundStyle(store.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Open a burner").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text)
                            Text("Any service or site, erased when the app locks").font(.caption).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12).frame(minHeight: 56).panel(store.accent)
                }
                Tag(text: "Focus").padding(.top, 6)
                HStack(spacing: 0) {
                    ForEach(Focus.allCases, id: \.self) { focus in
                        Button(focus.rawValue.capitalized) { store.settings.focus = focus }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(store.settings.focus == focus ? Palette.bg : Palette.muted)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(store.settings.focus == focus ? store.accent : Color.clear)
                    }
                }
                .panel()
                Text("Tap the pencil on a channel to rename it, change its colour, move it between Work and Personal, or remove it.")
                    .font(.caption).foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ list: [Channel]) -> some View {
        if !list.isEmpty {
            Tag(text: title).padding(.top, 6)
            LazyVGrid(columns: columns, spacing: 8) { ForEach(list) { tile($0) } }
        }
    }

    private func tile(_ c: Channel) -> some View {
        HStack(spacing: 0) {
            Button { store.open(c.id) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(1)
                    Tag(text: "\(c.service == .whatsapp ? c.group : c.service.info.name) // \(store.unread[c.id] ?? 0)")
                }
                .padding(.leading, 12).frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            }
            Button { store.sheet = .edit(c) } label: { Image(systemName: "pencil").frame(width: 44, height: 58) }
                .foregroundStyle(Palette.muted).accessibilityLabel("Edit \(c.name)")
        }
        .panel().overlay(alignment: .top) { Rectangle().fill(Color(hex: c.color)).frame(height: 2) }
    }
}

struct VaultView: View {
    @EnvironmentObject var store: Store
    @State private var hold = 0.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Tag(text: "Everything stays on this phone", color: store.accent)
                Text("Vault").font(.head(30))
                VStack(spacing: 0) {
                    toggle("Face ID unlock", "Opens by itself when you come back and it sees you", faceID)
                    VStack(alignment: .leading, spacing: 6) {
                        label("Lock after leaving", "Away for less than this and the app is still open when you return")
                        HStack(spacing: 0) {
                            ForEach([("At once", 0.0), ("30 s", 30), ("2 min", 120), ("10 min", 600)], id: \.1) { name, seconds in
                                Button(name) { store.settings.lockDelay = seconds }
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(store.settings.grace == seconds ? Palette.bg : Palette.muted)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(store.settings.grace == seconds ? store.accent : Color.clear)
                            }
                        }
                        .overlay(Rectangle().strokeBorder(Palette.line))
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
                    if !store.decoy {
                        action("App passcode", "Six digits, with or instead of Face ID", store.hasCode ? "Remove" : "Set") {
                            if store.hasCode { store.setCode(nil, decoy: false) } else { store.sheet = .passcode(decoy: false) }
                        }
                    }
                    if store.hasCode, !store.decoy {
                        action("Decoy passcode", "A second code that opens an empty deck", store.hasDecoy ? "Remove" : "Set") {
                            if store.hasDecoy { store.setCode(nil, decoy: true) } else { store.sheet = .passcode(decoy: true) }
                        }
                    }
                    toggle("Screen shield", "Hides chats in the app switcher and while recording", $store.settings.screenShield)
                    toggle("Alerts in the background", "Keeps the lines listening after you leave the app. Uses more battery", background)
                    toggle("Cloak messages", "Blurs messages in a chat and previews on the deck until tapped",
                           Binding(get: { store.cloaked }, set: { store.setCloak($0) }))
                    toggle("Link check", "Shows where a link really goes before it opens", $store.settings.linkCheck)
                    toggle("Block trackers in social and mail", "Takes effect the next time the app starts", $store.settings.blockTrackers)
                    toggle("Clear the clipboard after 60 seconds", "For anything copied while the app is open", $store.settings.clearClipboard)
                    toggle("Plain app icon", "Swaps the icon for one that gives nothing away",
                           Binding(get: { store.settings.plainIcon }, set: { store.setPlainIcon($0) }))
                }
                .panel()
                panic
                HStack(spacing: 8) {
                    Tag(text: "Skin")
                    Spacer()
                    ForEach(Skin.allCases, id: \.self) { skin in
                        Button(skin.rawValue.capitalized) { store.settings.skin = skin }
                            .font(.caption.weight(.semibold)).foregroundStyle(skin.color)
                            .frame(width: 64, height: 44).background(Palette.panel)
                            .overlay(Rectangle().strokeBorder(store.settings.skin == skin ? Palette.text : Palette.line,
                                                              lineWidth: store.settings.skin == skin ? 2 : 1))
                    }
                }
                if let expiry = Signing.expiry {
                    Tag(text: "Signed until \(expiry.formatted(date: .abbreviated, time: .omitted)) // alert the day before")
                }
                action("About Switchboard", "Version \(AppInfo.version), history, this phone", "Open") { store.sheet = .about }
                    .panel()
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
        }
    }

    private var background: Binding<Bool> {
        Binding(get: { store.settings.listens }, set: { store.settings.background = $0 })
    }

    private var faceID: Binding<Bool> {
        Binding(get: { store.settings.faceID }, set: { on in
            if on, !LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) {
                store.flash("Face ID is not set up on this phone.")
            } else {
                store.settings.faceID = on
            }
        })
    }

    private func label(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.text)
            Text(sub).font(.caption).foregroundStyle(Palette.muted)
        }
    }

    private func toggle(_ title: String, _ sub: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { label(title, sub) }
            .tint(store.accent).padding(.horizontal, 12).frame(minHeight: 58)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private func action(_ title: String, _ sub: String, _ button: String, _ run: @escaping () -> Void) -> some View {
        HStack {
            label(title, sub)
            Spacer()
            Button(button, action: run).font(.subheadline.weight(.semibold)).foregroundStyle(store.accent).frame(minWidth: 64, minHeight: 44)
        }
        .padding(.horizontal, 12).frame(minHeight: 58)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private var panic: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle").font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Panic wipe: hold for 3 seconds").font(.head(15)).textCase(.uppercase)
                Text("Signs out and erases every channel on this phone").font(.footnote).foregroundStyle(Palette.text)
            }
            Spacer()
        }
        .foregroundStyle(Palette.danger).padding(14).frame(minHeight: 64)
        .background(alignment: .leading) {
            GeometryReader { g in Rectangle().fill(Palette.danger.opacity(0.25)).frame(width: g.size.width * hold) }
        }
        .panel(Palette.danger)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 3) {
            hold = 0
            Task { await store.panic() }
        } onPressingChanged: { pressing in
            withAnimation(.linear(duration: pressing ? 3 : 0.2)) { hold = pressing ? 1 : 0 }
        }
        .accessibilityAddTraits(.isButton)
    }
}
