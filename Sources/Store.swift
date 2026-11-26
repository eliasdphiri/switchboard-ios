import SwiftUI
import WebKit
import UserNotifications

enum LoadState { case loading, ready, failed }
enum Focus: String, CaseIterable, Codable { case everything, work, personal, quiet }

struct Settings: Codable {
    var faceID = false
    var screenShield = true
    var linkCheck = true
    var blockTrackers = true
    var clearClipboard = true
    var plainIcon = false
    var skin = Skin.ice
    var focus = Focus.everything
}

enum Sheet: Identifiable {
    case command, newChat, replies
    case add(Service)
    case remind(UUID?, String)
    case relay(String)
    case dossier(UUID, String)
    case passcode(decoy: Bool)
    case link(LinkReport)
    var id: String { String(describing: self) }
}

@MainActor
final class Store: ObservableObject {
    @Published var channels: [Channel] {
        didSet { defaults.set(try? JSONEncoder().encode(channels.filter { !$0.burner }), forKey: "lines") }
    }
    @Published var saved: Saved { didSet { defaults.set(try? JSONEncoder().encode(saved), forKey: "saved") } }
    @Published var settings: Settings { didSet { defaults.set(try? JSONEncoder().encode(settings), forKey: "settings") } }
    @Published var unread: [UUID: Int] = [:]
    @Published var state: [UUID: LoadState] = [:]
    @Published var openChat: [UUID: String] = [:]
    @Published var feed: [UUID: [FeedItem]] = [:]
    @Published var locked = false
    @Published var decoy = false
    @Published var route: [UUID] = []
    @Published var tab = 0
    @Published var sheet: Sheet?
    @Published var pendingText: String?
    @Published var toast: String?
    @Published var hasCode = Passcode.isSet
    @Published var hasDecoy = Passcode.hasDecoy

    private let defaults = UserDefaults.standard
    private var views: [UUID: ChannelWebView] = [:]
    private var decoyIDs: Set<UUID> = []
    private var rules: WKContentRuleList?
    private var arrival: (UUID, String, String)?
    private var clipCount = UIPasteboard.general.changeCount
    private var started = false

