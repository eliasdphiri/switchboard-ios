import SwiftUI
import WebKit
import UserNotifications
import AVFoundation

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
    var lockDelay: Double?
    var cloak: Bool?
    var background: Bool?
    // Alerts. All optional, so settings saved by an earlier version still load.
    var alerts: Bool?
    var preview: Bool?
    var appSound: Bool?
    var badge: Bool?
    var tone: String?
    var followTone: String?
    /// A tone of its own for a line, by the line's id.
    var tones: [String: String]?
    var quiet: Bool?
    var quietFrom: Int?
    var quietTo: Int?
    var mainTone: Tone { Tone(rawValue: tone ?? "") ?? .standard }
    var reminderTone: Tone { Tone(rawValue: followTone ?? "") ?? .standard }
    /// Inside quiet hours, which may run past midnight. Times are minutes after midnight.
    var quietNow: Bool {
        guard quiet == true else { return false }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let now = (parts.hour ?? 0) * 60 + (parts.minute ?? 0), from = quietFrom ?? 22 * 60, to = quietTo ?? 6 * 60
        return from <= to ? (now >= from && now < to) : (now >= from || now < to)
    }
    /// Keep the lines listening for new messages while the app is in the background.
    var listens: Bool { background ?? true }
    /// Seconds the app may be away before it locks and burners are wiped.
    var grace: Double { lockDelay ?? 30 }
}

