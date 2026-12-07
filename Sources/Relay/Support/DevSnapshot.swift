#if DEBUG
import AppKit

/// Debug builds only: with RELAY_SNAPSHOT=dir set, saves every open window
/// (popovers included) as dir/<appearance>-<n>.png in light and dark, then
/// quits. How the UI is checked from a terminal, since screen capture needs a
/// permission a build script doesn't have. Pair with RELAY_DATA=<copy>.
/// RELAY_SNAPSHOT_OPEN=settings|environments opens a popover;
/// RELAY_SNAPSHOT_RESPONSE=1 fills the open tab with a sample response.
@MainActor
enum DevSnapshot {
    static var dir: String? { ProcessInfo.processInfo.environment["RELAY_SNAPSHOT"] }
    /// Which popover to open first: "settings" or "environments".
    static var open: String? { ProcessInfo.processInfo.environment["RELAY_SNAPSHOT_OPEN"] }

    static func run() {
        guard let dir else { return }
        Task { @MainActor in
            if ProcessInfo.processInfo.environment["RELAY_SNAPSHOT_RESPONSE"] != nil, let id = Workspace.shared.selectedTabID {
                let body = ##"{"data":{"list":[{"_id":"69830fa2f634b8756ddb7d57","theme":"Tally","color":"#FFFFFF","default":true,"count":3}]},"message":"OK","status":200}"##
                Workspace.shared.responses[id] = .done(HTTPResult(
                    status: 200, headers: [("Content-Type", "application/json")], body: Data(body.utf8),
                    duration: 0.031, ttfb: 0.02, redirects: 0, finalURL: "https://example.test",
                    sentMethod: "POST", sentURL: "https://example.test", sentHeaders: [], sentBody: "{}",
                    kind: .json, text: body, pretty: JSONFormat.pretty(body)))
            }
            try? await Task.sleep(for: .seconds(2))
            if ProcessInfo.processInfo.environment["RELAY_SNAPSHOT_RESPONSE"] != nil, let id = Workspace.shared.selectedTabID {
                let body = ##"{"data":{"list":[{"_id":"69830fa2f634b8756ddb7d57","theme":"Tally","color":"#FFFFFF","default":true,"count":3}]},"message":"OK","status":200}"##
                Workspace.shared.responses[id] = .done(HTTPResult(
                    status: 200, headers: [("Content-Type", "application/json")], body: Data(body.utf8),
                    duration: 0.031, ttfb: 0.02, redirects: 0, finalURL: "https://example.test",
                    sentMethod: "POST", sentURL: "https://example.test", sentHeaders: [], sentBody: "{}",
                    kind: .json, text: body, pretty: JSONFormat.pretty(body)))
            }
            try? await Task.sleep(for: .seconds(2))
            // Which view a click at the top of the window would reach.
            if let window = NSApp.windows.first(where: \.isVisible), let frame = window.contentView?.superview {
                for (x, fromTop) in [(CGFloat(700), CGFloat(10)), (700, 24), (700, 45), (60, 24), (1100, 24)] {
                    let point = NSPoint(x: x, y: frame.bounds.height - fromTop)
                    let chain = sequence(first: frame.hitTest(point), next: { $0?.superview }).prefix(4)
                        .map { $0.map { String(describing: type(of: $0)) } ?? "nil" }
                    print("HIT x=\(Int(x)) top=\(Int(fromTop)):", chain.joined(separator: " < "))
                }
            }
            for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                NSApp.appearance = NSAppearance(named: appearance)
                try? await Task.sleep(for: .seconds(1))
                for (i, window) in NSApp.windows.filter(\.isVisible).enumerated() {
                    guard let view = window.contentView?.superview ?? window.contentView,
                          let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: "\(dir)/\(name)-\(i).png"))
                }
            }
            exit(0)
        }
    }
}
#endif
