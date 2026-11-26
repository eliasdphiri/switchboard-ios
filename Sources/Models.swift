import Foundation

enum Service: String, Codable, CaseIterable, Identifiable {
    case whatsapp, telegram, instagram, x, linkedin, facebook, gmail, outlook
    var id: String { rawValue }

    /// Name, short tag, start page, and the sites that count as "inside" the service.
    var info: (name: String, tag: String, home: String, hosts: [String]) {
        switch self {
        case .whatsapp: return ("WhatsApp", "WA", "https://web.whatsapp.com/", ["whatsapp.com", "whatsapp.net"])
        case .telegram: return ("Telegram", "TG", "https://web.telegram.org/a/", ["telegram.org"])
        case .instagram: return ("Instagram", "IG", "https://www.instagram.com/", ["instagram.com", "facebook.com", "cdninstagram.com"])
        case .x: return ("X", "X", "https://x.com/home", ["x.com", "twitter.com"])
        case .linkedin: return ("LinkedIn", "IN", "https://www.linkedin.com/feed/", ["linkedin.com"])
        case .facebook: return ("Facebook", "FB", "https://m.facebook.com/", ["facebook.com", "messenger.com"])
        case .gmail: return ("Gmail", "GM", "https://mail.google.com/mail/mu/", ["google.com"])
        case .outlook: return ("Outlook", "OL", "https://outlook.live.com/mail/", ["live.com", "office.com", "microsoft.com", "microsoftonline.com"])
        }
    }
    var isMessaging: Bool { self == .whatsapp || self == .telegram }
}

struct Channel: Identifiable, Encodable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var color: String
    var hint = false
    var service = Service.whatsapp
    var group = "work"
    var burner = false
}

// Lines saved by version 1 carry only id, name, colour and hint.
extension Channel: Decodable {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        color = try c.decode(String.self, forKey: .color)
        hint = try c.decodeIfPresent(Bool.self, forKey: .hint) ?? false
        service = try c.decodeIfPresent(Service.self, forKey: .service) ?? .whatsapp
        group = try c.decodeIfPresent(String.self, forKey: .group) ?? "work"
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
    var waiting: Bool
    var stamp: Date

    var waited: String {
        let minutes = max(0, Int(Date().timeIntervalSince(stamp) / 60))
        if minutes < 60 { return "\(minutes) min" }
        return minutes < 2880 ? "\(minutes / 60) h" : "\(minutes / 1440) d"
    }
}

/// Turns the time text a chat list shows ("14:02", "Yesterday", "Monday", "18/11/2026") into a date.
enum TimeGuess {
    static func date(_ raw: String, now: Date = Date()) -> Date {
        let cal = Calendar.current
        let t = raw.lowercased().trimmingCharacters(in: .whitespaces)
        let day: TimeInterval = 86400
        if let colon = t.firstIndex(of: ":") {
            let h = Int(t[..<colon].filter(\.isNumber).suffix(2)) ?? 0
            let m = Int(t[t.index(after: colon)...].prefix(2)) ?? 0
            let hour = t.contains("pm") && h < 12 ? h + 12 : (t.contains("am") && h == 12 ? 0 : h)
            let d = cal.date(bySettingHour: min(hour, 23), minute: min(m, 59), second: 0, of: now) ?? now
            return d > now.addingTimeInterval(120) ? d.addingTimeInterval(-day) : d
        }
        let noon = cal.startOfDay(for: now).addingTimeInterval(day / 2)
        if t == "yesterday" { return noon.addingTimeInterval(-day) }
        if let i = cal.weekdaySymbols.firstIndex(where: { $0.lowercased() == t }) {
            let back = (cal.component(.weekday, from: now) - (i + 1) + 7) % 7
            return noon.addingTimeInterval(-day * Double(back == 0 ? 7 : back))
        }
        let f = DateFormatter()
        for format in ["dd/MM/yyyy", "d/M/yyyy", "MM/dd/yyyy", "d/M/yy", "yyyy-MM-dd"] {
            f.dateFormat = format
            if let d = f.date(from: t), d <= now { return d }
        }
        return now.addingTimeInterval(-day * 365)
    }
}
