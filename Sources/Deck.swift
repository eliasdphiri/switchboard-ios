import SwiftUI
import Translation

/// Home: unread per channel, who is waiting on a reply, and one feed across every channel.
struct DeckView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Tag(text: "\(store.totalUnread) unread // \(store.waiting.count) waiting", color: store.accent)
                    Text("Ops deck").font(.head(30))
                }
                Spacer()
                Button { store.lock() } label: { Image(systemName: "lock").frame(width: 44, height: 44).panel() }
                    .foregroundStyle(store.accent).accessibilityLabel("Lock now")
            }
            if store.visible.isEmpty {
                empty
            } else {
                strip
                pinned
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        waitingPanel
                        feedList
                    }
                }
                .refreshable { store.reloadAll() }
            }
            Button { store.sheet = .command } label: {
                HStack(spacing: 8) {
                    Text(">").foregroundStyle(store.accent)
                    Text("Type a name or a command").foregroundStyle(Palette.muted)
                    Spacer()
                }
                .font(.mono(14)).padding(.horizontal, 14).frame(minHeight: 48).panel(store.accent)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Spacer()
            Text("No channels yet").font(.head(22))
            Text("Add your WhatsApp lines and other accounts in Network.")
                .foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            Button("Open Network") { store.tab = 2 }.buttonStyle(PrimaryStyle(accent: store.accent))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("\(store.totalUnread)", "All", store.accent, filled: true) {}
                ForEach(store.visible) { c in
                    chip("\(store.unread[c.id] ?? 0)", c.short, Color(hex: c.color), filled: false) { store.open(c.id) }
                }
            }
        }
    }

    /// Chats pinned to the deck: one tap opens them.
    @ViewBuilder
    private var pinned: some View {
        // Listed by the whole pin, channel and chat together: two lines can each have a chat with the same name.
        let live = store.pins.compactMap { key -> (key: String, id: UUID, chat: String)? in
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2, let id = UUID(uuidString: parts[0]), store.visible.contains(where: { $0.id == id }) else { return nil }
            return (key, id, parts[1])
        }
        if !live.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(live, id: \.key) { pin in
                        Button { store.open(pin.id, chat: pin.chat) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "pin.fill").font(.caption2).foregroundStyle(store.color(pin.id))
                                Text(pin.chat).font(.footnote.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(1)
                            }
                            .padding(.horizontal, 10).frame(minHeight: 36).panel()
                        }
                        .contextMenu { Button("Unpin") { store.togglePin(pin.id, pin.chat) } }
                    }
                }
            }
        }
    }

    private func chip(_ count: String, _ label: String, _ color: Color, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(count).font(.mono(17))
                Text(label.uppercased()).font(.mono(10)).tracking(1)
            }
            .foregroundStyle(filled ? Palette.bg : Palette.text)
            .padding(.horizontal, 10).frame(minWidth: 58, minHeight: 56)
            .background(filled ? Palette.fill(color) : AnyShapeStyle(Palette.panel))
            .overlay(Rectangle().strokeBorder(filled ? color : Palette.line))
            .overlay(alignment: .top) { Rectangle().fill(color).frame(height: 2) }
        }
    }

    @ViewBuilder
    private var waitingPanel: some View {
        if !store.waiting.isEmpty {
            VStack(spacing: 0) {
                HStack {
                    Tag(text: "Waiting on you", color: store.accent)
                    Spacer()
                    Tag(text: "Hold to clear")
                }
                .padding(.horizontal, 12).frame(minHeight: 34)
                ForEach(store.waiting.prefix(5)) { item in
                    Button { store.open(item.channel, chat: item.chat) } label: {
                        HStack(spacing: 10) {
                            Rectangle().fill(store.color(item.channel)).frame(width: 10, height: 10)
                            Text(item.chat).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(1)
                            Spacer()
                            Tag(text: store.channel(item.channel)?.short ?? "")
                            Text(item.waited).font(.mono(13)).foregroundStyle(store.accent)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 48)
                        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
                    }
                    .contextMenu { Button("No reply needed") { store.clear(item) } }
                }
            }
            .panel()
        }
    }

    private var feedList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Tag(text: "Live feed // every channel").padding(.bottom, 6)
            ForEach(store.items.prefix(40)) { FeedRow(item: $0) }
            ForEach(store.visible.filter { (store.feed[$0.id] ?? []).isEmpty }) { c in
                Button { store.open(c.id) } label: {
                    HStack(spacing: 12) {
                        Mark(text: c.service.info.tag, color: Color(hex: c.color))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(1)
                            Text(status(c)).font(.footnote).foregroundStyle(Palette.muted)
                        }
                        Spacer(minLength: 4)
                        Tag(text: c.service.info.name)
                        if let n = store.unread[c.id], n > 0 { Count(value: n, color: store.accent) }
                    }
                    .frame(minHeight: 62)
                    .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
                }
            }
        }
    }

    private func status(_ c: Channel) -> String {
        switch store.state[c.id] {
        case .failed: return "Offline, retrying"
        case .ready: return store.unlinked(c.id) ? "Not linked yet. Open to scan the code" : ((store.unread[c.id] ?? 0) > 0 ? "New activity" : "Up to date")
        default: return "Loading"
        }
    }
}

