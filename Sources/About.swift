import SwiftUI

/// What each version brought, newest first.
let versionHistory: [(version: String, notes: String)] = [
    ("2.3.1", "Removing a channel and the panic wipe now also clear its alerts, downloaded files and leftover profile, and an erase that was cut short is finished at the next start. A removed burner stops running at once. Text made ready before a decoy unlock stays out of the decoy deck. Times written as a.m. and p.m. are read correctly. Two pinned chats with the same name both show. New chat starts with the code for the phone's region and remembers the last one used."),
    ("2.3.0", "Settings screen. Seven alert tones, a tone for each line and for follow-ups, quiet hours, alerts without the sender and message, test alert."),
    ("2.2.0", "Alerts for new messages on every line, with the app open or in the background. Unread badge on the app icon."),
    ("2.1.0", "Pickers, menus and dialogs kept on the screen. Lock delay, and Face ID that opens by itself. Burners for any service or site. WeChat, Messenger and any other site as channels. Cloak, transcript, draft translation and styling, pinned chats, fill-in quick replies."),
    ("2.0.4", "About screen. Hold a message or a chat for WhatsApp's own menu. Phone and mail links open in their apps. Video can go full screen."),
    ("2.0.3", "WhatsApp back at its own size. Pairing code shown full size. Microphone and camera allowed without asking each time."),
    ("2.0.2", "Edit channels from Network. One header in a chat. Message box stays in view while typing."),
    ("2.0.1", "Typing fixed. Text no longer runs over pictures. Gold skin. Waiting list reads who spoke last. Screen report."),
    ("2.0.0", "Ops deck, eight services, follow-ups, quick replies, relay, vault, burner line."),
    ("1.0.1", "Chat list or chat, one at a time, to fit the screen."),
    ("1.0.0", "First build: WhatsApp lines, each in its own profile."),
]

enum AppInfo {
    private static func value(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "-" }
    static var version: String { value("CFBundleShortVersionString") }
    static var build: String { value("CFBundleVersion") }
    static var built: String { "\(value("SBBuilt")), source \(value("SBCommit"))" }
    /// The phone's model code, such as iPhone14,3.
    static var model: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

struct AboutSheet: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let lines = store.visible.filter { $0.service == .whatsapp }
        return SheetFrame("Switchboard", tag: "About // version \(AppInfo.version)") {
            VStack(spacing: 0) {
                row("Version", "\(AppInfo.version) (build \(AppInfo.build))")
                row("Built", AppInfo.built)
                row("Author", "Elias Dan Phiri")
                row("This phone", "\(AppInfo.model), iOS \(UIDevice.current.systemVersion)")
                if let expiry = Signing.expiry { row("Signed until", expiry.formatted(date: .abbreviated, time: .shortened)) }
                row("Channels", "\(store.visible.count)")
                ForEach(lines) { line in
                    row("WhatsApp Web, \(line.name)", store.unlinked(line.id) ? "Not linked" : (store.webVersion[line.id] ?? "Open the line to read it"))
                }
            }
            .panel()
            Tag(text: "Version history")
            VStack(spacing: 0) {
                ForEach(versionHistory, id: \.version) { entry in
                    HStack(alignment: .top, spacing: 12) {
                        Text(entry.version).font(.mono(13)).foregroundStyle(store.accent).frame(width: 46, alignment: .leading)
                        Text(entry.notes).font(.footnote).foregroundStyle(Palette.text).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                    .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
                }
            }
            .panel()
            Text("Each channel is the service's own web page, sealed in its own profile on this phone. Switchboard has no server and sends nothing anywhere itself.")
                .font(.footnote).foregroundStyle(Palette.muted)
            Text("Fonts: Chakra Petch and IBM Plex Mono, under the SIL Open Font License.").font(.footnote).foregroundStyle(Palette.muted)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title).font(.footnote).foregroundStyle(Palette.muted)
            Spacer(minLength: 8)
            Text(value).font(.mono(12)).foregroundStyle(Palette.text).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .padding(.horizontal, 12).frame(minHeight: 42)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
    }
}
