import SwiftUI

/// Colours follow the chosen skin. Gold swaps the cool base for warm black with copper edges.
enum Palette {
    static var skin = Skin.ice
    private static func pick(_ cool: String, _ warm: String) -> Color { Color(hex: skin == .gold ? warm : cool) }
    static var bg: Color { pick("#05080C", "#050403") }
    static var panel: Color { pick("#0B1118", "#0F0B07") }
    static var raised: Color { pick("#111A23", "#1A130B") }
    static var line: Color { pick("#1D2A36", "#33241A") }
    static var edge: Color { pick("#2E4A55", "#8C5A3C") }
    static var text: Color { pick("#E6F1F5", "#F5EBDD") }
    static var muted: Color { pick("#8FA3B0", "#B39A80") }
    static let danger = Color(hex: "#FF8A8A"), copper = Color(hex: "#C7773F")

    /// Fill for the main buttons: flat colour, or gold running into copper on the gold skin.
    static func fill(_ accent: Color) -> AnyShapeStyle {
        skin == .gold ? AnyShapeStyle(LinearGradient(colors: [accent, copper], startPoint: .topLeading, endPoint: .bottomTrailing))
                      : AnyShapeStyle(accent)
    }
}

enum Skin: String, CaseIterable, Codable {
    case ice, violet, flare, gold
    var color: Color {
        switch self {
        case .ice: return Color(hex: "#5CF2D6")
        case .violet: return Color(hex: "#B9A4FF")
        case .flare: return Color(hex: "#FF9A7A")
        case .gold: return Color(hex: "#E8B450")
        }
    }
}

let tagColors = ["#58A6FF", "#FFC857", "#A68BFF", "#FF8FA3", "#9BE564", "#F2994A", "#C9D1D9"]

extension Color {
    init(hex: String) {
        let v = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}

extension Font {
    static func head(_ size: CGFloat) -> Font { .custom("ChakraPetch-Bold", size: size) }
    static func mono(_ size: CGFloat) -> Font { .custom("IBMPlexMono-Medium", size: size) }
}

func initials(_ name: String) -> String {
    let words = name.split(separator: " ")
    let s = words.count > 1 ? "\(words[0].prefix(1))\(words[1].prefix(1))" : String(name.prefix(2))
    return s.uppercased()
}

/// Small upper-case console label.
struct Tag: View {
    let text: String
    var color = Palette.muted
    var body: some View {
        Text(text.uppercased()).font(.mono(11)).tracking(1.2).foregroundStyle(color).lineLimit(1)
    }
}

/// Square monogram with the channel's colour along the top edge.
struct Mark: View {
    let text: String
    let color: Color
    var size: CGFloat = 42
    var body: some View {
        Text(text).font(.head(size * 0.36)).foregroundStyle(Palette.text).frame(width: size, height: size)
            .background(Palette.raised).overlay(Rectangle().strokeBorder(Palette.edge))
            .overlay(alignment: .top) { Rectangle().fill(color).frame(height: 2) }
    }
}

struct Count: View {
    let value: Int
    let color: Color
    var body: some View {
        Text(value > 99 ? "99+" : "\(value)").font(.caption.weight(.bold)).foregroundStyle(Palette.bg)
            .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 20).background(color)
    }
}

struct GridBackground: View {
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            for x in stride(from: CGFloat(0), through: size.width, by: 26) {
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat(0), through: size.height, by: 26) {
                p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(p, with: .color(Palette.skin.color.opacity(0.045)), lineWidth: 1)
        }
        .background(Palette.bg).ignoresSafeArea()
    }
}

/// Rectangle with two opposite corners cut off.
struct Chamfer: Shape {
    var cut: CGFloat = 12
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - cut, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + cut))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + cut, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - cut))
        p.closeSubpath()
        return p
    }
}

struct PrimaryStyle: ButtonStyle {
    let accent: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.head(16)).tracking(1).textCase(.uppercase).foregroundStyle(Palette.bg)
            .frame(maxWidth: .infinity, minHeight: 52).background(Palette.fill(accent)).clipShape(Chamfer())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct OutlineStyle: ButtonStyle {
    var color = Palette.text
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.medium)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 46).background(Palette.panel)
            .overlay(Rectangle().strokeBorder(color == Palette.text ? Palette.edge : color))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct Field: View {
    let title: String
    @Binding var text: String
    var body: some View {
        TextField(title, text: $text).padding(.horizontal, 12).frame(minHeight: 46).panel(Palette.edge)
    }
}

extension View {
    func panel(_ border: Color = Palette.line) -> some View {
        background(Palette.panel).overlay(Rectangle().strokeBorder(border))
    }
}
