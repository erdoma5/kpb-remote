import SwiftUI

enum RemoteAppearance {
    static let canvas = adaptive(0xf5f7f3, 0x131b1a)
    static let sidebar = adaptive(0xeaf0ea, 0x17221f)
    static let surface = adaptive(0xffffff, 0x1d2825)
    static let inset = adaptive(0xeef3ed, 0x253530)
    static let border = adaptive(0xdce4db, 0x34433d)
    static let ink = adaptive(0x1b2c25, 0xecf5ef)
    static let muted = adaptive(0x536761, 0xaebeb7)
    static let accent = adaptive(0x28674f, 0xa8e3c8)
    static let selected = adaptive(0xd7e9df, 0x29493d)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                           blue: Double(rgb & 255) / 255, alpha: 1)
        })
    }
}

extension View {
    func remoteCard(padding: CGFloat = 18) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        return self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RemoteAppearance.surface, in: shape)
            .overlay { shape.strokeBorder(RemoteAppearance.border, lineWidth: 1).allowsHitTesting(false) }
    }
}

struct RemoteGlyph: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(RemoteAppearance.accent)
            .frame(width: 35, height: 35)
            .background(RemoteAppearance.inset, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

struct RemotePill: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(RemoteAppearance.accent)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RemoteAppearance.inset, in: Capsule())
    }
}

struct RemoteCardHeading: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        HStack(spacing: 11) {
            RemoteGlyph(symbol: symbol)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(RemoteAppearance.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
