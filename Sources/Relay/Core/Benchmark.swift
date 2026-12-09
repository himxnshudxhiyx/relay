import Foundation

/// The options in the Run Benchmark sheet; the last ones used are remembered.
struct BenchmarkConfig: Codable, Equatable {
    var count = 200
    var concurrency = 5
    /// Sent first and not counted, so connection setup doesn't skew the numbers.
    var warmUp = 5
    /// Seconds per request.
    var timeout: Double = 10
    /// p95 above this many milliseconds is flagged.
    var budget = 800
    var stopOnFailures = true

    /// More failures than this stops the run, when `stopOnFailures` is on.
    var failureLimit: Int { count / 20 }

    static var last: BenchmarkConfig {
        get {
            UserDefaults.standard.data(forKey: "benchmarkConfig")
                .flatMap { try? JSONDecoder().decode(BenchmarkConfig.self, from: $0) } ?? BenchmarkConfig()
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "benchmarkConfig") }
    }
}

/// One measured request.
struct BenchmarkSample {
    /// 1-based, in the order requests were started.
    let index: Int
    /// Seconds after the measured part of the run began.
    let startedAt: TimeInterval
    let ms: Double
    /// nil when the request never got a response.
    let status: Int?
    var error: String?

    /// 4xx, 5xx and errors are failures: counted, never mixed into latency.
    var ok: Bool { status.map { $0 < 400 } ?? false }
}

/// Percentiles over the successful requests, by nearest rank.
struct BenchmarkStats {
    /// Sorted, fastest first.
    let latencies: [Double]

    init(_ samples: [BenchmarkSample]) {
        latencies = samples.filter(\.ok).map(\.ms).sorted()
    }

    func percentile(_ p: Double) -> Double? {
        guard !latencies.isEmpty else { return nil }
        let rank = Int((p * Double(latencies.count)).rounded(.up))
        return latencies[Swift.min(Swift.max(rank, 1), latencies.count) - 1]
    }

    var min: Double? { latencies.first }
    var max: Double? { latencies.last }
    var mean: Double? { latencies.isEmpty ? nil : latencies.reduce(0, +) / Double(latencies.count) }
}

/// A benchmark in a tab: running, finished or stopped.
struct BenchmarkRun {
    let config: BenchmarkConfig
    let requestID: UUID
    let name: String
    let environment: String?
    let created = Date()
    /// When warm-up ended and measuring began; nil while warming up.
    var measuredFrom: Date?
    var samples: [BenchmarkSample] = []
    var finished: Date?
    /// Why it ended early: stopped by hand, or too many failures.
    var stopReason: String?

    var isRunning: Bool { finished == nil }
    /// "128/200" on the tab while it runs.
    var progressBadge: String? { isRunning ? "\(samples.count)/\(config.count)" : nil }
    var failures: Int { samples.filter { !$0.ok }.count }
    var stats: BenchmarkStats { BenchmarkStats(samples) }

    var elapsed: TimeInterval {
        guard let start = measuredFrom else { return 0 }
        return (finished ?? Date()).timeIntervalSince(start)
    }

    /// Tab-separated, so it pastes into a spreadsheet as a table.
    var table: String {
        let s = stats
        let rows: [(String, Double?)] = [("min", s.min), ("p50", s.percentile(0.5)), ("p90", s.percentile(0.9)),
                                         ("p95", s.percentile(0.95)), ("p99", s.percentile(0.99)), ("max", s.max), ("avg", s.mean)]
        return "\(name) · \(samples.count) requests · concurrency \(config.concurrency)\n"
            + rows.map(\.0).joined(separator: "\t") + "\n"
            + rows.map { $0.1.map { String(Int($0.rounded())) } ?? "–" }.joined(separator: "\t") + "\n"
    }

    var csv: String {
        "request,started_s,latency_ms,status,error\n" + samples.sorted { $0.index < $1.index }.map { s in
            let error = (s.error ?? "").replacingOccurrences(of: "\"", with: "\"\"")
            return "\(s.index),\(String(format: "%.3f", s.startedAt)),\(Int(s.ms.rounded())),\(s.status.map(String.init) ?? ""),\"\(error)\""
        }.joined(separator: "\n") + "\n"
    }
}

/// A finished run's p95, kept per request for the sidebar badge and the
/// "p95 across runs" list.
struct BenchmarkRecord: Codable, Hashable {
    var date: Date
    var p95: Double
    var budget: Int
    var count: Int

    var withinBudget: Bool { p95 <= Double(budget) }
}
