import AppKit
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }

    /// Resolves against the view's appearance at draw time, so one token
    /// serves light and dark without views checking the colour scheme.
    static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        }
    }
}

extension Color {
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: .dynamic(light: light, dark: dark))
    }
}

enum Theme {
    /// A palette colour. Reading the store here, inside a view's body, is what
    /// makes the view redraw when the theme pick changes.
    private static func color(_ key: KeyPath<Palette, UInt32>) -> Color {
        let store = ThemeStore.shared
        _ = (store.light, store.dark)
        return Color(nsColor: .themed(key))
    }

    // `accent` is for text, underlines and fills; `onAccent` is text on a fill.
    static var accent: Color     { color(\.accent) }
    static var accentFill: Color { color(\.accent) }
    static var onAccent: Color   { color(\.onAccent) }
    static var accentSoft: Color { color(\.accentSoft) }

    static var canvas: Color   { color(\.canvas) }
    static var panel: Color    { color(\.canvas) }
    static var editor: Color   { color(\.canvas) }
    /// Card headers, inputs, buttons, the open tab: one step up from the canvas.
    static var surface: Color  { color(\.surface) }
    static var chrome: Color   { color(\.surface) }
    static var field: Color    { color(\.surface) }
    static var selected: Color { color(\.surface) }
    /// The recessed groove behind segmented controls.
    static var track: Color    { color(\.track) }
    static var sidebar: Color  { color(\.sidebar) }
    static var line: Color     { color(\.line) }
    static var text: Color     { color(\.text) }
    static var secondaryText: Color { color(\.secondary) }
    static let hover = Color.primary.opacity(0.06)

    static var green: Color  { color(\.green) }
    static var amber: Color  { color(\.amber) }
    static var blue: Color   { color(\.blue) }
    static var purple: Color { color(\.purple) }
    static var red: Color    { color(\.red) }
    static var teal: Color   { color(\.accent) }
    static var pink: Color   { color(\.purple) }

    static func method(_ method: String) -> Color {
        switch method.uppercased() {
        case "GET":     return green
        case "POST":    return amber
        case "PUT":     return blue
        case "PATCH":   return purple
        case "DELETE":  return red
        case "HEAD":    return teal
        case "OPTIONS": return pink
        default:        return .secondary
        }
    }

    static func status(_ code: Int) -> Color {
        switch code {
        case 200..<300: return green
        case 300..<400: return blue
        case 400..<500: return amber
        case 500...:    return red
        default:        return .secondary
        }
    }

    static func variable(_ source: VariableScope.Source) -> Color {
        switch source {
        case .environment: return green
        case .collection:  return accent
        case .dynamic:     return purple
        case .missing:     return red
        }
    }
}

/// The app's two animation speeds, so every transition feels the same.
enum Motion {
    /// Switching what fills a pane: tabs, sections, body modes.
    static let quick = Animation.easeOut(duration: 0.16)
    /// Something moving or growing: folders opening, the response pane moving.
    static let panel = Animation.snappy(duration: 0.24)
}
