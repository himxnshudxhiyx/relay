import AppKit
import Observation
import SwiftUI

/// One colour theme. Light and dark each have their own pick, and System
/// switches between the two with the Mac's appearance.
struct Palette {
    enum ID: String, CaseIterable, Identifiable {
        case sandTeal, paperLight, midnightIndigo, graphiteEmber, nordFrost, violetNight
        var id: String { rawValue }
        var palette: Palette { Palette.all[self]! }
    }

    let name: String
    let isDark: Bool
    let canvas, surface, sidebar, track, line: UInt32
    let text, secondary: UInt32
    let accent, onAccent, accentSoft: UInt32
    let green, amber, blue, purple, red: UInt32

    static let lightIDs: [ID] = [.sandTeal, .paperLight]
    static let darkIDs: [ID] = [.midnightIndigo, .graphiteEmber, .nordFrost, .violetNight]

    static let all: [ID: Palette] = [
        .sandTeal: Palette(name: "Sand and teal", isDark: false,
                           canvas: 0xFBFAF7, surface: 0xFFFFFF, sidebar: 0xF3EFE6, track: 0xF1EEE8, line: 0xE5E0D5,
                           text: 0x2B2A27, secondary: 0x7A756B,
                           accent: 0x0F766E, onAccent: 0xFFFFFF, accentSoft: 0xE2EEED,
                           green: 0x15803D, amber: 0xB45309, blue: 0x1D4ED8, purple: 0x7C3AED, red: 0xDC2626),
        .paperLight: Palette(name: "Paper light", isDark: false,
                             canvas: 0xFFFFFF, surface: 0xFAFBFC, sidebar: 0xF5F7F9, track: 0xEFF0F1, line: 0xE3E6EB,
                             text: 0x1F2328, secondary: 0x6B7280,
                             accent: 0x2563EB, onAccent: 0xFFFFFF, accentSoft: 0xE0E9FA,
                             green: 0x16A34A, amber: 0xD97706, blue: 0x2563EB, purple: 0x7C3AED, red: 0xDC2626),
        .midnightIndigo: Palette(name: "Midnight indigo", isDark: true,
                                 canvas: 0x0F1117, surface: 0x1C2030, sidebar: 0x12161F, track: 0x2A2E3D, line: 0x2A2F42,
                                 text: 0xE6E8EF, secondary: 0x8A90A6,
                                 accent: 0x6C7CFF, onAccent: 0x0F1117, accentSoft: 0x2A3155,
                                 green: 0x3DD68C, amber: 0xF5B547, blue: 0x60A5FA, purple: 0xC084FC, red: 0xF87171),
        .graphiteEmber: Palette(name: "Graphite ember", isDark: true,
                                canvas: 0x1A1A1A, surface: 0x262626, sidebar: 0x1E1E1E, track: 0x343434, line: 0x333333,
                                text: 0xEDEDED, secondary: 0x9A9A9A,
                                accent: 0xFF6C37, onAccent: 0x1A1A1A, accentSoft: 0x4D3329,
                                green: 0x4ADE80, amber: 0xFBBF24, blue: 0x60A5FA, purple: 0xC084FC, red: 0xF87171),
        .nordFrost: Palette(name: "Nord frost", isDark: true,
                            canvas: 0x2E3440, surface: 0x434C5E, sidebar: 0x343D4F, track: 0x4F5869, line: 0x4C566A,
                            text: 0xECEFF4, secondary: 0xA5ADBB,
                            accent: 0x88C0D0, onAccent: 0x2E3440, accentSoft: 0x4F6173,
                            green: 0xA3BE8C, amber: 0xEBCB8B, blue: 0x81A1C1, purple: 0xB48EAD, red: 0xBF616A),
        .violetNight: Palette(name: "Violet night", isDark: true,
                              canvas: 0x1E1B2E, surface: 0x2D2944, sidebar: 0x221E3A, track: 0x3B3751, line: 0x3B3657,
                              text: 0xF1EEFF, secondary: 0x9D97BF,
                              accent: 0xA78BFA, onAccent: 0x1E1B2E, accentSoft: 0x433B65,
                              green: 0x50FA7B, amber: 0xFFB86C, blue: 0x8BE9FD, purple: 0xFF79C6, red: 0xFF5555),
    ]
}

/// The light and dark theme picks. Observable, so a view that reads a
/// `Theme` colour redraws when either changes.
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    var light: Palette.ID { didSet { UserDefaults.standard.set(light.rawValue, forKey: "lightTheme") } }
    var dark: Palette.ID { didSet { UserDefaults.standard.set(dark.rawValue, forKey: "darkTheme") } }

    private init() {
        let d = UserDefaults.standard
        light = d.string(forKey: "lightTheme").flatMap(Palette.ID.init) ?? .sandTeal
        dark = d.string(forKey: "darkTheme").flatMap(Palette.ID.init) ?? .midnightIndigo
    }

    func palette(for appearance: NSAppearance) -> Palette {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark.palette : light.palette
    }
}

extension NSColor {
    /// A palette colour, resolved at draw time for the view's appearance.
    static func themed(_ key: KeyPath<Palette, UInt32>) -> NSColor {
        NSColor(name: nil) { NSColor(hex: ThemeStore.shared.palette(for: $0)[keyPath: key]) }
    }
}
