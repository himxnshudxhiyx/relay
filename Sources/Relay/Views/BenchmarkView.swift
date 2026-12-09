import Charts
import SwiftUI

// MARK: - Run Benchmark sheet

struct BenchmarkSheet: View {
    let tabID: UUID
    private let ws = Workspace.shared
    @State private var config = BenchmarkConfig.last
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let request = ws.tab(tabID)?.draft ?? APIRequest()
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Run Benchmark").font(.app(17, .bold))
                HStack(spacing: 6) {
                    MethodBadge(method: request.method, size: 11)
                    Text(request.name + (ws.activeEnvironment.map { " · \($0.name)" } ?? ""))
                        .font(.app(12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            field("Number of requests") {
                HStack(spacing: 8) {
                    number($config.count).frame(width: 90)
                    ForEach([50, 100, 200, 500], id: \.self) { n in
                        Button("\(n)") { config.count = n }
                            .buttonStyle(ChoiceStyle(selected: config.count == n))
                    }
                }
            }

            field("Run at the same time (concurrency)") {
                PillPicker(options: [1, 5, 10, 25].map { ($0, "\($0)") }, selection: $config.concurrency,
                           fontSize: 12.5, height: 28)
            }

            HStack(alignment: .top, spacing: 12) {
                field("Warm-up", note: "not counted") { number($config.warmUp) }
                field("Timeout (s)", note: "per request") { number($config.timeout) }
                field("p95 budget (ms)", note: "flag if over") { number($config.budget) }
            }

            Toggle("Stop if more than 5% of requests fail", isOn: $config.stopOnFailures)
                .toggleStyle(.checkbox)
                .font(.app(12.5))

            Rectangle().fill(Theme.line).frame(height: 1)

            HStack(spacing: 10) {
                if let estimate {
                    Text("About \(estimate) at the current latency")
                        .font(.app(11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle(height: 32))
                    .keyboardShortcut(.cancelAction)
                Button("Run \(config.count) Requests") {
                    dismiss()
                    ws.runBenchmark(tabID, config: valid)
                }
                .buttonStyle(PrimaryButtonStyle(height: 32))
                .keyboardShortcut(.defaultAction)
                .disabled(config.count < 1)
            }
        }
        .padding(22)
        .frame(width: 460)
    }

    /// Clamped to what's sensible, whatever was typed.
    private var valid: BenchmarkConfig {
        var c = config
        c.count = min(max(c.count, 1), 5000)
        c.warmUp = min(max(c.warmUp, 0), 100)
        c.timeout = min(max(c.timeout, 1), 300)
        c.budget = max(c.budget, 1)
        return c
    }

    /// From the last single send in this tab, if there was one.
    private var estimate: String? {
        guard case .done(let result)? = ws.responses[tabID] else { return nil }
        let seconds = result.duration * Double(config.count + config.warmUp) / Double(config.concurrency)
        return seconds < 60 ? "\(max(Int(seconds.rounded()), 1)) s" : "\(Int((seconds / 60).rounded())) min"
    }

    private func field<Content: View>(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.app(12.5, .semibold)).foregroundStyle(Theme.text.opacity(0.85))
            content()
            if let note {
                Text(note).font(.app(11)).foregroundStyle(.secondary)
            }
        }
    }

    private func number(_ value: Binding<Int>) -> some View {
        TextField("", value: value, format: .number).font(.code(13)).fieldChrome()
    }

    private func number(_ value: Binding<Double>) -> some View {
        TextField("", value: value, format: .number).font(.code(13)).fieldChrome()
    }
}

private struct ChoiceStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.code(12.5, selected ? .bold : .regular))
            .foregroundStyle(selected ? Theme.accent : Theme.text.opacity(0.85))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.accentSoft : Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? .clear : Theme.line))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

// MARK: - Benchmark tab

struct BenchmarkPanel: View {
    let tabID: UUID
    private let ws = Workspace.shared