    init() {
        func load<T: Decodable>(_ key: String) -> T? {
            UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        channels = load("lines") ?? []
        saved = load("saved") ?? Saved()
        settings = load("settings") ?? Settings(faceID: UserDefaults.standard.bool(forKey: "faceID"))
        locked = settings.faceID || Passcode.isSet
    }

    // MARK: what the screens show

    var accent: Color { settings.skin.color }
    var lockEnabled: Bool { settings.faceID || hasCode }
    var visible: [Channel] {
        if decoy { return channels.filter { decoyIDs.contains($0.id) } }
        switch settings.focus {
        case .everything: return channels
        case .work: return channels.filter { $0.group == "work" }
        case .personal: return channels.filter { $0.group == "personal" }
        case .quiet: return channels.filter { $0.service.isMessaging }
        }
    }
    var items: [FeedItem] { visible.flatMap { feed[$0.id] ?? [] }.sorted { $0.stamp > $1.stamp } }
    var waiting: [FeedItem] { items.filter(\.waiting).sorted { $0.stamp < $1.stamp } }
    var totalUnread: Int { visible.reduce(0) { $0 + (unread[$1.id] ?? 0) } }
    var replies: [Reply] { decoy ? [] : saved.replies }
    var followUps: [FollowUp] { decoy ? [] : saved.followUps.sorted { $0.due < $1.due } }
    func notes(_ channel: UUID, _ chat: String) -> [Note] {
        decoy ? [] : saved.notes.filter { $0.channel == channel && $0.chat == chat }
    }
    func channel(_ id: UUID) -> Channel? { channels.first { $0.id == id } }
    func color(_ id: UUID) -> Color { Color(hex: channel(id)?.color ?? "#C9D1D9") }

    // MARK: start-up

    func start() {
        guard !started else { return }
        started = true
        Alerts.shared.store = self
        UNUserNotificationCenter.current().delegate = Alerts.shared
        channels.forEach { _ = webView(for: $0) }
        Task {
            rules = await Shield.rules()
            guard let rules, settings.blockTrackers else { return }
            for view in views.values where view.channel.service != .whatsapp {
                view.configuration.userContentController.add(rules)
            }
        }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.watchClipboard() }
        }
        scheduleSigningAlert()
    }

    // MARK: channels

    func webView(for channel: Channel) -> ChannelWebView {
        if let view = views[channel.id] { return view }
        let view = ChannelWebView(channel: channel, store: self, rules: settings.blockTrackers ? rules : nil)
        views[channel.id] = view
        return view
    }

    @discardableResult
    func add(_ service: Service, name: String, color: String, group: String = "work", burner: Bool = false) -> UUID {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let title = trimmed.isEmpty ? service.info.name : String(trimmed.prefix(24))
        var channel = Channel(name: title, color: color, service: service, group: group, burner: burner || decoy)
        channel.hint = service == .whatsapp
        if decoy { decoyIDs.insert(channel.id) }
        channels.append(channel)
        _ = webView(for: channel)
        return channel.id
    }

    func update(_ id: UUID, _ change: (inout Channel) -> Void) {
        guard let i = channels.firstIndex(where: { $0.id == id }) else { return }
        change(&channels[i])
    }

    func remove(_ id: UUID) async {
        let burner = channel(id)?.burner ?? false
        views.removeValue(forKey: id)?.teardown()
        route.removeAll { $0 == id }
        channels.removeAll { $0.id == id }
        unread[id] = nil; state[id] = nil; openChat[id] = nil; feed[id] = nil
        saved.followUps.filter { $0.channel == id }.forEach(finish)
        saved.notes.removeAll { $0.channel == id }
        guard !burner else { return }
        for _ in 0..<3 {
            if (try? await WKWebsiteDataStore.remove(forIdentifier: id)) != nil { return }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func burner() {
        let id = add(.whatsapp, name: "Burner", color: "#FF8A8A", burner: true)
        open(id)
    }

    func reload(_ id: UUID) { views[id]?.reloadHome() }
    func reloadAll() { views.values.forEach { $0.reloadHome() } }
    func closeChat(_ id: UUID) { views[id]?.closeChat() }

    func open(_ id: UUID, chat: String? = nil) {
        sheet = nil
        if route.last != id { route = [id] }
        guard let chat, !chat.isEmpty, let view = views[id] else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            await view.openChat(chat)
        }
    }

    func newChat(line: UUID, phone: String, text: String) {
        views[line]?.newChat(phone: phone, text: text)
        open(line)
    }

    /// Called by a channel's page: which chat is open, and what its chat list shows.
    func received(_ id: UUID, _ body: [String: Any]) {
        if let chat = body["chat"] as? Bool { openChat[id] = chat ? (body["title"] as? String ?? "") : nil }
        guard let rows = body["feed"] as? [[String: Any]] else { return }
        feed[id] = rows.enumerated().compactMap { i, row in
            guard let name = row["name"] as? String, !name.isEmpty else { return nil }
            let time = row["time"] as? String ?? ""
            return FeedItem(id: "\(id)|\(i)|\(name)", channel: id, chat: name, preview: row["preview"] as? String ?? "", time: time,
                            unread: row["unread"] as? Int ?? 0, waiting: !(row["out"] as? Bool ?? true),
                            stamp: TimeGuess.date(time).addingTimeInterval(-Double(i)))
        }
    }

    // MARK: text tools

    func insert(_ text: String) {
        guard let view = route.last.flatMap({ views[$0] }) else {
            pendingText = text
            flash("Text ready. Open a chat, then tap Insert.")
            return
        }
        Task {
            if await view.insert(text) { pendingText = nil; return }
            UIPasteboard.general.string = text
            flash("Copied. Paste it into the message box.")
        }
    }

    func flash(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(3))
            if toast == text { toast = nil }
        }
    }

    func external(_ url: URL) {
        if settings.linkCheck { sheet = .link(LinkReport(url)) } else { UIApplication.shared.open(url) }
    }

    // MARK: follow-ups and notes

    func addFollowUp(_ item: FollowUp) {
        saved.followUps.append(item)
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let content = UNMutableNotificationContent()
        content.title = item.chat.isEmpty ? (channel(item.channel)?.name ?? "Follow-up") : item.chat
        content.body = item.message.isEmpty ? (item.note.isEmpty ? "Time to follow up." : item.note) : "Your message is ready to send."
        content.sound = .default
        content.userInfo = ["channel": item.channel.uuidString, "chat": item.chat, "message": item.message]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(5, item.due.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: item.id.uuidString, content: content, trigger: trigger))
    }

    func finish(_ item: FollowUp) {
        saved.followUps.removeAll { $0.id == item.id }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [item.id.uuidString])
    }

    func act(on item: FollowUp) {
        if !item.message.isEmpty { pendingText = item.message }
        tab = 0
        open(item.channel, chat: item.chat)
    }

    func arrive(channel id: UUID, chat: String, message: String) {
        if locked { arrival = (id, chat, message); return }
        guard channel(id) != nil else { return }
        if !message.isEmpty { pendingText = message }
        tab = 0
        open(id, chat: chat)
    }

    func addNote(_ channel: UUID, _ chat: String, _ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { saved.notes.insert(Note(channel: channel, chat: chat, text: trimmed), at: 0) }
    }

    // MARK: lock, decoy, wipe

    func leave() {
        let burners = channels.filter(\.burner).map(\.id)
        decoyIDs = []
        Task { for id in burners { await remove(id) } }
        if lockEnabled { locked = true; decoy = false; route = []; sheet = nil }
    }

    func lock() {
        if lockEnabled { leave() } else { flash("Turn on Face ID or set a passcode in the Vault first.") }
    }

    func unlock(decoy asDecoy: Bool = false) {
        decoy = asDecoy
        locked = false
        guard let a = arrival, !asDecoy else { return }
        arrival = nil
        arrive(channel: a.0, chat: a.1, message: a.2)
    }

    func setCode(_ code: String?, decoy asDecoy: Bool) {
        Passcode.set(code, decoy: asDecoy)
        if code == nil, !asDecoy { Passcode.set(nil, decoy: true) }
        hasCode = Passcode.isSet
        hasDecoy = Passcode.hasDecoy
    }

    /// Erases every channel, note, reply, follow-up and code from this phone.
    func panic() async {
        route = []; sheet = nil
        for id in channels.map(\.id) { await remove(id) }
        saved = Saved()
        settings = Settings()
        setCode(nil, decoy: false)
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UIPasteboard.general.items = []
        if UIApplication.shared.alternateIconName != nil { try? await UIApplication.shared.setAlternateIconName(nil) }
        tab = 0
        flash("Wiped. Every channel is gone from this phone.")
    }

    func setPlainIcon(_ on: Bool) {
        settings.plainIcon = on
        UIApplication.shared.setAlternateIconName(on ? "AppIconPlain" : nil) { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor in
                self?.settings.plainIcon = !on
                self?.flash("The icon could not be changed on this install.")
            }
        }
    }

    // MARK: housekeeping

    private func watchClipboard() {
        let count = UIPasteboard.general.changeCount
        guard settings.clearClipboard, count != clipCount else { return }
        clipCount = count
        Task {
            try? await Task.sleep(for: .seconds(60))
            guard UIPasteboard.general.changeCount == count else { return }
            UIPasteboard.general.items = []
            clipCount = UIPasteboard.general.changeCount
        }
    }

    private func scheduleSigningAlert() {
        guard let expiry = Signing.expiry else { return }
        let content = UNMutableNotificationContent()
        content.title = "Switchboard signing runs out tomorrow"
        content.body = "Refresh it from Sideloadly on your PC to keep the app working."
        let wait = expiry.addingTimeInterval(-86400).timeIntervalSinceNow
        guard wait > 60 else { return }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "signing", content: content, trigger: trigger))
    }
}
