namespace Relay.Core.Tests;

public class BenchmarkTests
{
    static BenchmarkSample Sample(int i, double ms, int? status = 200) => new(i, 0, ms, status);

    [Fact]
    public void NearestRankPercentiles()
    {
        var stats = new BenchmarkStats(Enumerable.Range(1, 100).Select(i => Sample(i, i)).Reverse());
        Assert.Equal(50, stats.Percentile(0.5));
        Assert.Equal(95, stats.Percentile(0.95));
        Assert.Equal(99, stats.Percentile(0.99));
        Assert.Equal(1, stats.Min);
        Assert.Equal(100, stats.Max);
        Assert.Equal(50.5, stats.Mean);
        Assert.Equal(7, new BenchmarkStats([Sample(1, 7)]).Percentile(0.95));
        Assert.Null(new BenchmarkStats([]).Percentile(0.5));
    }

    [Fact]
    public void FailuresAreKeptOutOfLatency()
    {
        BenchmarkSample[] samples = [Sample(1, 10), Sample(2, 20), Sample(3, 9000, 500), Sample(4, 5, null)];
        Assert.Equal([10.0, 20.0], new BenchmarkStats(samples).Latencies);
        var run = new BenchmarkRun(new BenchmarkConfig(), Guid.NewGuid(), "x", null);
        run.Samples.AddRange(samples);
        Assert.Equal(2, run.Failures);
        Assert.Equal(10, new BenchmarkConfig().FailureLimit);  // 5% of 200
        Assert.StartsWith("request,started_s,latency_ms,status,error\n1,0.000,10,200,\"\"\n", run.Csv);
    }

    [Fact]
    public void ValidClampsTypedValues()
    {
        var c = new BenchmarkConfig { Count = 0, Concurrency = 0, WarmUp = -1, Timeout = 0, Budget = 0 }.Valid();
        Assert.Equal((1, 1, 0, 1.0, 1), (c.Count, c.Concurrency, c.WarmUp, c.Timeout, c.Budget));
    }
}