    var body: some View {
        if let run = ws.benchmarks[tabID] {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if run.isRunning {
                        RunningBenchmark(tabID: tabID, run: run)
                    } else {
                        BenchmarkResults(tabID: tabID, run: run)
                    }
                }
                .padding(20)
            }
        } else {
            EmptyState(symbol: "chart.bar.xaxis", title: "No benchmark yet",
                       message: "Send this request many times and see p50, p95 and p99.") {
                Button("Run Benchmark…") { ws.benchmark(tabID) }
                    .buttonStyle(SecondaryButtonStyle(height: 28))
            }
        }
    }
}

private struct RunningBenchmark: View {
    let tabID: UUID
    let run: BenchmarkRun
    private let ws = Workspace.shared

    var body: some View {
        let stats = run.stats
        let done = run.samples.count
        let total = run.config.count
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(run.measuredFrom == nil ? "Warming up · \(run.config.warmUp) requests not counted"
                                             : "Running · \(done) of \(total) requests")
                    .font(.app(15, .semibold))
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    Text(progressLine(done: done, total: total))
                        .font(.code(11.5))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { ws.stopBenchmark(tabID) } label: {
                Label("Stop", systemImage: "stop.fill").foregroundStyle(Theme.red)
            }
            .buttonStyle(SecondaryButtonStyle(height: 32))
            .help("Stop and keep the results so far")
        }

        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule().fill(Theme.accent).frame(width: geo.size.width * CGFloat(done) / CGFloat(max(total, 1)))
            }
        }
        .frame(height: 8)
        .animation(Motion.quick, value: done)

        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            Tile(label: "p50", value: ms(stats.percentile(0.5)))
            Tile(label: "p95", value: ms(stats.percentile(0.95)), highlighted: true)
            Tile(label: "p99", value: ms(stats.percentile(0.99)))
            Tile(label: "errors", value: "\(run.failures)", unit: nil, valueColor: run.failures == 0 ? Theme.green : Theme.red)
        }

        ChartCard(title: "Live latency", note: "numbers settle as more requests finish") {
            ScatterChart(run: run, p95: stats.percentile(0.95))
        }

        Text("You can keep working in other tabs while this runs. Stopping keeps the results so far.")
            .font(.app(11.5))
            .foregroundStyle(.secondary)
    }

    private func progressLine(done: Int, total: Int) -> String {
        guard run.measuredFrom != nil else { return "concurrency \(run.config.concurrency)" }
        let elapsed = run.elapsed
        var parts = [String(format: "%.1f s elapsed", elapsed)]
        if done > 0 {
            parts.append("about \(Int((elapsed / Double(done) * Double(total - done)).rounded())) s left")
        }
        parts.append("concurrency \(run.config.concurrency)")
        return parts.joined(separator: " · ")
    }
}

struct BenchmarkResults: View {
    let tabID: UUID
    let run: BenchmarkRun
    private let ws = Workspace.shared

