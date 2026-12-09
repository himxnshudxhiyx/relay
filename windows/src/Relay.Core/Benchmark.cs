using System.Globalization;

namespace Relay.Core;

// Ported from Benchmark.swift: send a request many times and report p50 / p95 / p99.

/// <summary>The options in the Run Benchmark sheet; the last ones used are remembered.</summary>
public sealed record BenchmarkConfig
{
    public int Count { get; init; } = 200;
    public int Concurrency { get; init; } = 5;
    /// <summary>Sent first and not counted, so connection setup doesn't skew the numbers.</summary>
    public int WarmUp { get; init; } = 5;
    /// <summary>Seconds per request.</summary>
    public double Timeout { get; init; } = 10;
    /// <summary>p95 above this many milliseconds is flagged.</summary>
    public int Budget { get; init; } = 800;
    public bool StopOnFailures { get; init; } = true;

    /// <summary>More failures than this stops the run, when StopOnFailures is on.</summary>
    public int FailureLimit => Count / 20;

    /// <summary>Clamped to what's sensible, whatever was typed.</summary>
    public BenchmarkConfig Valid() => this with
    {
        Count = Math.Clamp(Count, 1, 5000),
        Concurrency = Math.Clamp(Concurrency, 1, 100),
        WarmUp = Math.Clamp(WarmUp, 0, 100),
        Timeout = Math.Clamp(Timeout, 1, 300),
        Budget = Math.Max(Budget, 1),
    };
}

/// <summary>One measured request.</summary>
/// <param name="Index">1-based, in the order requests were started.</param>
/// <param name="StartedAt">Seconds after the measured part of the run began.</param>
/// <param name="Status">Null when the request never got a response.</param>
public sealed record BenchmarkSample(int Index, double StartedAt, double Ms, int? Status, string? Error = null)
{
    /// <summary>4xx, 5xx and errors are failures: counted, never mixed into latency.</summary>
    public bool Ok => Status is < 400;
}

/// <summary>Percentiles over the successful requests, by nearest rank.</summary>
public sealed class BenchmarkStats
{
    /// <summary>Sorted, fastest first.</summary>
    public IReadOnlyList<double> Latencies { get; }

    public BenchmarkStats(IEnumerable<BenchmarkSample> samples) =>
        Latencies = samples.Where(s => s.Ok).Select(s => s.Ms).Order().ToList();

    public double? Percentile(double p)
    {
        if (Latencies.Count == 0) return null;
        var rank = (int)Math.Ceiling(p * Latencies.Count);
        return Latencies[Math.Clamp(rank, 1, Latencies.Count) - 1];
    }

    public double? Min => Latencies.Count == 0 ? null : Latencies[0];
    public double? Max => Latencies.Count == 0 ? null : Latencies[^1];
    public double? Mean => Latencies.Count == 0 ? null : Latencies.Average();
}

/// <summary>A benchmark in a tab: running, finished or stopped. Changed only on the UI thread.</summary>
public sealed class BenchmarkRun(BenchmarkConfig config, Guid requestId, string name, string? environment)
{
    public BenchmarkConfig Config { get; } = config;
    public Guid RequestId { get; } = requestId;
    public string Name { get; } = name;
    public string? Environment { get; } = environment;
    public DateTime Created { get; } = DateTime.Now;
    /// <summary>When warm-up ended and measuring began; null while warming up.</summary>
    public DateTime? MeasuredFrom { get; set; }
    public List<BenchmarkSample> Samples { get; } = [];
    public DateTime? Finished { get; set; }
    /// <summary>Why it ended early: stopped by hand, or too many failures.</summary>
    public string? StopReason { get; set; }

    public bool IsRunning => Finished == null;
    public int Failures => Samples.Count(s => !s.Ok);
    public BenchmarkStats Stats => new(Samples);

    public double Elapsed => MeasuredFrom is { } start ? ((Finished ?? DateTime.Now) - start).TotalSeconds : 0;

    static string Ms(double? value) => value is { } v ? Math.Round(v).ToString(CultureInfo.InvariantCulture) : "–";

    /// <summary>Tab-separated, so it pastes into a spreadsheet as a table.</summary>
    public string Table
    {
        get
        {
            var s = Stats;
            (string, double?)[] rows = [("min", s.Min), ("p50", s.Percentile(0.5)), ("p90", s.Percentile(0.9)),
                                        ("p95", s.Percentile(0.95)), ("p99", s.Percentile(0.99)), ("max", s.Max), ("avg", s.Mean)];
            return $"{Name} · {Samples.Count} requests · concurrency {Config.Concurrency}\n"
                + string.Join("\t", rows.Select(r => r.Item1)) + "\n"
                + string.Join("\t", rows.Select(r => Ms(r.Item2))) + "\n";
        }
    }

    public string Csv =>
        "request,started_s,latency_ms,status,error\n" + string.Concat(Samples.OrderBy(s => s.Index).Select(s =>
            $"{s.Index},{s.StartedAt.ToString("0.000", CultureInfo.InvariantCulture)},{Ms(s.Ms)},{s.Status?.ToString() ?? ""},\"{(s.Error ?? "").Replace("\"", "\"\"")}\"\n"));
}

/// <summary>A finished run's p95, kept per request for the sidebar badge and "p95 across runs".</summary>
public sealed record BenchmarkRecord
{
    public DateTime Date { get; init; }
    public double P95 { get; init; }
    public int Budget { get; init; }
    public int Count { get; init; }

    public bool WithinBudget => P95 <= Budget;
}
