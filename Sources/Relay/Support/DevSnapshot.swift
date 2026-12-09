#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: with RELAY_SNAPSHOT=dir set, saves every open window
/// (popovers included) as dir/<appearance>-<n>.png in light and dark, then
/// quits. How the UI is checked from a terminal, since screen capture needs a
/// permission a build script doesn't have. Pair with RELAY_DATA=<copy>.
/// RELAY_SNAPSHOT_OPEN=settings|environments|benchmark opens a popover or sheet;
/// RELAY_SNAPSHOT_BENCHMARK=<url> runs a real benchmark against that URL;
/// RELAY_SNAPSHOT_RESPONSE=1 fills the open tab with a sample response.
@MainActor
enum DevSnapshot {
    static var dir: String? { ProcessInfo.processInfo.environment["RELAY_SNAPSHOT"] }
    /// Which popover to open first: "settings" or "environments".
    static var open: String? { ProcessInfo.processInfo.environment["RELAY_SNAPSHOT_OPEN"] }

    static func run() {
        guard let dir else { return }
        Task { @MainActor in
            let env = ProcessInfo.processInfo.environment
            let ws = Workspace.shared
            try? await Task.sleep(for: .seconds(2))
            if env["RELAY_SNAPSHOT_RESPONSE"] != nil, let id = ws.selectedTabID {
                let body = ##"{"data":{"list":[{"_id":"69830fa2f634b8756ddb7d57","theme":"Tally","color":"#FFFFFF","default":true,"count":3}]},"message":"OK","status":200}"##
                ws.responses[id] = .done(HTTPResult(
                    status: 200, headers: [("Content-Type", "application/json")], body: Data(body.utf8),
                    duration: 0.031, ttfb: 0.02, redirects: 0, finalURL: "https://example.test",
                    sentMethod: "POST", sentURL: "https://example.test", sentHeaders: [], sentBody: "{}",
                    kind: .json, text: body, pretty: JSONFormat.pretty(body)))
            }
            if open == "benchmark", let id = ws.selectedTabID {
                ws.benchmark(id)
            }
            // RELAY_SNAPSHOT_BENCHMARK=<url>: benchmark that URL for real, capturing mid-run and at the end.
            if let url = env["RELAY_SNAPSHOT_BENCHMARK"], let id = ws.selectedTabID {
                ws.updateDraft(id) { $0.method = "POST"; $0.url = url }
                var config = BenchmarkConfig()
                config.count = 120
                config.warmUp = 3
                config.budget = 120
                ws.runBenchmark(id, config: config)
                try? await Task.sleep(for: .seconds(1.2))
                capture("running")
                while ws.benchmarks[id]?.isRunning == true { try? await Task.sleep(for: .milliseconds(200)) }
                // The whole results panel, taller than any screen.
                let renderer = ImageRenderer(content: VStack(alignment: .leading, spacing: 16) {
                    if let run = ws.benchmarks[id] { BenchmarkResults(tabID: id, run: run) }
                }.padding(20).frame(width: 900).background(Theme.panel).environment(\.colorScheme, .dark))
                renderer.scale = 2
                if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: "\(dir)/panel.png"))
                }
                if let run = ws.benchmarks[id] {
                    let s = run.stats
                    print("BENCH samples=\(run.samples.count) failures=\(run.failures) p50=\(s.percentile(0.5) ?? -1) p95=\(s.percentile(0.95) ?? -1) elapsed=\(run.elapsed) stop=\(run.stopReason ?? "-") error=\(run.samples.first { !$0.ok }.map { "\($0.status ?? 0) \($0.error ?? "")" } ?? "-")")
                }
            }
            try? await Task.sleep(for: .seconds(1.5))
            for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                NSApp.appearance = NSAppearance(named: appearance)
                try? await Task.sleep(for: .seconds(1))
                capture(name)
            }
            exit(0)
        }
    }

    private static func capture(_ name: String) {
        guard let dir else { return }
        for (i, window) in NSApp.windows.filter(\.isVisible).enumerated() {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: "\(dir)/\(name)-\(i).png"))
        }
    }
}
#endif