enum Sheet: Identifiable {
    case command, newChat, replies, about, burner
    case report(String)
    case transcript(String)
    case tools(UUID, String)
    case add(Service)
    case edit(Channel)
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
    @Published var settings: Settings {
        didSet {
            Palette.skin = settings.skin
            Alerts.shared.sound = settings.appSound ?? true
            defaults.set(try? JSONEncoder().encode(settings), forKey: "settings")
            if oldValue.badge != settings.badge { UNUserNotificationCenter.current().setBadgeCount(settings.badge == false ? 0 : totalUnread) }
        }
    }
    /// Chats cleared from "waiting on you", with the time they were cleared.
    @Published var cleared: [String: Double] { didSet { defaults.set(cleared, forKey: "cleared") } }
    @Published var linked: [UUID: Bool] = [:]
    /// Chats pinned to the deck, as "channel|chat".
    @Published var pins: [String] { didSet { defaults.set(pins, forKey: "pins") } }
    /// True after the lock button, so the lock screen waits for a tap and does not open again at once.
    @Published var heldLocked = false
    private var leftAt: Date?
    /// Every channel that is not on screen sits here, inside the window, so its page keeps running and can announce new messages.
    let lot = UIView()
    private var lastAlert: [UUID: Date] = [:]
    private var silence: AVAudioPlayer?
    private var audioBefore: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    /// The WhatsApp Web version each linked line is running, for the About screen.
    @Published var webVersion: [UUID: String] = [:]
    /// The pairing code WhatsApp is showing for a line that is not linked yet.
    @Published var code: [UUID: UIImage] = [:]
    /// Lines that have been linked at least once, so a slow start is not mistaken for a line that needs pairing.
    private var linkedOnce: Set<String> { didSet { defaults.set(Array(linkedOnce), forKey: "linkedOnce") } }
    /// Removed channels whose profile is still to be erased from the phone. Saved, so an erase that was cut short is finished at the next start.
    private var doomed: Set<String> { didSet { defaults.set(Array(doomed), forKey: "doomed") } }
    /// Colour of the open chat's own header, so the status bar area can match it.
    @Published var bar: [UUID: Color] = [:]
    /// Whose message was last in a chat, as read while that chat was open.
    @Published var seen: [String: (out: Bool, at: Date)] = [:]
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
        cleared = UserDefaults.standard.dictionary(forKey: "cleared") as? [String: Double] ?? [:]
        pins = UserDefaults.standard.stringArray(forKey: "pins") ?? []
        linkedOnce = Set(UserDefaults.standard.stringArray(forKey: "linkedOnce") ?? (load("lines") ?? [Channel]()).map(\.id.uuidString))
        doomed = Set(UserDefaults.standard.stringArray(forKey: "doomed") ?? [])
        locked = settings.faceID || Passcode.isSet
        Palette.skin = settings.skin
    }

    // MARK: what the screens show

    var accent: Color { settings.skin.color }
    var cloaked: Bool { settings.cloak ?? false }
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
    var waiting: [FeedItem] { items.filter(waits).sorted { $0.stamp < $1.stamp } }

    /// Waiting on me: unread, or the other side spoke last within the past week. A cleared chat stays out until a newer message.
    func waits(_ item: FeedItem) -> Bool {
        if let at = cleared[item.key], at >= item.stamp.timeIntervalSince1970 { return false }
        if item.unread > 0 { return true }
        guard item.chat != "WhatsApp", item.stamp > Date().addingTimeInterval(-7 * 86400) else { return false }
        if let last = seen[item.key], last.at >= item.stamp { return !last.out }
        return item.out == false
    }
    func clear(_ item: FeedItem) { cleared[item.key] = Date().timeIntervalSince1970 }
    var totalUnread: Int { visible.reduce(0) { $0 + (unread[$1.id] ?? 0) } }
    var replies: [Reply] { decoy ? [] : saved.replies }
    var followUps: [FollowUp] { decoy ? [] : saved.followUps.sorted { $0.due < $1.due } }
    func notes(_ channel: UUID, _ chat: String) -> [Note] {
        decoy ? [] : saved.notes.filter { $0.channel == channel && $0.chat == chat }
    }
    func channel(_ id: UUID) -> Channel? { channels.first { $0.id == id } }
    /// A WhatsApp line that still needs its pairing code scanned.
    func unlinked(_ id: UUID) -> Bool {
        channel(id)?.service == .whatsapp && (linked[id] == false || (linked[id] == nil && !linkedOnce.contains(id.uuidString)))
    }
    func color(_ id: UUID) -> Color { Color(hex: channel(id)?.color ?? "#C9D1D9") }

    // MARK: start-up

    func start() {
        guard !started else { return }
        started = true
        Alerts.shared.store = self
        Alerts.shared.sound = settings.appSound ?? true
        UNUserNotificationCenter.current().delegate = Alerts.shared
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        // A phone call stops the silent sound that keeps the app listening. Start it again when the call ends.
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.silence?.play() }
        }
        channels.forEach { _ = webView(for: $0) }
        ChannelWebView.clearDownloads()
        // Profiles of channels removed earlier, if the app closed before they could be erased.
        let leftovers = doomed.compactMap(UUID.init(uuidString:)).filter { id in !channels.contains { $0.id == id } }
        Task {
            for id in leftovers { _ = try? await WKWebsiteDataStore.remove(forIdentifier: id) }
            doomed.subtract(leftovers.map(\.uuidString))
        }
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
        view.frame = lot.bounds.isEmpty ? UIScreen.main.bounds : lot.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        lot.addSubview(view)
        return view
    }

    // MARK: alerts

    /// A channel's page announced a new message. Raised as an iOS alert, unless that chat is the one on screen.
    func alert(_ id: UUID, from sender: String, text: String) {
        guard let channel = channel(id), visible.contains(where: { $0.id == id }), settings.focus != .quiet, settings.alerts != false else { return }
        lastAlert[id] = Date()
        if !locked, UIApplication.shared.applicationState == .active, route.last == id, sender.isEmpty || openChat[id] == sender { return }
        let content = UNMutableNotificationContent()
        // Cloak on, or previews off: the alert names the line only.
        let plain = cloaked || settings.preview == false
        content.title = plain || sender.isEmpty ? channel.name : sender
        content.subtitle = plain || sender.isEmpty ? "" : channel.name
        content.body = plain || text.isEmpty ? "New message" : text
        let tone = Tone(rawValue: settings.tones?[id.uuidString] ?? "") ?? settings.mainTone
        content.sound = settings.quietNow ? nil : tone.sound
        content.threadIdentifier = id.uuidString
        content.userInfo = ["channel": id.uuidString, "chat": sender, "message": ""]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// A channel's unread count changed. If it rose and the page did not announce the message itself, say which line it is on.
    func counted(_ id: UUID, _ count: Int, rose: Bool) {
        unread[id] = count
        UNUserNotificationCenter.current().setBadgeCount(settings.badge == false ? 0 : totalUnread)
        guard rose else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            if Date().timeIntervalSince(lastAlert[id] ?? .distantPast) > 6 { alert(id, from: "", text: "\(count) unread") }
        }
    }

    /// In the background iOS freezes an app and its pages within seconds. A silent sound that mixes with other audio keeps the app awake,
    /// and a call left open into each page keeps the lines awake, so a new message can still raise an alert.
    private func listen(_ on: Bool) {
        let session = AVAudioSession.sharedInstance()
        if on, settings.listens, silence == nil {
            audioBefore = (session.category, session.mode, session.categoryOptions)
            try? session.setCategory(.playback, mode: .default, options: .mixWithOthers)
            try? session.setActive(true)
            silence = try? AVAudioPlayer(data: Silence.wav)
            silence?.numberOfLoops = -1
            silence?.play()
            for view in views.values { view.stayAwake { [weak self] in self?.silence != nil } }
        } else if !on, silence != nil {
            silence?.stop()
            silence = nil
            // Hand the sound system back as it was, so voice notes and calls in a channel find it as they left it.
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            if let was = audioBefore { try? session.setCategory(was.0, mode: was.1, options: was.2) }
        }
    }

    @discardableResult
    func add(_ service: Service, name: String, color: String, group: String = "work", burner: Bool = false, address: String = "") -> UUID {
        let trimmed = name.trimmingCharacters(in: .whitespaces), site = address.trimmingCharacters(in: .whitespaces)
        let title = trimmed.isEmpty ? service.info.name : String(trimmed.prefix(24))
        var channel = Channel(name: title, color: color, service: service, group: group, burner: burner || decoy)
        if !site.isEmpty { channel.address = site.contains("://") ? site : "https://" + site }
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
        let kept = forget(id)
        await clearAlerts(for: id)
        if kept { await erase(id) }
    }

    /// Takes a channel out of the app at once, with everything kept about it. True when it has a saved profile that still has to be erased.
    private func forget(_ id: UUID) -> Bool {
        let burner = channel(id)?.burner ?? false
        views.removeValue(forKey: id)?.teardown()
        route.removeAll { $0 == id }
        channels.removeAll { $0.id == id }
        unread[id] = nil; state[id] = nil; openChat[id] = nil; feed[id] = nil; linked[id] = nil; bar[id] = nil; code[id] = nil; webVersion[id] = nil
        lastAlert[id] = nil
        linkedOnce.remove(id.uuidString)
        saved.followUps.filter { $0.channel == id }.forEach(finish)
        saved.notes.removeAll { $0.channel == id }
        let own = id.uuidString + "|"
        pins.removeAll { $0.hasPrefix(own) }
        if cleared.keys.contains(where: { $0.hasPrefix(own) }) { cleared = cleared.filter { !$0.key.hasPrefix(own) } }
        seen = seen.filter { !$0.key.hasPrefix(own) }
        if settings.tones?[id.uuidString] != nil { settings.tones?[id.uuidString] = nil }
        if !burner { doomed.insert(id.uuidString) }
        return !burner
    }

    /// Erases a removed channel's profile. iOS refuses for as long as the channel's page is still closing down, which can take
    /// some seconds after the app has been in the background, so it is tried for half a minute. What is left is erased at the next start.
    private func erase(_ id: UUID) async {
        for _ in 0..<30 {
            if (try? await WKWebsiteDataStore.remove(forIdentifier: id)) != nil { doomed.remove(id.uuidString); return }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Takes a removed channel's alerts off the lock screen and out of Notification Centre.
    private func clearAlerts(for id: UUID) async {
        let center = UNUserNotificationCenter.current()
        let old = await center.deliveredNotifications().filter { $0.request.content.threadIdentifier == id.uuidString }.map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: old)
    }

    /// A throwaway session of any service: never saved, erased when the app locks or closes.
    func burner(_ service: Service, address: String = "") {
        open(add(service, name: service == .web ? "Burner site" : "Burner \(service.info.name)", color: "#FF8A8A", burner: true, address: address))
    }

    /// Runs one of the page's tools in the open channel.
    @discardableResult
    func run(_ js: String, _ arguments: [String: Any] = [:]) async -> Any? {
        guard let view = route.last.flatMap({ views[$0] }) else { return nil }
        return await view.run(js, arguments)
    }

    func setCloak(_ on: Bool) {
        settings.cloak = on
        views.values.forEach { $0.cloak(on) }
    }

    func togglePin(_ channel: UUID, _ chat: String) {
        let key = "\(channel)|\(chat)"
        if let i = pins.firstIndex(of: key) { pins.remove(at: i) } else { pins.append(key) }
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

    /// Called by a channel's page: whether it is linked, which chat is open, who spoke last in it, and what its chat list shows.
    func received(_ id: UUID, _ body: [String: Any]) {
        if let on = body["linked"] as? Bool {
            linked[id] = on
            if on { code[id] = nil; linkedOnce.insert(id.uuidString); views[id]?.cloak(cloaked); views[id]?.settled = Date() }
            views[id]?.fit(linked: on, wide: 0)
        }
        if let version = body["version"] as? String { webVersion[id] = version }
        if let wide = body["wide"] as? Double, linked[id] != true { views[id]?.fit(linked: false, wide: wide) }
        if let picture = body["qr"] as? String, let comma = picture.firstIndex(of: ","),
           let data = Data(base64Encoded: String(picture[picture.index(after: comma)...])) { code[id] = UIImage(data: data) }
        if let chat = body["chat"] as? Bool { openChat[id] = chat ? (body["title"] as? String ?? "") : nil }
        if let note = body["notify"] as? [String: Any] { alert(id, from: note["title"] as? String ?? "", text: note["body"] as? String ?? "") }
        if let rgb = body["bar"] as? String {
            let n = rgb.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
            bar[id] = rgb.hasPrefix("rgb") && n.count >= 3 && (n.count < 4 || n[3] > 0.5) ? Color(red: n[0] / 255, green: n[1] / 255, blue: n[2] / 255) : nil
        }
        if let last = body["last"] as? [String: Any], let name = last["name"] as? String, let out = last["out"] as? Bool {
            seen["\(id)|\(name)"] = (out, Date())
        }
        guard let rows = body["feed"] as? [[String: Any]] else { return }
        let ticks = body["ticks"] as? Bool ?? false
        feed[id] = rows.enumerated().compactMap { i, row in
            guard let name = row["name"] as? String, !name.isEmpty else { return nil }
            let ms = row["stamp"] as? Double ?? 0
            let stamp = ms > 0 ? Date(timeIntervalSince1970: ms / 1000 - Double(i)) : Date.distantPast
            return FeedItem(id: "\(id)|\(i)|\(name)", channel: id, chat: name, preview: row["preview"] as? String ?? "",
                            time: row["time"] as? String ?? "", unread: row["unread"] as? Int ?? 0,
                            out: ticks ? (row["out"] as? Bool) : nil, stamp: stamp)
        }
    }

    /// Layout facts from the open channel's page, for fixing screen problems.
    func report() {
        guard let view = route.last.flatMap({ views[$0] }) else { return }
        Task { sheet = .report(await view.report()) }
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

    /// Sends one alert with the message tone, so it can be heard as it will arrive.
    func testAlert() {
        let content = UNMutableNotificationContent()
        content.title = "Switchboard"
        content.body = "This is how a new message will sound."
        content.sound = settings.quietNow ? nil : settings.mainTone.sound
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "test", content: content, trigger: trigger))
        flash(settings.quietNow ? "Test alert in 5 seconds. Quiet hours are on, so it will be silent." : "Test alert in 5 seconds.")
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
        content.sound = settings.reminderTone.sound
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
        if lockEnabled { heldLocked = true; leave() } else { flash("Turn on Face ID or set a passcode in the Vault first.") }
    }

    /// The app went to the background. It locks now, or after the chosen delay once it comes back.
    func away() {
        listen(true)
        leftAt = Date()
        if settings.grace == 0 { leave() }
    }

    func back() {
        listen(false)
        if let left = leftAt, Date().timeIntervalSince(left) >= settings.grace { leave() }
        if leftAt != nil { heldLocked = false }
        leftAt = nil
    }

    func unlock(decoy asDecoy: Bool = false) {
        decoy = asDecoy
        locked = false
        heldLocked = false
        // Text made ready before the lock belongs to the real deck. The decoy deck must not show it.
        if asDecoy { pendingText = nil }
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

    /// Erases every channel, note, reply, follow-up, alert, download and code from this phone.
    func panic() async {
        route = []; sheet = nil
        // Everything the app shows or keeps goes first, in one step. The saved profiles are erased after that, since iOS can make that wait.
        var profiles: [UUID] = []
        for id in channels.map(\.id) where forget(id) { profiles.append(id) }
        saved = Saved()
        cleared = [:]
        pins = []
        seen = [:]
        pendingText = nil
        arrival = nil
        settings = Settings()
        setCode(nil, decoy: false)
        defaults.removeObject(forKey: "dialCode")
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        try? await center.setBadgeCount(0)
        UIPasteboard.general.items = []
        ChannelWebView.clearDownloads()
        if UIApplication.shared.alternateIconName != nil { try? await UIApplication.shared.setAlternateIconName(nil) }
        tab = 0
        flash("Wiped. Every channel is gone from this phone.")
        for id in profiles { await erase(id) }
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

enum Silence {
    /// One second of silence as a sound file, built in memory.
    static let wav: Data = {
        let samples: UInt32 = 8000
        var data = Data()
        func put<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); put(36 + samples); data.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(samples); put(samples); put(UInt16(1)); put(UInt16(8))
        data.append(contentsOf: Array("data".utf8)); put(samples)
        data.append(Data(repeating: 128, count: Int(samples)))
        return data
    }()
}
