import AppKit
import SwiftUI

// Colours, and the pieces every card is made of.

enum Ink {
    static let primary = Color.white
    static let secondary = Color.white.opacity(0.66)
    static let muted = Color.white.opacity(0.45)
    static let card = Color(red: 0.086, green: 0.102, blue: 0.102)
    static let track = Color.white.opacity(0.14)
    static let blue = Color(red: 0.29, green: 0.58, blue: 0.95)
    static let good = Color(red: 0.04, green: 0.67, blue: 0.14)
    static let warning = Color(red: 0.98, green: 0.70, blue: 0.08)
    static let critical = Color(red: 0.93, green: 0.32, blue: 0.32)
}

/// A card's colour: one per kind of card; warning and critical take over whatever the kind.
enum Tint {
    static let cpu = Color(red: 0.31, green: 0.62, blue: 0.98)
    static let gpu = Color(red: 0.64, green: 0.53, blue: 0.98)
    static let ram = Color(red: 0.98, green: 0.76, blue: 0.18)
    static let net = Color(red: 0.16, green: 0.79, blue: 0.86)
    static let upload = Color(red: 0.13, green: 0.80, blue: 0.47)
    static let jave = Color(red: 0.95, green: 0.42, blue: 0.60)
    static let claude = Color(red: 0.95, green: 0.56, blue: 0.30)
    static let disk = Color(red: 0.55, green: 0.68, blue: 0.82)
    static let battery = Color(red: 0.55, green: 0.83, blue: 0.30)
    static let music = Color(red: 0.98, green: 0.36, blue: 0.42)
    static let calendar = Color(red: 0.42, green: 0.56, blue: 1.0)
}

/// An on/off choice. Not a system Toggle: those draw as inactive in a panel that never becomes the key window.
struct Chip: View {
    var title: String
    var icon: String?
    var tint: Color
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: on ? "checkmark" : icon ?? "circle").font(.system(size: 10, weight: .bold)).foregroundStyle(on ? tint : Ink.muted).frame(width: 12)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? Ink.primary : Ink.secondary).fixedSize()
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(tint.opacity(on ? 0.28 : 0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(on ? tint.opacity(0.6) : Ink.track, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Card<C: View>: View {
    var tint: Color
    /// Something is going on in this card: a stronger wash and edge.
    var active = false
    @ViewBuilder var content: C
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous), rtl = Prefs.shared.language == .ar
        content.padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                shape.fill(Ink.card)
                shape.fill(LinearGradient(colors: [tint.opacity(active ? 0.34 : 0.20), tint.opacity(0.03)],
                                          // from the title's corner: gradients do not flip in right-to-left
                                          startPoint: UnitPoint(x: rtl ? 1 : 0, y: 0), endPoint: UnitPoint(x: rtl ? 0.25 : 0.75, y: 1)))
                shape.strokeBorder(tint.opacity(active ? 0.55 : 0.28), lineWidth: 1)
            }
            .animation(.easeOut(duration: 0.3), value: active)
    }
}

struct CardTitle: View {
    var title: String, icon: String, tint: Color
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).symbolRenderingMode(.monochrome)
            Text(title)
        }
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
    }
}

struct Bar: View {
    var fraction: Double
    var color = Ink.blue
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Ink.track)
                Capsule().fill(color).frame(width: fraction > 0 ? max(5, g.size.width * min(1, fraction)) : 0)
            }
        }
        .frame(height: 5)
        .animation(.easeOut(duration: 0.4), value: fraction)
        .accessibilityLabel(percent(fraction))
    }
}

/// The last minute; the newest is where the line of reading ends.
struct Spark: View {
    var series: [([Double], Color)]
    var top: Double
    var body: some View {
        let rtl = Prefs.shared.language == .ar
        Canvas { ctx, size in
            for (values, color) in series where values.count > 1 {
                var p = Path()
                for (i, v) in values.reversed().enumerated() {
                    let pt = CGPoint(x: size.width * (rtl ? CGFloat(i) / 59 : 1 - CGFloat(i) / 59), y: (size.height - 1.5) * (1 - min(1, v / top)) + 0.75)
                    i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                }
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
        .frame(maxHeight: .infinity)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

struct Rate: View {
    var icon: String, value: Double, color: Color
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold)).foregroundStyle(value >= 1000 ? color : Ink.muted)
            Text(verbatim: speed(value)).font(.system(size: 11)).monospacedDigit().foregroundStyle(value >= 1000 ? Ink.primary : Ink.muted)
        }
        .fixedSize()
    }
}

struct AppIcon: View {
    var path: String
    var body: some View {
        Group {
            if path.isEmpty { Image(systemName: "terminal").foregroundStyle(Ink.secondary) }
            else { Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable() }
        }
        .frame(width: 16, height: 16)
    }
}

extension View {
    /// A click opens this card up to fill the panel.
    @MainActor func opens(_ s: Section, _ model: Model) -> some View {
        contentShape(Rectangle()).onTapGesture { model.focus = s }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(tr("Shows more", "يعرض تفاصيل أكتر"))
    }
}

/// Chips side by side, as many in a row as fit.
struct Flow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = rows(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? r.map(\.width).max() ?? 0, height: r.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, r.count - 1)))
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = b.minY
        for r in rows(b.width, subviews) {
            var x = b.minX
            for i in r.items { let s = subviews[i].sizeThatFits(.unspecified); subviews[i].place(at: CGPoint(x: x, y: y), proposal: .unspecified); x += s.width + spacing }
            y += r.height + spacing
        }
    }
    private func rows(_ width: CGFloat, _ v: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var out: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        for i in v.indices {
            let s = v[i].sizeThatFits(.unspecified)
            if let l = out.last, l.width + spacing + s.width <= width { out[out.count - 1] = (l.items + [i], l.width + spacing + s.width, max(l.height, s.height)) }
            else { out.append(([i], s.width, s.height)) }
        }
        return out
    }
}
