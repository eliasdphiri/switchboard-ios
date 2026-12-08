import SwiftUI
import LocalAuthentication

@main
struct SwitchboardApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase
    @State private var captured = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                ParkingLot(lot: store.lot).ignoresSafeArea().allowsHitTesting(false)
                RootView()
                if store.locked {
                    LockView()
                } else if store.settings.screenShield && (phase != .active || captured) {
                    ShieldCover()
                }
            }
            .id(store.settings.skin)
            .environmentObject(store)
            .preferredColorScheme(.dark)
            .tint(store.accent)
            .onAppear {
                store.start()
                // A recording that was already running when the app opened sends no change notice.
                captured = UIScreen.main.isCaptured
            }
            .onChange(of: phase) { _, now in
                if now == .background { store.away() } else if now == .active { store.back() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { note in
                captured = (note.object as? UIScreen)?.isCaptured ?? false
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationStack(path: $store.route) {
            VStack(spacing: 0) {
                Group {
                    switch store.tab {
                    case 0: DeckView()
                    case 1: FollowUpsView()
                    case 2: NetworkView()
                    case 3: VaultView()
                    default: SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                TabBar()
            }
            .background(GridBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { ChannelScreen(id: $0) }
        }
        .sheet(item: $store.sheet) { sheet in
            SheetRouter(sheet: sheet).environmentObject(store).presentationBackground(Palette.bg)
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                Text(toast).font(.footnote.weight(.medium)).foregroundStyle(Palette.text)
                    .padding(12).panel(store.accent).padding(.horizontal, 16).padding(.bottom, 130)
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.toast)
    }
}

struct TabBar: View {
    @EnvironmentObject var store: Store
    private let tabs = [("Deck", "square.grid.2x2"), ("Follow-ups", "clock"), ("Network", "point.3.connected.trianglepath.dotted"), ("Vault", "shield"), ("Settings", "gearshape")]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs.indices, id: \.self) { i in
                Button { store.tab = i } label: {
                    VStack(spacing: 5) {
                        Image(systemName: tabs[i].1).font(.system(size: 18))
                        Text(tabs[i].0.uppercased()).font(.mono(9)).tracking(0.4).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                }
                .foregroundStyle(store.tab == i ? store.accent : Palette.muted)
            }
        }
        .padding(.top, 6)
        .background(Palette.panel.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }
}

/// Shown instead of the chats in the app switcher and while the screen is being recorded.
struct ShieldCover: View {
    @EnvironmentObject var store: Store
    var body: some View {
        ZStack {
            GridBackground()
            Image(systemName: "eye.slash").font(.system(size: 40, weight: .light)).foregroundStyle(store.accent)
        }
    }
}

struct LockView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var phase
    @State private var pulse = false
    @State private var usePad = false
    @State private var wrong = false

    var body: some View {
        VStack(spacing: 22) {
            Tag(text: "Switchboard // sealed").padding(.top, 24)
            Spacer()
            if usePad {
                Text(wrong ? "Wrong code" : "Enter your code").font(.head(24)).foregroundStyle(wrong ? Palette.danger : Palette.text)
                PasscodePad { code in
                    let result = Passcode.check(code)
                    if result == 0 { wrong = true } else { store.unlock(decoy: result == 2) }
                }
            } else {
                ring
                Text("Vault sealed").font(.head(32))
                Text("Every chat stays hidden until you unlock.").foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            }
            Spacer()
            if !usePad, store.settings.faceID {
                Button("Unlock with Face ID", action: faceID).buttonStyle(PrimaryStyle(accent: store.accent))
            }
            Button(usePad ? "Back" : "Use passcode") {
                if store.hasCode { usePad.toggle() } else { authenticate(.deviceOwnerAuthentication) }
            }
            .foregroundStyle(Palette.muted).frame(minHeight: 44)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GridBackground())
        .onAppear {
            pulse = true
            usePad = !store.settings.faceID
            if phase == .active, !store.heldLocked { faceID() }
        }
        .onChange(of: phase) { _, now in
            if now == .active, !usePad { faceID() }
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(store.accent, lineWidth: 1)
                .scaleEffect(pulse ? 1.14 : 0.92).opacity(pulse ? 0 : 0.9)
                .animation(.easeOut(duration: 2.6).repeatForever(autoreverses: false), value: pulse)
            Circle().stroke(Palette.edge, style: StrokeStyle(lineWidth: 1, dash: [4, 6])).padding(16)
                .rotationEffect(.degrees(pulse ? 360 : 0))
                .animation(.linear(duration: 26).repeatForever(autoreverses: false), value: pulse)
            Circle().fill(Palette.panel).overlay(Circle().stroke(store.accent, lineWidth: 2)).padding(40)
            Image(systemName: "lock").font(.system(size: 44, weight: .light)).foregroundStyle(store.accent)
        }
        .frame(width: 220, height: 220)
    }

    private func faceID() {
        guard store.settings.faceID, store.locked else { return }
        authenticate(.deviceOwnerAuthenticationWithBiometrics)
    }

    /// iOS sometimes cancels a check made the instant the app comes forward, so a cancelled check is tried once more.
    private func authenticate(_ policy: LAPolicy, again: Bool = true) {
        LAContext().evaluatePolicy(policy, localizedReason: "Unlock Switchboard") { ok, error in
            let cancelled = [LAError.Code.systemCancel, .appCancel, .notInteractive].contains((error as? LAError)?.code ?? .userCancel)
            Task { @MainActor in
                if ok { store.unlock(); return }
                guard again, cancelled else { return }
                try? await Task.sleep(for: .milliseconds(600))
                if store.locked { authenticate(policy, again: false) }
            }
        }
    }
}

/// Six-digit keypad. Calls back once six digits are in.
struct PasscodePad: View {
    @EnvironmentObject var store: Store
    let onComplete: (String) -> Void
    @State private var code = ""
    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "<"]

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                ForEach(0..<6, id: \.self) { i in
                    Rectangle().fill(i < code.count ? store.accent : Palette.line).frame(width: 14, height: 14)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(76), spacing: 14), count: 3), spacing: 14) {
                ForEach(keys, id: \.self) { key in
                    if key.isEmpty {
                        Color.clear.frame(width: 76, height: 60)
                    } else {
                        Button { tap(key) } label: {
                            Text(key == "<" ? "Delete" : key).font(key == "<" ? .footnote : .head(24))
                                .frame(width: 76, height: 60).panel()
                        }
                        .foregroundStyle(Palette.text)
                    }
                }
            }
        }
    }

    private func tap(_ key: String) {
        if key == "<" { code = String(code.dropLast()); return }
        code += key
        guard code.count == 6 else { return }
        let done = code
        code = ""
        onComplete(done)
    }
}
