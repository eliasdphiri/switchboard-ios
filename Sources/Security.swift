import SwiftUI
import WebKit
import CryptoKit
import UserNotifications

enum Keychain {
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "switchboard", kSecAttrAccount as String: key]
    }
    static func set(_ value: String?, _ key: String) {
        SecItemDelete(query(key) as CFDictionary)
        guard let value else { return }
        var add = query(key)
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        var find = query(key)
        find[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(find as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// The app's own six-digit code and the decoy code. Only hashes are kept, in the Keychain.
enum Passcode {
    static func hash(_ code: String) -> String {
        SHA256.hash(data: Data(("switchboard:" + code).utf8)).map { String(format: "%02x", $0) }.joined()
    }
    static var isSet: Bool { Keychain.get("code") != nil }
    static var hasDecoy: Bool { Keychain.get("decoy") != nil }
    static func set(_ code: String?, decoy: Bool = false) { Keychain.set(code.map(hash), decoy ? "decoy" : "code") }
    /// 1 for the real code, 2 for the decoy, 0 for neither.
    static func check(_ code: String) -> Int {
        let h = hash(code)
        return h == Keychain.get("code") ? 1 : (h == Keychain.get("decoy") ? 2 : 0)
    }
}

enum Signing {
    /// When the current signing runs out, read from the profile inside the app.
    static var expiry: Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<plist".utf8)), let end = data.range(of: Data("</plist>".utf8)),
              let plist = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil),
              let dict = plist as? [String: Any] else { return nil }
        return dict["ExpirationDate"] as? Date
    }
}

/// What the link check found out about a link before it opens.
struct LinkReport: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let clean: URL
    let host: String
    let flags: [String]
    let removed: Int

    init(_ url: URL) {
        self.url = url
        host = (url.host ?? "").lowercased()
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = parts?.queryItems ?? []
        let tracking = ["fbclid", "gclid", "igshid", "mc_eid", "mc_cid", "ref_src", "msclkid", "yclid"]
        let kept = items.filter { !$0.name.hasPrefix("utm_") && !tracking.contains($0.name) }
        parts?.queryItems = kept.isEmpty ? nil : kept
        removed = items.count - kept.count
        clean = parts?.url ?? url
        flags = LinkReport.check(url, host)
    }

    private static let brands = ["whatsapp", "facebook", "instagram", "telegram", "linkedin", "google", "microsoft", "apple", "paypal", "amazon", "netflix", "airtel", "vodacom", "zanaco", "stanbic", "absa", "capitec", "nedbank", "standardbank", "ecobank"]
    private static let shorteners = ["bit.ly", "tinyurl.com", "goo.gl", "ow.ly", "is.gd", "cutt.ly", "rb.gy"]

    static func check(_ url: URL, _ host: String) -> [String] {
        var out: [String] = []
        let labels = host.split(separator: ".").map(String.init)
        let twoPart = labels.count > 2 && labels.last?.count == 2 && ["co", "com", "org", "ac", "gov", "net"].contains(labels[labels.count - 2])
        let own = labels.suffix(twoPart ? 3 : 2)
        let site = own.joined(separator: "."), name = own.first ?? host
        let chars = Array(name)
        if url.scheme == "http" { out.append("Not encrypted (http).") }
        if host.contains("xn--") { out.append("The name uses look-alike letters from another alphabet.") }
        if !labels.isEmpty, labels.allSatisfy({ Int($0) != nil }) { out.append("Goes to a bare number address, not a named site.") }
        if shorteners.contains(site) { out.append("A shortened link. The real destination is hidden.") }
        if name.contains("vv") { out.append("The name uses \"vv\" where you would expect \"w\".") }
        if chars.indices.contains(where: { $0 > 0 && $0 < chars.count - 1 && "0135".contains(chars[$0]) && chars[$0 - 1].isLetter && chars[$0 + 1].isLetter }) {
            out.append("The name has a digit where a letter would be expected.")
        }
        if labels.count > 4 { out.append("A long chain of sub-names. The real site is \(site).") }
        let words = host.split(whereSeparator: { $0 == "." || $0 == "-" }).map(String.init)
        for brand in brands where name != brand {
            if brand.count > 4, distance(name, brand) == 1 { out.append("Looks like \(brand) with a letter changed.") }
            else if words.contains(brand) { out.append("Mentions \(brand) but is not \(brand)'s own site.") }
        }
        return out
    }

    /// Edit distance between two short words.
    static func distance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        guard !x.isEmpty, !y.isEmpty else { return max(x.count, y.count) }
        var row = Array(0...y.count)
        for i in 1...x.count {
            var prev = row[0]
            row[0] = i
            for j in 1...y.count {
                let old = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (x[i - 1] == y[j - 1] ? 0 : 1))
                prev = old
            }
        }
        return row[y.count]
    }
}

/// Blocks requests to well-known tracking and advert servers from the social and mail channels.
enum Shield {
    static let domains = ["doubleclick.net", "googlesyndication.com", "google-analytics.com", "googletagmanager.com", "googleadservices.com",
                          "scorecardresearch.com", "ads-twitter.com", "criteo.com", "taboola.com", "outbrain.com", "amazon-adsystem.com",
                          "adnxs.com", "moatads.com", "quantserve.com"]

    @MainActor
    static func rules() async -> WKContentRuleList? {
        let list: [[String: Any]] = domains.map { domain in
            let filter = "^https?://([^/]+\\.)?" + domain.replacingOccurrences(of: ".", with: "\\.") + "[/:]"
            let trigger: [String: Any] = ["url-filter": filter, "load-type": ["third-party"]]
            return ["trigger": trigger, "action": ["type": "block"]]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: list), let json = String(data: data, encoding: .utf8) else { return nil }
        return try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "trackers", encodedContentRuleList: json)
    }
}

/// Receives taps on follow-up alerts and passes them to the store.
final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Alerts()
    weak var store: Store?
    /// Whether an alert makes its sound while the app is open.
    var sound = true

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        sound ? [.banner, .sound] : [.banner]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let id = (info["channel"] as? String).flatMap(UUID.init(uuidString:)) else { return }
        let chat = info["chat"] as? String ?? "", message = info["message"] as? String ?? ""
        await MainActor.run { store?.arrive(channel: id, chat: chat, message: message) }
    }
}