struct FeedRow: View {
    @EnvironmentObject var store: Store
    let item: FeedItem

    var body: some View {
        Button { store.open(item.channel, chat: item.chat) } label: {
            HStack(spacing: 12) {
                Mark(text: initials(item.chat), color: store.color(item.channel))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.chat).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).lineLimit(1)
                    Text(item.preview).font(.footnote).foregroundStyle(Palette.muted).lineLimit(1).blur(radius: store.cloaked ? 5 : 0)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 5) {
                    Tag(text: "\(store.channel(item.channel)?.short ?? "") \(item.when)")
                    if item.unread > 0 { Count(value: item.unread, color: store.accent) }
                }
            }
            .frame(minHeight: 62)
            .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
        }
        .contextMenu {
            Button(store.pins.contains(item.key) ? "Unpin from the deck" : "Pin to the deck") { store.togglePin(item.channel, item.chat) }
        }
    }
}

/// One channel open: the service's own page, with the tool strip underneath.
struct ChannelScreen: View {
    @EnvironmentObject var store: Store
    let id: UUID
    @State private var translating = false
    @State private var translateText = ""
    @State private var translatingDraft = false
    @State private var typing = false
    @State private var ownPage = false

    private var chatName: String { store.openChat[id] ?? "" }
    private var chatOpen: Bool { store.openChat[id] != nil }
    private var unlinked: Bool { store.unlinked(id) }
    /// A WhatsApp chat is open: WhatsApp's own header is the only bar, with the back button laid over its left end.
    private var bare: Bool { chatOpen && store.channel(id)?.service == .whatsapp }

