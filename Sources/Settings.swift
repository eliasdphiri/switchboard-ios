import SwiftUI
import UserNotifications
import AudioToolbox

/// Alert tones. Each sound file sits in the app bundle under the case's name.
enum Tone: String, CaseIterable, Identifiable {
    case standard = "default", ping, chime, pulse, relay, knock, glass, sonar, silent

    var id: String { rawValue }
    var name: String { self == .standard ? "iPhone default" : rawValue.capitalized }

    var sound: UNNotificationSound? {
        switch self {
        case .standard: return UNNotificationSound.default
        case .silent: return nil
        default: return UNNotificationSound(named: UNNotificationSoundName(rawValue + ".wav"))
        }
    }

    /// Plays the tone once while choosing. Follows the ring switch, like the alert itself.
    func play() {
        if self == .silent { return }
        guard self != .standard, let url = Bundle.main.url(forResource: rawValue, withExtension: "wav") else {
            AudioServicesPlaySystemSound(1007)
            return
        }
        var made: SystemSoundID = 0
        AudioServicesCreateSystemSoundID(url as CFURL, &made)
        let sound = made
        AudioServicesPlaySystemSoundWithCompletion(sound) { AudioServicesDisposeSystemSoundID(sound) }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var denied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Tag(text: "Tones, alerts and look", color: store.accent)
                Text("Settings").font(.head(30))

                Tag(text: "Alerts")
                if denied {
                    Text("Alerts are switched off for Switchboard in the iPhone's own settings. Open them below and allow notifications.")
                        .font(.footnote).foregroundStyle(Palette.danger).padding(12).frame(maxWidth: .infinity, alignment: .leading).panel(Palette.danger)
                }
                VStack(spacing: 0) {
                    toggle("New-message alerts", "A banner for each new message on a line", flag(\.alerts, true))
                    toneRow("Message tone", "Tap to hear each one", store.settings.mainTone) { store.settings.tone = $0?.rawValue }
                    toneRow("Follow-up tone", "For the reminders you set", store.settings.reminderTone) { store.settings.followTone = $0?.rawValue }
                    toggle("Show sender and message", "Off: an alert names the line only", flag(\.preview, true))
                    toggle("Sound while the app is open", "Off: a banner only when you are already in Switchboard", flag(\.appSound, true))
                    toggle("Unread count on the app icon", "The total across every line", flag(\.badge, true))
                    toggle("Alerts in the background", "Keeps the lines listening after you leave the app. Uses more battery",
                           Binding(get: { store.settings.listens }, set: { store.settings.background = $0 }))
                    toggle("Quiet hours", "Alerts still arrive, without a sound. Follow-ups keep theirs", flag(\.quiet, false))
                    if store.settings.quiet == true {
                        HStack(spacing: 16) {
                            DatePicker("From", selection: time(\.quietFrom, 22 * 60), displayedComponents: .hourAndMinute)
                            DatePicker("To", selection: time(\.quietTo, 6 * 60), displayedComponents: .hourAndMinute)
                        }
                        .font(.subheadline).tint(store.accent).padding(.horizontal, 12).frame(minHeight: 58)
                        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
                    }
                    action("Test alert", "Arrives in 5 seconds. Lock the phone to hear it as it will sound", "Send") { store.testAlert() }
                    action("iPhone notification settings", "Banners, the lock screen and Focus are set there", "Open") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                .panel()

                let lines = store.visible.filter { !$0.burner }
                if !lines.isEmpty {
                    Tag(text: "Tone for each line")
                    VStack(spacing: 0) {
                        ForEach(lines) { line in
                            toneRow(line.name, line.service.info.name, Tone(rawValue: store.settings.tones?[line.id.uuidString] ?? ""), inherit: "Message tone") { tone in
                                var all = store.settings.tones ?? [:]
                                all[line.id.uuidString] = tone?.rawValue
                                store.settings.tones = all
                            }
                        }
                    }
                    .panel()
                }

                Tag(text: "Look")
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        label("Skin", "Colours across the whole app")
                        Spacer()
                        ForEach(Skin.allCases, id: \.self) { skin in
                            Button(skin.rawValue.capitalized) { store.settings.skin = skin }
                                .font(.caption.weight(.semibold)).foregroundStyle(skin.color)
                                .frame(width: 54, height: 40).background(Palette.raised)
                                .overlay(Rectangle().strokeBorder(store.settings.skin == skin ? Palette.text : Palette.line,
                                                                  lineWidth: store.settings.skin == skin ? 2 : 1))
                        }
                    }
                    .padding(.horizontal, 12).frame(minHeight: 58)
                    .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
                    toggle("Plain app icon", "Swaps the icon for one that gives nothing away",
                           Binding(get: { store.settings.plainIcon }, set: { store.setPlainIcon($0) }))
                }
                .panel()

                Tag(text: "This app")
                VStack(spacing: 0) {
                    action("Lock and privacy", "Face ID, passcodes, Cloak, link check and the panic wipe", "Vault") { store.tab = 3 }
                    action("About Switchboard", "Version \(AppInfo.version), history, this phone", "Open") { store.sheet = .about }
                }
                .panel()
                if let expiry = Signing.expiry {
                    Tag(text: "Signed until \(expiry.formatted(date: .abbreviated, time: .omitted)) // alert the day before")
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
        }
        .task {
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            denied = status == .denied
        }
    }

    /// A switch for a setting that was added after the first version, so it may not be saved yet.
    private func flag(_ key: WritableKeyPath<Settings, Bool?>, _ unset: Bool) -> Binding<Bool> {
        Binding(get: { store.settings[keyPath: key] ?? unset }, set: { store.settings[keyPath: key] = $0 })
    }

    /// A time of day kept as minutes after midnight.
    private func time(_ key: WritableKeyPath<Settings, Int?>, _ unset: Int) -> Binding<Date> {
        Binding(get: {
            let minutes = store.settings[keyPath: key] ?? unset
            return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        }, set: { picked in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: picked)
            store.settings[keyPath: key] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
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

    /// A row with a menu of tones. Picking one plays it. `inherit` adds a first choice that hands the row back to the main tone.
    private func toneRow(_ title: String, _ sub: String, _ current: Tone?, inherit: String? = nil, _ pick: @escaping (Tone?) -> Void) -> some View {
        HStack {
            label(title, sub)
            Spacer()
            Menu {
                if let inherit {
                    Button(inherit) { pick(nil) }
                }
                ForEach(Tone.allCases) { tone in
                    Button(tone == current ? "\(tone.name)  ✓" : tone.name) {
                        pick(tone)
                        tone.play()
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(current?.name ?? inherit ?? "")
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(store.accent).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 12).frame(minHeight: 58)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
    }
}
