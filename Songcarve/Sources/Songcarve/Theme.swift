import SwiftUI
import AppKit
import SongcarveCore

// MARK: - Colors — "Golden Age of Aviation" (1920s): midnight navy, parchment, brass, burgundy, teal

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

enum Theme {
    static let bg = Color(hex: 0x0A141D)
    static let bgDeep = Color(hex: 0x060D14)
    static let sidebar = Color(hex: 0x0C1822)
    static let panel = Color(hex: 0x10202D)
    static let panelHi = Color(hex: 0x182B3A)
    static let panelHover = Color(hex: 0x213949)
    static let border = Color(hex: 0xE8C67E).opacity(0.10)
    static let borderHi = Color(hex: 0xE8C67E).opacity(0.24)

    static let text = Color(hex: 0xF3E9D6)        // parchment
    static let textDim = Color(hex: 0xC4B79F)
    static let textFaint = Color(hex: 0x8B8170)

    static let ink = Color(hex: 0x14100A)
    static let paper = Color(hex: 0xF3E9D6)
    static let brass = Color(hex: 0xC9A15A)
    static let brassBright = Color(hex: 0xE8C67E)
    static let brassDeep = Color(hex: 0x90703A)
    static let burgundy = Color(hex: 0x8E2B3A)
    static let burgundyDeep = Color(hex: 0x5E1A26)
    static let teal = Color(hex: 0x3E9C95)
    static let wine = Color(hex: 0x7A2233)

    // Legacy semantic names mapped to the 1920s palette so every view follows the theme.
    static let violet = Color(hex: 0xC9A15A)       // brass
    static let violetDeep = Color(hex: 0x90703A)
    static let pink = Color(hex: 0xC4576A)         // rose
    static let fuchsia = Color(hex: 0xA63F52)
    static let cyan = Color(hex: 0x49A8A0)         // patina teal
    static let amber = Color(hex: 0xE4B04A)
    static let green = Color(hex: 0x7DB893)
    static let red = Color(hex: 0xD96B5C)

    static let accent = LinearGradient(colors: [Color(hex: 0xA03444), Color(hex: 0x6B1B29)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
    static let accentHorizontal = LinearGradient(colors: [Color(hex: 0xA03444), Color(hex: 0x6B1B29)],
                                                 startPoint: .leading, endPoint: .trailing)
    static let accentSoft = LinearGradient(colors: [Color(hex: 0xC9A15A).opacity(0.22), Color(hex: 0x8E2B3A).opacity(0.24)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
    static let coolGradient = LinearGradient(colors: [Color(hex: 0xE8C67E), Color(hex: 0x8E2B3A)],
                                             startPoint: .leading, endPoint: .trailing)
    static let brassGradient = LinearGradient(colors: [Color(hex: 0xE8C67E), Color(hex: 0xB98C46)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing)
    static let waveGradient = Gradient(colors: [Color(hex: 0xE8C67E), Color(hex: 0xD9815C)])
}

// MARK: - Typography (Didot · Copperplate · Avenir Next — all ship with macOS)

extension Font {
    /// Elegant Didot serif for display titles and big chord names.
    static func decoDisplay(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .custom("Didot", size: size).weight(weight)
    }

    /// Engraved Copperplate for brand, eyebrow labels and instrument-panel captions.
    static func decoLabel(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .custom("Copperplate", size: size).weight(weight)
    }

    /// Refined Avenir Next for controls and buttons.
    static func decoBody(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("Avenir Next", size: size).weight(weight)
    }
}

// MARK: - Helpers

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite && seconds >= 0 else { return "0:00" }
    let total = Int(seconds.rounded(.down))
    let m = total / 60
    let s = total % 60
    return String(format: "%d:%02d", m, s)
}

enum ArtworkCache {
    private static let cache = NSCache<NSString, NSImage>()
    static func image(named name: String, store: LibraryStore) -> NSImage? {
        if let cached = cache.object(forKey: name as NSString) { return cached }
        let url = store.artworkDirectory.appendingPathComponent(name)
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: name as NSString)
        return image
    }
    static func clear() { cache.removeAllObjects() }
}

// MARK: - Button styles

struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 40
    var corner: CGFloat = 12
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.decoBody(13, weight: .bold))
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 16)
            .frame(minHeight: height)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(Theme.brass.opacity(0.55), lineWidth: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner - 2.5, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                    .padding(2.5)
            )
            .shadow(color: Color.black.opacity(configuration.isPressed ? 0.2 : 0.45), radius: 12, x: 0, y: 6)
            .shadow(color: Color(hex: 0x8E2B3A).opacity(configuration.isPressed ? 0.1 : 0.35), radius: 10, x: 0, y: 4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var height: CGFloat = 36
    var corner: CGFloat = 10
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.decoBody(12.5, weight: .semibold))
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 14)
            .frame(minHeight: height)
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.03 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(Theme.brass.opacity(0.30), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Small components

struct IconButton: View {
    let systemName: String
    var help: String = ""
    var active: Bool = false
    var size: CGFloat = 34
    var corner: CGFloat? = nil
    var tint: Color? = nil
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background(background)
                .overlay(
                    RoundedRectangle(cornerRadius: corner ?? size * 0.3, style: .continuous)
                        .stroke(active ? Theme.brass.opacity(0.6) : Theme.brass.opacity(hover ? 0.42 : 0.2), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: corner ?? size * 0.3, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(Text(help.isEmpty ? systemName : help))
    }

    private var foreground: Color {
        if active { return Theme.paper }
        if let tint { return tint }
        return Theme.text.opacity(hover ? 1.0 : 0.82)
    }

    @ViewBuilder private var background: some View {
        let shape = RoundedRectangle(cornerRadius: corner ?? size * 0.3, style: .continuous)
        if active {
            shape.fill(Theme.accent)
        } else if hover {
            shape.fill(Theme.brass.opacity(0.16))
        } else {
            shape.fill(Color.white.opacity(0.045))
        }
    }
}

struct InfoPill: View {
    var icon: String? = nil
    let text: String
    var tint: Color = Theme.brass
    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon).font(.system(size: 9.5, weight: .bold))
            }
            Text(text).font(.decoBody(11, weight: .semibold))
        }
        .foregroundStyle(Theme.text.opacity(0.95))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(tint.opacity(0.17)))
        .overlay(Capsule().stroke(tint.opacity(0.42), lineWidth: 1))
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.decoLabel(9.5, weight: .bold))
            .tracking(1.5)
            .foregroundStyle(Theme.brassBright.opacity(0.85))
    }
}