    var body: some View {
        VStack(spacing: 0) {
            if let channel = store.channel(id) {
                if unlinked && ownPage {
                    Button("Back to the code only") { ownPage = false }.buttonStyle(OutlineStyle()).padding(8)
                }
                ZStack(alignment: .topLeading) {
                    WebHost(web: store.webView(for: channel), lot: store.lot)
                    if store.state[id] == .failed { offline } else if unlinked && !ownPage { pair }
                    if bare { back.padding(.leading, 2).padding(.top, 8) }
                }
                if let text = store.pendingText { pending(text) }
                if !unlinked { tools }
            } else {
                Text("This channel was removed.").foregroundStyle(Palette.muted).frame(maxHeight: .infinity)
            }
        }
        .background(Palette.bg)
        .background((bare ? store.bar[id] ?? Palette.bg : Palette.bg).ignoresSafeArea(edges: .top))
        .toolbar(bare ? .hidden : .visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbarBackground(Palette.panel, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    if chatOpen { store.closeChat(id) } else { store.route.removeAll() }
                } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel(chatOpen ? "Back to chats" : "Back to the deck")
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(chatName.isEmpty ? (store.channel(id)?.name ?? "") : chatName).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Tag(text: "\((chatName.isEmpty ? store.channel(id)?.group : store.channel(id)?.name) ?? "") // \(store.channel(id)?.service.info.name ?? "")")
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !chatName.isEmpty {
                    Button { store.sheet = .dossier(id, chatName) } label: { Image(systemName: "person.text.rectangle") }
                        .accessibilityLabel("Open dossier")
                }
                // Tap reloads. Hold for the screen report.
                Menu {
                    Button("Reload") { store.reload(id) }
                    Button("Screen report") { store.report() }
                } label: { Image(systemName: "arrow.clockwise") } primaryAction: { store.reload(id) }
                .accessibilityLabel("Reload")
            }
        }
        .translationPresentation(isPresented: $translating, text: translateText, replacementAction: swapDraft)
    }

    /// When it is my own draft being translated, the sheet offers to put the translation in its place.
    private var swapDraft: ((String) -> Void)? {
        guard translatingDraft else { return nil }
        return { text in Task { _ = await store.run("return window.__sbSetDraft(text)", ["text": text]) } }
    }

    /// Tap goes back to the chat list. Hold for reload and the screen report.
    private var back: some View {
        Menu {
            Button("Reload") { store.reload(id) }
            Button("Screen report") { store.report() }
        } label: {
            Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
        } primaryAction: { store.closeChat(id) }
        .foregroundStyle(store.accent).accessibilityLabel("Back to chats")
    }

    /// Shown in place of WhatsApp's pairing page: its code at full size, and the three steps.
    private var pair: some View {
        VStack(spacing: 16) {
            Tag(text: "Link this line", color: store.accent)
            Group {
                if let code = store.code[id] {
                    Image(uiImage: code).interpolation(.none).resizable().scaledToFit().padding(14).background(Color.white)
                } else {
                    VStack(spacing: 12) {
                        ProgressView().tint(store.accent)
                        Text("Waiting for WhatsApp's code").font(.footnote).foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).panel()
                }
            }
            .frame(width: 290, height: 290)
            VStack(alignment: .leading, spacing: 8) {
                Text("1. On the phone that holds this number, open WhatsApp.")
                Text("2. Go to Settings, Linked devices, Link a device.")
                Text("3. Point that phone at this code.")
            }
            .font(.subheadline).foregroundStyle(Palette.text).frame(maxWidth: .infinity, alignment: .leading)
            Text("The code renews by itself. Chats appear here as soon as the phone accepts it.").font(.footnote).foregroundStyle(Palette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            Button("Show WhatsApp's own page") { ownPage = true }.buttonStyle(OutlineStyle())
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.bg)
    }

    private var offline: some View {
        VStack(spacing: 12) {
            Text("Cannot reach this channel. Retrying every 15 seconds.").multilineTextAlignment(.center)
            Button("Retry now") { store.reload(id) }.buttonStyle(OutlineStyle()).frame(width: 160)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.bg)
    }

    private func pending(_ text: String) -> some View {
        HStack(spacing: 10) {
            Tag(text: "Text ready", color: store.accent)
            Text(text).font(.footnote).lineLimit(1)
            Spacer()
            Button("Insert") { store.insert(text) }.font(.footnote.weight(.semibold))
            Button("Discard") { store.pendingText = nil }.font(.footnote).foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 12).frame(minHeight: 44).panel(store.accent)
    }

    private var tools: some View {
        HStack(spacing: 6) {
            tool("Replies", "bolt") { store.sheet = .replies }
            tool("Remind", "clock") { store.sheet = .remind(id, chatName) }
            tool("Note", "note.text") {
                if chatName.isEmpty { store.flash("Open a chat first.") } else { store.sheet = .dossier(id, chatName) }
            }
            // My draft if I have typed one (the sheet can then replace it), else the selection, else the last message received.
            tool("Translate", "character.bubble") {
                Task {
                    let draft = await store.run("return window.__sbDraft ? window.__sbDraft() : ''") as? String ?? ""
                    var text = draft
                    if text.isEmpty { text = await selection(orLast: true) }
                    translatingDraft = !draft.isEmpty
                    if text.isEmpty { store.flash("Nothing to translate yet. Type a draft or open a chat with a message.") } else { translateText = text; translating = true }
                }
            }
            tool("More", "square.grid.2x2") { store.sheet = .tools(id, chatName) }
            if typing {
                tool("Hide keyboard", "keyboard.chevron.compact.down") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, typing ? 4 : 8).background(Palette.bg)
        // Keyboard up: the strip shrinks to icons, so the chat keeps the room.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
    }

    private func selection(orLast: Bool = false) async -> String {
        guard let channel = store.channel(id) else { return "" }
        return await store.webView(for: channel).selection(orLast: orLast)
    }

    private func tool(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).foregroundStyle(store.accent)
                if !typing { Text(title).font(.system(size: 11, weight: .medium)) }
            }
            .frame(maxWidth: .infinity, minHeight: typing ? 34 : 50).panel()
        }
        .foregroundStyle(Palette.text).accessibilityLabel(title)
    }
}

/// Hosts a channel's long-lived web view, so switching channels keeps each session loaded.
/// Shows one channel's page. When the screen closes, the page goes back to the lot instead of leaving the window.
struct WebHost: UIViewRepresentable {
    let web: ChannelWebView
    let lot: UIView
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ host: UIView, context: Context) {
        guard web.superview !== host else { return }
        host.subviews.forEach(context.coordinator.park)
        web.frame = host.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(web)
    }
    static func dismantleUIView(_ host: UIView, coordinator: Coordinator) { host.subviews.forEach(coordinator.park) }
    func makeCoordinator() -> Coordinator { Coordinator(lot: lot) }

    final class Coordinator {
        let lot: UIView
        init(lot: UIView) { self.lot = lot }
        func park(_ view: UIView) { view.frame = lot.bounds; lot.addSubview(view) }
    }
}

/// Puts the lot of off-screen channels into the window, underneath everything else.
struct ParkingLot: UIViewRepresentable {
    let lot: UIView
    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        lot.frame = host.bounds
        lot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(lot)
        return host
    }
    func updateUIView(_ host: UIView, context: Context) {}
}
