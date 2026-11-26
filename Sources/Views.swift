import SwiftUI

// MARK: lines

struct LinesView: View {
    @EnvironmentObject var store: Store
    @State private var path: [UUID] = []
    @State private var adding = false
    @State private var settings = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(store.lines.count) line\(store.lines.count == 1 ? "" : "s"), \(store.totalUnread) unread. Counts update while Switchboard is open; pull down to refresh.")
                        .font(.footnote).foregroundStyle(Palette.muted).padding(.bottom, 6)
                    ForEach(store.lines) { line in
                        NavigationLink(value: line.id) { LineRow(line: line) }
                    }
                    Button { adding = true } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "plus").font(.title3).frame(width: 44, height: 44)
                            Text("Add line").fontWeight(.medium)
                            Spacer()
                        }
                        .padding(.horizontal, 14).frame(minHeight: 64)
                        .foregroundStyle(Palette.muted)
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.edge, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    }
                    Text("No alerts while Switchboard is closed. Keep WhatsApp's own alerts on the phones that hold each number.")
                        .font(.caption).foregroundStyle(Palette.muted).padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.bar, in: RoundedRectangle(cornerRadius: 14))
                        .padding(.top, 12)
                }
                .padding(16)
            }
            .refreshable { store.reloadAll() }
            .background(Palette.bg)
            .navigationTitle("Lines")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if store.faceID {
                        Button { store.locked = true } label: { Image(systemName: "lock") }.accessibilityLabel("Lock")
                    }
                    Button { settings = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Settings")
                }
            }
            .navigationDestination(for: UUID.self) { LineScreen(current: $0) }
            .sheet(isPresented: $adding) { AddLineSheet { path = [$0] } }
            .sheet(isPresented: $settings) { SettingsSheet() }
        }
    }
}

struct Avatar: View {
    let line: Line
    var size: CGFloat = 44
    var badge = 0
    var selected = false

    var body: some View {
        Text(initials(line.name))
            .font(.system(size: size * 0.34, weight: .semibold))
            .foregroundStyle(Palette.bg)
            .frame(width: size, height: size)
            .background(Color(hex: line.color), in: RoundedRectangle(cornerRadius: size * 0.27))
            .overlay(RoundedRectangle(cornerRadius: size * 0.27).strokeBorder(selected ? Palette.text : .clear, lineWidth: 2))
            .overlay(alignment: .topTrailing) { if badge > 0 { Badge(count: badge).offset(x: 6, y: -6) } }
    }

    private func initials(_ name: String) -> String {
        let words = name.split(separator: " ")
        let s = words.count > 1 ? "\(words[0].prefix(1))\(words[1].prefix(1))" : String(name.prefix(2))
        return s.uppercased()
    }
}

struct Badge: View {
    let count: Int
    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.caption.weight(.semibold)).foregroundStyle(Palette.bg)
            .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 22)
            .background(Palette.alert, in: Capsule())
    }
}

struct LineRow: View {
    @EnvironmentObject var store: Store
    let line: Line

    var body: some View {
        let count = store.unread[line.id] ?? 0
        HStack(spacing: 14) {
            Avatar(line: line)
            VStack(alignment: .leading, spacing: 3) {
                Text(line.name).font(.headline).foregroundStyle(Palette.text)
                Text(status).font(.caption).foregroundStyle(Palette.muted)
            }
            Spacer()
            if count > 0 { Badge(count: count) } else { Image(systemName: "chevron.right").foregroundStyle(Palette.muted) }
        }
        .padding(.horizontal, 14).frame(minHeight: 72)
        .background(Palette.bar, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.line))
    }

    private var status: String {
        switch store.state[line.id] {
        case .failed: return "Offline, retrying"
        case .loading, nil: return "Loading"
        case .ready: return line.hint ? "Open to link" : "Ready"
        }
    }
}

// MARK: one line open

struct LineScreen: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var current: UUID

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(store.lines) { l in
                        Button { current = l.id } label: {
                            Avatar(line: l, badge: l.id == current ? 0 : store.unread[l.id] ?? 0, selected: l.id == current)
                        }
                        .accessibilityLabel("\(l.name), \(store.unread[l.id] ?? 0) unread")
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
            }
            Rectangle().fill(Palette.line).frame(height: 1)
            if let line = store.line(current) {
                if line.hint { LinkHint(id: line.id) }
                ZStack {
                    WebHost(web: store.webView(for: line))
                    if store.state[line.id] == .failed { OfflineCard(id: line.id) }
                }
            } else {
                Text("This line was removed.").foregroundStyle(Palette.muted).frame(maxHeight: .infinity)
            }
        }
        .background(Palette.bg)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    if store.chatOpen[current] == true { store.closeChat(current) } else { dismiss() }
                } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel(store.chatOpen[current] == true ? "Back to chats" : "Back to lines")
            }
            ToolbarItem(placement: .principal) {
                if let line = store.line(current) {
                    HStack(spacing: 8) {
                        Circle().fill(Color(hex: line.color)).frame(width: 10, height: 10)
                        Text(line.name).font(.headline)
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { store.reload(current) } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Reload this line")
            }
        }
    }
}