/// Small rounded icon + title button used in toolbars and the transport bar.
struct ChipButton: View {
    let icon: String
    let title: String
    var active: Bool = false
    var help: String = ""
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .bold))
                Text(title).font(.decoBody(12, weight: .semibold))
            }
            .foregroundStyle(active ? Theme.paper : Theme.text.opacity(hover ? 1 : 0.85))
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(active ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(hover ? 0.10 : 0.05)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(active ? Theme.brass.opacity(0.55) : Theme.brass.opacity(0.22), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

// MARK: - Artwork placeholder

struct ArtworkView: View {
    let song: Song
    let store: LibraryStore
    var size: CGFloat = 46
    var corner: CGFloat = 10

    var body: some View {
        Group {
            if let name = song.artworkFileName, let image = ArtworkCache.image(named: name, store: store) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [Color(hex: 0x152B3C), Color(hex: 0x5E1A26)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Circle()
                        .stroke(Theme.brass.opacity(0.35), lineWidth: 1)
                        .frame(width: size * 0.72, height: size * 0.72)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.34, weight: .bold))
                        .foregroundStyle(Theme.brassBright.opacity(0.92))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(Theme.brass.opacity(0.28), lineWidth: 1)
        )
    }
}

// MARK: - Window helpers

/// Invisible strip that lets the user drag the borderless window by its top edge.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
    func makeNSView(context: Context) -> NSView {
        let v = DragView()
        v.wantsLayer = true
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Hover highlight helper for custom list rows.
struct HoverHighlight: ViewModifier {
    var corner: CGFloat = 12
    var selected: Bool = false
    @State private var hover = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Theme.accentSoft) : AnyShapeStyle(Theme.brass.opacity(hover ? 0.09 : 0.0)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(selected ? Theme.brass.opacity(0.65) : Color.clear, lineWidth: 1)
            )
            .onHover { hover = $0 }
    }
}

extension View {
    func hoverHighlight(corner: CGFloat = 12, selected: Bool = false) -> some View {
        modifier(HoverHighlight(corner: corner, selected: selected))
    }