    var body: some View {
        let stats = run.stats
        let p95 = stats.percentile(0.95)
        let ok = run.samples.count - run.failures

        // Buttons beside the title when there's room, under it when not.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 8) {
                heading.fixedSize()
                Spacer(minLength: 8)
                actions
            }
            VStack(alignment: .leading, spacing: 12) {
                heading
                HStack(spacing: 8) { actions }
            }
        }

        FlowLayout(spacing: 8) {
            if let reason = run.stopReason {
                Chip(text: "\(reason) after \(run.samples.count) of \(run.config.count)", color: Theme.amber)
            }
            if run.failures == 0 {
                Chip(text: "✓ \(ok) / \(run.samples.count) succeeded", color: Theme.green)
            } else {
                Chip(text: "\(run.failures) failed · \(ok) succeeded", color: Theme.red)
                    .help(run.samples.first { !$0.ok }.map { $0.error ?? "HTTP \($0.status ?? 0)" } ?? "")
            }
            if let p95 {
                let within = p95 <= Double(run.config.budget)
                Chip(text: "p95 \(Int(p95.rounded())) ms — \(within ? "within" : "over") \(run.config.budget) ms budget",
                     color: within ? Theme.green : Theme.amber)
            }
            if let mean = stats.mean {
                Chip(text: "avg \(Int(mean.rounded())) ms", color: nil)
            }
        }

        if stats.latencies.isEmpty {
            EmptyState(symbol: "exclamationmark.triangle", title: "No successful requests",
                       message: run.samples.first?.error ?? "Every request failed, so there's no latency to show.")
                .frame(height: 200)
        } else {
            // One row of six across the pane; two rows of three when it's narrow.
            let tiles = [("min", stats.min), ("p50", stats.percentile(0.5)), ("p90", stats.percentile(0.9)),
                         ("p95", p95), ("p99", stats.percentile(0.99)), ("max", stats.max)]
            ViewThatFits(in: .horizontal) {
                Grid(horizontalSpacing: 8) {
                    GridRow { ForEach(tiles, id: \.0) { Tile(label: $0.0, value: ms($0.1), highlighted: $0.0 == "p95") } }
                }
                .frame(minWidth: 640)
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach([0, 3], id: \.self) { start in
                        GridRow {
                            ForEach(tiles[start..<start + 3], id: \.0) { Tile(label: $0.0, value: ms($0.1), highlighted: $0.0 == "p95") }
                        }
                    }
                }
            }

            ChartCard(title: "Latency distribution", legend: stats) {
                Histogram(stats: stats)
            }

            ChartCard(title: "Every request, in order", note: "spikes above the dashed p95 line are highlighted") {
                ScatterChart(run: run, p95: p95)
            }

            HStack(alignment: .top, spacing: 16) {
                SlowestCard(run: run)
                HistoryCard(records: ws.benchmarkHistory[run.requestID] ?? [])
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(run.samples.count) requests · \(run.name)")
                .font(.app(15, .semibold))
                .lineLimit(1)
            Text(detailLine)
                .font(.code(11.5))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var actions: some View {
        Button { ws.benchmark(tabID) } label: { Label("Re-run", systemImage: "arrow.clockwise") }
            .buttonStyle(SecondaryButtonStyle(height: 30))
            .help("Change the options and run again")
        Button("Copy as Table") { ws.copy(run.table, "benchmark table") }
            .buttonStyle(SecondaryButtonStyle(height: 30))
            .help("Tab-separated, so it pastes into a spreadsheet")
        Menu {
            Button("Every Request as CSV…") {
                FilePanels.save(Data(run.csv.utf8), suggestedName: "\(fileName) benchmark.csv")
            }
            Button("Summary as Text…") {
                FilePanels.save(Data(run.table.utf8), suggestedName: "\(fileName) benchmark.txt")
            }
        } label: {
            HStack(spacing: 6) {
                Text("Export")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .buttonStyle(SecondaryButtonStyle(height: 30))
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var detailLine: String {
        var parts = ["concurrency \(run.config.concurrency)"]
        if run.config.warmUp > 0 { parts.append("\(run.config.warmUp) warm-up excluded") }
        parts.append(String(format: "%.1f s", run.elapsed))
        if run.elapsed > 0 { parts.append(String(format: "%.1f req/s", Double(run.samples.count) / run.elapsed)) }
        if let env = run.environment { parts.append(env) }
        parts.append(run.created.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
    }

    private var fileName: String {
        Format.responseFileName(name: run.name, url: ws.tab(tabID)?.draft.url ?? "").replacingOccurrences(of: "/", with: "-")
    }
}

// MARK: - Pieces

private func ms(_ value: Double?) -> String {
    value.map { String(Int($0.rounded())) } ?? "–"
}

private struct Tile: View {
    let label: String
    let value: String
    var unit: String? = "ms"
    var highlighted = false
    var valueColor: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.code(11.5, .bold)).foregroundStyle(highlighted ? Theme.accent : Theme.secondaryText)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.code(19, .bold)).foregroundStyle(valueColor ?? Theme.text)
                    .contentTransition(.numericText())
                if let unit {
                    Text(unit).font(.code(11)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 10).fill(highlighted ? Theme.accentSoft : Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(highlighted ? Theme.accent : Theme.line))
    }
}

private struct Chip: View {
    let text: String
    let color: Color?

    var body: some View {
        Text(text)
            .font(color == nil ? .code(11.5) : .app(11.5, .semibold))
            .foregroundStyle(color ?? Theme.text.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(color?.opacity(0.14) ?? Theme.track))
    }
}

/// Chips that wrap onto a second line when the pane is narrow.
private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}

private struct ChartCard<Content: View>: View {
    let title: String
    var note: String?
    /// Shows the colour key and the dashed percentile lines' values.
    var legend: BenchmarkStats?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.app(13, .semibold))
                Spacer()
                if let note {
                    Text(note).font(.app(11.5)).foregroundStyle(.secondary)
                }
            }
            if let stats = legend {
                FlowLayout(spacing: 12) {
                    swatch(Theme.accent, "under p95")
                    swatch(Theme.amber, "slowest 5%")
                    key("p50", stats.percentile(0.5), Theme.secondaryText)
                    key("p95", stats.percentile(0.95), Theme.amber)
                    key("p99", stats.percentile(0.99), Theme.red)
                }
            }
            content
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
    }

    private func key(_ label: String, _ value: Double?, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Rectangle().fill(color).frame(width: 1, height: 10)
            Text("\(label) \(ms(value))").font(.code(11)).foregroundStyle(color)
        }
    }

    private func swatch(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            Text(label).font(.app(11.5)).foregroundStyle(.secondary)
        }
    }
}

