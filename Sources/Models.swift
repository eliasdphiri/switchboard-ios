import Foundation

enum Service: String, Codable, CaseIterable, Identifiable {
    case whatsapp, telegram, wechat, messenger, instagram, x, linkedin, facebook, gmail, outlook, web
    var id: String { rawValue }

    /// Name, short tag, start page, and the sites that count as "inside" the service.
    var info: (name: String, tag: String, home: String, hosts: [String]) {
        switch self {
        case .whatsapp: return ("WhatsApp", "WA", "https://web.whatsapp.com/", ["whatsapp.com", "whatsapp.net"])
        case .telegram: return ("Telegram", "TG", "https://web.telegram.org/a/", ["telegram.org"])
        case .wechat: return ("WeChat", "WC", "https://web.wechat.com/", ["wechat.com", "qq.com"])
        case .messenger: return ("Messenger", "MS", "https://www.messenger.com/", ["messenger.com", "facebook.com"])
        case .web: return ("Other site", "WEB", "https://duckduckgo.com/", [])
        case .instagram: return ("Instagram", "IG", "https://www.instagram.com/", ["instagram.com", "facebook.com", "cdninstagram.com"])
        case .x: return ("X", "X", "https://x.com/home", ["x.com", "twitter.com"])
        case .linkedin: return ("LinkedIn", "IN", "https://www.linkedin.com/feed/", ["linkedin.com"])
        case .facebook: return ("Facebook", "FB", "https://m.facebook.com/", ["facebook.com", "messenger.com"])
        case .gmail: return ("Gmail", "GM", "https://mail.google.com/mail/mu/", ["google.com"])
        case .outlook: return ("Outlook", "OL", "https://outlook.live.com/mail/", ["live.com", "office.com", "microsoft.com", "microsoftonline.com"])
        }
    }
    var isMessaging: Bool { [.whatsapp, .telegram, .wechat, .messenger].contains(self) }
    /// Built for a computer screen: loaded as a desktop page, then fitted to the phone.
    var desktop: Bool { [.whatsapp, .wechat, .messenger].contains(self) }
}

struct Channel: Identifiable, Encodable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var color: String
    var service = Service.whatsapp
    var group = "work"
    var burner = false
    /// Start page for an "Other site" channel.
    var address: String?

    var home: URL { URL(string: address ?? service.info.home) ?? URL(string: "https://duckduckgo.com/")! }

    /// Short enough for a chip: "CAT S62 Pro" gives "CAT S62", a phone number gives its last four digits.
    var short: String {
        if name.count <= 8 { return name }
        if !name.contains(where: \.isLetter) { return "…" + String(name.filter(\.isNumber).suffix(4)) }
        let two = name.split(separator: " ").prefix(2).joined(separator: " ")
        return two.count <= 9 ? two : String(name.prefix(8))
    }
}

// Lines saved by version 1 carry only id, name and colour.
extension Channel: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        color = try c.decode(String.self, forKey: .color)
        service = try c.decodeIfPresent(Service.self, forKey: .service) ?? .whatsapp
        group = try c.decodeIfPresent(String.self, forKey: .group) ?? "work"
        address = try c.decodeIfPresent(String.self, forKey: .address)
        burner = false
    }
}

struct Reply: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var text: String
}

struct FollowUp: Identifiable, Codable, Hashable {
    var id = UUID()
    var channel: UUID
    var chat: String
    var note: String
    var message: String
    var due: Date
}

struct Note: Identifiable, Codable, Hashable {
    var id = UUID()
    var channel: UUID
    var chat: String
    var text: String
    var date = Date()
}

struct Saved: Codable {
    var replies: [Reply] = []
    var followUps: [FollowUp] = []
    var notes: [Note] = []
}

/// One row read from a channel's chat list.
struct FeedItem: Identifiable, Hashable {
    var id: String
    var channel: UUID
    var chat: String
    var preview: String
    var time: String
    var unread: Int
    var out: Bool?      // true: my message is the last one. false: theirs is. nil: the list did not say.
    var stamp: Date

    var key: String { "\(channel)|\(chat)" }

    /// The time as WhatsApp shows it for today, the weekday for this week, the date before that.
    var when: String {
        guard stamp > .distantPast, !Calendar.current.isDateInToday(stamp) else { return time }
        let f = DateFormatter()
        f.dateFormat = Date().timeIntervalSince(stamp) < 6 * 86400 ? "EEE" : "d MMM"
        return f.string(from: stamp)
    }

    var waited: String {
        guard stamp > .distantPast else { return "new" }
        let minutes = max(0, Int(Date().timeIntervalSince(stamp) / 60))
        if minutes < 60 { return "\(minutes) min" }
        return minutes < 2880 ? "\(minutes / 60) h" : "\(minutes / 1440) d"
    }
}
