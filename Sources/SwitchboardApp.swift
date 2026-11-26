import SwiftUI
import LocalAuthentication

@main
struct SwitchboardApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ZStack {
                LinesView()
                if store.locked || (store.faceID && phase != .active) { LockView(unlock: unlock) }
            }
            .environmentObject(store)
            .preferredColorScheme(.dark)
            .tint(Palette.text)
            .onAppear {
                store.startAll()
                if store.locked { unlock() }
            }
            .onChange(of: phase) { _, now in
                if now == .background, store.faceID { store.locked = true }
                if now == .active, store.locked { unlock() }
            }
        }
    }

    private func unlock() {
        LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock Switchboard") { ok, _ in
            if ok { Task { @MainActor in store.locked = false } }
        }
    }
}

struct LockView: View {
    let unlock: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock").font(.system(size: 36))
            Text("Switchboard is locked").font(.title3.weight(.semibold))
            Button("Unlock", action: unlock).buttonStyle(.borderedProminent).foregroundStyle(Palette.bg)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.bg)
    }
}