private struct Histogram: View {
    let stats: BenchmarkStats

    private struct Bin: Identifiable {
        let id: Int
        let from: Double
        let to: Double
        let count: Int
    }

    var body: some View {
        let p95 = stats.percentile(0.95) ?? 0
        Chart {
            ForEach(bins) { bin in
                bar(bin, slow: bin.to > p95 + 0.5)
            }
            marker("p50", stats.percentile(0.5), Theme.secondaryText)
            marker("p95", stats.percentile(0.95), Theme.amber)
            marker("p99", stats.percentile(0.99), Theme.red)
        }
        .chartXScale(domain: domain)
        .chartXAxis {
            AxisMarks { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel { if let v = value.as(Double.self) { Text("\(Int(v)) ms") } }
            }
        }
        .chartYAxis {
            AxisMarks { AxisGridLine().foregroundStyle(Theme.line) }
        }
        .frame(height: 180)
    }

    private func bar(_ bin: Bin, slow: Bool) -> some ChartContent {
        RectangleMark(xStart: .value("From", bin.from), xEnd: .value("To", bin.to),
                yStart: .value("Requests", 0), yEnd: .value("Requests", bin.count))
            .foregroundStyle(slow ? Theme.amber : Theme.accent)
            .cornerRadius(2)
    }

    private func marker(_ label: String, _ value: Double?, _ color: Color) -> some ChartContent {
        RuleMark(x: .value(label, value ?? 0))
            .foregroundStyle(color)
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .opacity(value == nil ? 0 : 1)
    }

    private var domain: ClosedRange<Double> {
        // A little room on the right so the last axis label isn't clipped.
        let lo = stats.min ?? 0
        let hi = Swift.max(stats.max ?? 1, lo + 1)
        return lo...(hi + (hi - lo) * 0.06)
    }

