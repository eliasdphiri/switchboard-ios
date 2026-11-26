import SwiftUI
import WebKit

struct Line: Identifiable, Codable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var color: String
    var hint = true
}

enum LoadState { case loading, ready, failed }

let tagColors = ["#58A6FF", "#FFC857", "#A68BFF", "#5FD3BC", "#FF8FA3", "#9BE564", "#F2994A", "#C9D1D9"]

enum Palette {
    static let bg = Color(hex: "#101316"), bar = Color(hex: "#171B1F"), panel = Color(hex: "#1B2025")
    static let line = Color(hex: "#323A42"), edge = Color(hex: "#5A656F")
    static let text = Color(hex: "#E9ECEF"), muted = Color(hex: "#A7B0B8"), alert = Color(hex: "#FF7A59")
}

extension Color {
    init(hex: String) {
        let v = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var lines: [Line] { didSet { save() } }
    @Published var unread: [UUID: Int] = [:]
    @Published var state: [UUID: LoadState] = [:]
    @Published var locked: Bool
    @Published var faceID: Bool { didSet { defaults.set(faceID, forKey: "faceID") } }
    @Published var chatOpen: [UUID: Bool] = [:]
    @Published var textSize: Double {
        didSet { defaults.set(textSize, forKey: "textSize"); views.values.forEach { $0.pageZoom = textSize } }
    }

    private let defaults = UserDefaults.standard
    private var views: [UUID: LineWebView] = [:]

    init() {
        lines = defaults.data(forKey: "lines").flatMap { try? JSONDecoder().decode([Line].self, from: $0) } ?? []
        faceID = defaults.bool(forKey: "faceID")
        locked = defaults.bool(forKey: "faceID")
        textSize = defaults.object(forKey: "textSize") as? Double ?? 1.0
    }

    var totalUnread: Int { unread.values.reduce(0, +) }

    func line(_ id: UUID) -> Line? { lines.first { $0.id == id } }

    func webView(for line: Line) -> LineWebView {
        if let view = views[line.id] { return view }
        let view = LineWebView(id: line.id, store: self)
        views[line.id] = view
        return view
    }

    func startAll() { lines.forEach { _ = webView(for: $0) } }
    func reloadAll() { views.values.forEach { $0.reloadHome() } }
    func reload(_ id: UUID) { views[id]?.reloadHome() }
    func closeChat(_ id: UUID) { views[id]?.evaluateJavaScript("window.__sbBack && window.__sbBack()") }

    func add(name: String, color: String) -> UUID {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let line = Line(name: trimmed.isEmpty ? "Line" : String(trimmed.prefix(24)), color: color)
        lines.append(line)
        _ = webView(for: line)
        return line.id
    }

    func update(_ id: UUID, _ change: (inout Line) -> Void) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        change(&lines[i])
    }

    func remove(_ id: UUID) async {
        views.removeValue(forKey: id)?.teardown()
        lines.removeAll { $0.id == id }
        unread[id] = nil
        state[id] = nil
        chatOpen[id] = nil
        for _ in 0..<3 {
            if (try? await WKWebsiteDataStore.remove(forIdentifier: id)) != nil { return }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func save() { defaults.set(try? JSONEncoder().encode(lines), forKey: "lines") }
}
