import SwiftUI

enum RemoteTheme {
    static let signal = Color.accentColor
    static let accent = Color.accentColor
    static let accentText = Color.accentColor
    static let onAccent = Color(nsColor: .selectedMenuItemTextColor)
    static let accentSurface = Color.accentColor.opacity(0.12)
    static let secondarySurface = Color.primary.opacity(0.045)
    static let applicationIcon: NSImage = {
        if let url = Bundle.main.url(forResource: "KPBRemote", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSApp.applicationIconImage ?? NSImage()
    }()
}

struct RemoteSettingsPageModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .formStyle(.grouped)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

extension View {
    func remoteSettingsPage() -> some View {
        modifier(RemoteSettingsPageModifier())
    }
}

struct RemoteStatusValue: View {
    let title: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.callout)
            .foregroundStyle(color)
            .lineLimit(2)
    }
}

enum RemoteMenuBarIcon {
    static func image(connected: Bool, recording: Bool) -> NSImage {
        if recording {
            let image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "KPB Remote，录音中")!
            image.isTemplate = true
            return image
        }

        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            let body = NSBezierPath(roundedRect: NSRect(x: 4.5, y: 1.25, width: 10, height: 15.5),
                                    xRadius: 3, yRadius: 3)
            body.lineWidth = 1.35
            body.stroke()

            let screen = NSBezierPath(roundedRect: NSRect(x: 6.8, y: 8, width: 5.4, height: 6),
                                      xRadius: 1.1, yRadius: 1.1)
            screen.lineWidth = 1
            screen.stroke()

            for (x, height) in [(8.0, 1.5), (9.25, 3.0), (10.5, 2.0)] as [(CGFloat, CGFloat)] {
                NSBezierPath(rect: NSRect(x: x, y: 9.4, width: 0.75, height: height)).fill()
            }

            let horizontal = NSBezierPath()
            horizontal.move(to: NSPoint(x: 6.6, y: 5.25))
            horizontal.line(to: NSPoint(x: 9.1, y: 5.25))
            horizontal.lineWidth = 1
            horizontal.stroke()
            let vertical = NSBezierPath()
            vertical.move(to: NSPoint(x: 7.85, y: 4))
            vertical.line(to: NSPoint(x: 7.85, y: 6.5))
            vertical.lineWidth = 1
            vertical.stroke()
            NSBezierPath(ovalIn: NSRect(x: 10.7, y: 4.8, width: 1.2, height: 1.2)).fill()

            if connected {
                NSBezierPath(ovalIn: NSRect(x: 14.25, y: 12.75, width: 4.5, height: 4.5)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = connected ? "KPB Remote，已连接" : "KPB Remote，等待连接"
        return image
    }
}