    /// About 20 equal-width bins from the fastest to the slowest request.
    private var bins: [Bin] {
        guard let lo = stats.min, let hi = stats.max else { return [] }
        let count = 20
        let width = max((hi - lo) / Double(count), 1)
        var counts = Array(repeating: 0, count: count)
        for ms in stats.latencies { counts[min(Int((ms - lo) / width), count - 1)] += 1 }
        return counts.enumerated().map { i, c in Bin(id: i, from: lo + Double(i) * width, to: lo + Double(i + 1) * width, count: c) }
    }
}

private struct ScatterChart: View {
    let run: BenchmarkRun
    let p95: Double?

    var body: some View {
        Chart {
            ForEach(run.samples.filter(\.ok), id: \.index) { s in
                PointMark(x: .value("Request", s.index), y: .value("Latency", s.ms))
                    .symbolSize(14)
                    .foregroundStyle(p95.map { s.ms > $0 } == true ? Theme.amber : Theme.accent.opacity(0.85))
            }
            ForEach(run.samples.filter { !$0.ok }, id: \.index) { s in
                PointMark(x: .value("Request", s.index), y: .value("Latency", s.ms))
                    .symbol(.cross)
                    .symbolSize(30)
                    .foregroundStyle(Theme.red)
            }
            if let p95 {
                RuleMark(y: .value("p95", p95))
                    .foregroundStyle(Theme.amber)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .annotation(position: .top, alignment: .trailing) {
                        Text("p95 \(ms(p95))").font(.code(10.5, .medium)).foregroundStyle(Theme.amber)
                    }
            }
        }
        .chartXScale(domain: 1...max(run.config.count, 2))
        .chartXAxis {
            AxisMarks { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel { if let v = value.as(Int.self) { Text("#\(v)") } }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel { if let v = value.as(Double.self) { Text("\(Int(v))") } }
            }
        }
        .frame(height: 170)
    }
}

private struct SlowestCard: View {
    let run: BenchmarkRun

    var body: some View {
        let slowest = run.samples.filter(\.ok).sorted { $0.ms > $1.ms }.prefix(5)
        VStack(alignment: .leading, spacing: 10) {
            Text("Slowest requests").font(.app(13, .semibold))
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
                GridRow {
                    ForEach(["#", "Latency", "Started", "Status"], id: \.self) {
                        Text($0).font(.code(11.5)).foregroundStyle(.secondary)
                    }
                }
                ForEach(Array(slowest), id: \.index) { s in
                    GridRow {
                        Text("#\(s.index)")
                        Text("\(ms(s.ms)) ms").foregroundStyle(Theme.amber)
                        Text(String(format: "+%.1f s", s.startedAt)).foregroundStyle(.secondary)
                        Text(s.status.map(String.init) ?? "–").foregroundStyle(Theme.status(s.status ?? 0))
                    }
                    .font(.code(11.5))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
    }
}

private struct HistoryCard: View {
    let records: [BenchmarkRecord]

    var body: some View {
        let budget = Double(records.first?.budget ?? 800)
        let scale = max(budget * 1.25, records.map(\.p95).max() ?? 0)
        VStack(alignment: .leading, spacing: 10) {
            Text("p95 across runs").font(.app(13, .semibold))
            ForEach(records.prefix(5), id: \.self) { r in
                HStack(spacing: 10) {
                    Text(r.date.formatted(.relative(presentation: .named)))
                        .font(.app(11.5))
                        .foregroundStyle(Theme.text.opacity(0.85))
                        .frame(width: 110, alignment: .leading)
                        .lineLimit(1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.track)
                            Capsule().fill(r.withinBudget ? Theme.green : Theme.amber)
                                .frame(width: geo.size.width * min(r.p95 / scale, 1))
                        }
                    }
                    .frame(height: 8)
                    Text("\(ms(r.p95)) ms")
                        .font(.code(11.5))
                        .foregroundStyle(r.withinBudget ? Theme.green : Theme.amber)
                        .frame(width: 64, alignment: .trailing)
                }
            }
            Text("Bar = p95 against the \(Int(budget)) ms budget")
                .font(.app(11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line))
    }
}