struct LinkHint: View {
    @EnvironmentObject var store: Store
    let id: UUID
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("To link: on the phone for this number open WhatsApp, Settings, Linked devices, Link a device, then scan the code below.")
                .font(.caption).foregroundStyle(Palette.muted)
            Button("Got it") { store.update(id) { $0.hint = false } }.font(.caption.weight(.semibold))
        }
        .padding(12).background(Palette.panel)
    }
}

struct OfflineCard: View {
    @EnvironmentObject var store: Store
    let id: UUID
    var body: some View {
        VStack(spacing: 12) {
            Text("Cannot reach WhatsApp Web. Retrying every 15 seconds.").multilineTextAlignment(.center)
            Button("Retry now") { store.reload(id) }.buttonStyle(.bordered)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.bg)
    }
}

/// Hosts a line's long-lived web view, so switching lines keeps each session loaded.
struct WebHost: UIViewRepresentable {
    let web: LineWebView
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ host: UIView, context: Context) {
        guard web.superview !== host else { return }
        host.subviews.forEach { $0.removeFromSuperview() }
        web.frame = host.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(web)
    }
}

// MARK: add a line

struct AddLineSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let opened: (UUID) -> Void
    @State private var name = ""
    @State private var color = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Line name").fontWeight(.medium)
                    TextField("For example: Work", text: $name)
                        .padding(.horizontal, 14).frame(height: 48)
                        .background(Palette.bar, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.edge))
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tag").fontWeight(.medium)
                    HStack(spacing: 10) {
                        ForEach(tagColors, id: \.self) { c in
                            Button { color = c } label: {
                                RoundedRectangle(cornerRadius: 8).fill(Color(hex: c)).frame(width: 28, height: 28)
                                    .frame(width: 40, height: 44)
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color == c ? Palette.text : .clear, lineWidth: 2))
                            }
                            .accessibilityLabel("Tag colour \(c)")
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Add the line. WhatsApp Web opens and shows a pairing code.")
                    Text("2. On the phone for this number: WhatsApp, Settings, Linked devices, Link a device.")
                    Text("3. Scan the code on this screen.")
                }
                .font(.subheadline)
                Text("Uses one linked-device slot on that number. The session stays on this iPhone only.")
                    .font(.caption).foregroundStyle(Palette.muted)
                Spacer()
            }
            .padding(16)
            .background(Palette.bg)
            .navigationTitle("Link a new line")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let id = store.add(name: name, color: color)
                        dismiss()
                        opened(id)
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear { color = tagColors.first { c in !store.lines.contains { $0.color == c } } ?? tagColors[0] }
        }
    }
}

// MARK: settings

struct SettingsSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var removing: Line?

    var body: some View {
        NavigationStack {
            List {
                Section("Lines") {
                    ForEach(store.lines) { line in
                        HStack(spacing: 12) {
                            Circle().fill(Color(hex: line.color)).frame(width: 12, height: 12)
                            TextField("Line name", text: Binding(
                                get: { line.name },
                                set: { value in store.update(line.id) { $0.name = String(value.prefix(24)) } }))
                        }
                    }
                    .onMove { store.lines.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { removing = $0.first.map { store.lines[$0] } }
                    if store.lines.isEmpty { Text("No lines linked yet.").foregroundStyle(Palette.muted) }
                }
                Section {
                    VStack(alignment: .leading) {
                        Text("Text size: \(Int(store.textSize * 100))%")
                        Slider(value: $store.textSize, in: 0.8...1.3, step: 0.05)
                    }
                } header: { Text("View") } footer: {
                    Text("Makes WhatsApp's text larger or smaller in every line.")
                }
                Section {
                    Toggle("Lock with Face ID", isOn: $store.faceID)
                } header: { Text("Lock") } footer: {
                    Text("Asks for Face ID or your passcode when Switchboard opens, and hides lines in the app switcher.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.bg)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .alert("Remove \(removing?.name ?? "line")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
                Button("Cancel", role: .cancel) { removing = nil }
                Button("Remove", role: .destructive) {
                    if let id = removing?.id { Task { await store.remove(id) } }
                    removing = nil
                }
            } message: {
                Text("This deletes the line's session from this iPhone. To free its linked-device slot, also remove it on the phone: WhatsApp, Settings, Linked devices.")
            }
        }
    }
}