    /// Double hairline frame: dark outer line + fine brass inner keyline (Art Deco panel).
    func decoFrame(corner: CGFloat = 20) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(Theme.brass.opacity(0.26), lineWidth: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: max(4, corner - 5), style: .continuous)
                .stroke(Theme.brass.opacity(0.16), lineWidth: 0.8)
                .padding(5)
                .allowsHitTesting(false)
        )
    }
}

// MARK: - Art Deco backdrop (sunburst + fine rules)

/// Subtle 1920s aviation poster backdrop: radial sunrays from the top and a faint horizon line.
struct ArtDecoBackdrop: View {
    var body: some View {
        Canvas { context, size in
            let origin = CGPoint(x: size.width * 0.5, y: -size.height * 0.18)
            let maxRadius = max(size.width, size.height) * 1.35
            let rayCount = 28
            for i in 0..<rayCount {
                let angle = Double.pi * (Double(i) / Double(rayCount - 1))
                let dx = CGFloat(cos(angle)) * maxRadius
                let dy = CGFloat(sin(angle)) * maxRadius
                var path = Path()
                path.move(to: origin)
                path.addLine(to: CGPoint(x: origin.x + dx, y: origin.y + dy))
                context.stroke(path, with: .color(Theme.brassBright.opacity(i % 2 == 0 ? 0.035 : 0.018)), lineWidth: i % 2 == 0 ? 1.2 : 0.6)
            }
            // Concentric arcs, like a navigator's compass rose.
            for (idx, r) in [CGFloat(0.28), 0.44, 0.62].enumerated() {
                let radius = maxRadius * r
                let rect = CGRect(x: origin.x - radius, y: origin.y - radius, width: radius * 2, height: radius * 2)
                context.stroke(Path(ellipseIn: rect), with: .color(Theme.brassBright.opacity(idx == 0 ? 0.06 : 0.035)), lineWidth: 0.8)
            }
            // Horizon rules.
            for (idx, y) in [size.height * 0.78, size.height * 0.785].enumerated() {
                var line = Path()
                line.move(to: CGPoint(x: size.width * 0.08, y: y))
                line.addLine(to: CGPoint(x: size.width * 0.92, y: y - (idx == 0 ? 0 : 6)))
                context.stroke(line, with: .color(Theme.brassBright.opacity(idx == 0 ? 0.07 : 0.04)), lineWidth: 0.8)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Winged roundel used as the app's small emblem (sidebar, headers).
struct RoundelEmblem: View {
    var size: CGFloat = 38
    var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width, h = canvasSize.height
            let rect = CGRect(origin: .zero, size: canvasSize).insetBy(dx: 1, dy: 1)
            let bgPath = Path(roundedRect: rect, cornerRadius: w * 0.26)
            context.fill(bgPath, with: .linearGradient(Gradient(colors: [Color(hex: 0x1A3247), Color(hex: 0x0C1822)]), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
            context.stroke(bgPath, with: .color(Theme.brass.opacity(0.75)), lineWidth: 1.2)
            let c = CGPoint(x: w / 2, y: h / 2)
            let r = w * 0.27
            context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Theme.brassBright), lineWidth: max(1.2, w * 0.045))
            // Wings (two slightly swept strokes).
            for dir in [-1.0, 1.0] {
                var wing = Path()
                wing.move(to: CGPoint(x: c.x + CGFloat(dir) * w * 0.11, y: c.y - h * 0.01))
                wing.addQuadCurve(to: CGPoint(x: c.x + CGFloat(dir) * w * 0.40, y: c.y - h * 0.15),
                                  control: CGPoint(x: c.x + CGFloat(dir) * w * 0.28, y: c.y - h * 0.10))
                wing.addLine(to: CGPoint(x: c.x + CGFloat(dir) * w * 0.27, y: c.y + h * 0.01))
                wing.closeSubpath()
                context.fill(wing, with: .color(Theme.paper.opacity(0.92)))
            }
            // Three vertical chord bars at the centre (like a tiny waveform).
            let bars: [CGFloat] = [0.22, 0.40, 0.28]
            for (i, bh) in bars.enumerated() {
                let bx = c.x + CGFloat(i - 1) * w * 0.105 - w * 0.035
                let barRect = CGRect(x: bx, y: c.y - h * bh / 2, width: w * 0.07, height: h * bh)
                context.fill(Path(roundedRect: barRect, cornerRadius: w * 0.035), with: .color(Theme.brassBright))
            }
        }
        .frame(width: size, height: size)
    }
}
