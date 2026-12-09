using System.Globalization;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.Input;
using Relay.Core;

namespace Relay.App.Views;

// Ported from BenchmarkView.swift.

// MARK: - Run Benchmark sheet

class BenchmarkSheet : SheetWindow
{
    BenchmarkConfig _config = Settings.Shared.Benchmark;
    readonly TabState _tab;
    readonly ContentControl _presets = new();
    readonly ContentControl _concurrency = new();
    readonly TextBox _count;
    readonly TextBlock _estimate = UI.Text("", 11.5, default, "secondary");
    readonly Button _run;

    public BenchmarkSheet(TabState tab) : base("Run Benchmark", 470)
    {
        _tab = tab;
        var env = Ws.ActiveEnvironment?.Name;
        _count = NumberField(_config.Count, v => _config = _config with { Count = v });
        _run = UI.Button("", "primary", Run).With(b => b.MinWidth = 140);

        var checkbox = new CheckBox { Content = "Stop if more than 5% of requests fail", IsChecked = _config.StopOnFailures };
        checkbox.IsCheckedChanged += (_, _) => _config = _config with { StopOnFailures = checkbox.IsChecked == true };

        var trio = new Grid { ColumnDefinitions = new ColumnDefinitions("*,*,*"), ColumnSpacing = 12 };
        trio.Children.Add(Field("Warm-up", "not counted", NumberField(_config.WarmUp, v => _config = _config with { WarmUp = v })));
        trio.Children.Add(Field("Timeout (s)", "per request", NumberField((int)_config.Timeout, v => _config = _config with { Timeout = v })).With(f => Grid.SetColumn(f, 1)));
        trio.Children.Add(Field("p95 budget (ms)", "flag if over", NumberField(_config.Budget, v => _config = _config with { Budget = v })).With(f => Grid.SetColumn(f, 2)));

        var footer = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto") };
        footer.Children.Add(_estimate);
        footer.Children.Add(Buttons(UI.Button("Cancel", "secondary", Close), _run).With(b => Grid.SetColumn(b, 1)));

        Content = UI.Column(18,
            UI.Column(4,
                UI.Text("Run Benchmark", 17, FontWeight.Bold),
                UI.Row(6, UI.MethodBadge(tab.Draft.Method, 11), UI.Text(tab.Draft.Name + (env == null ? "" : $" · {env}"), 12.5, default, "secondary"))),
            Field("Number of requests", null, UI.Row(8, _count.With(c => c.Width = 90), _presets)),
            Field("Run at the same time (concurrency)", null, _concurrency),
            trio,
            checkbox,
            UI.Hairline(),
            footer).With(c => c.Margin = new Thickness(22));

        KeyDown += (_, e) => { if (e.Key == Key.Enter) Run(); };
        Refresh();
    }

    void Refresh()
    {
        var presets = UI.Row(6);
        foreach (var n in new[] { 50, 100, 200, 500 })
            presets.Children.Add(UI.Button($"{n}", _config.Count == n ? "chip selected" : "secondary", () =>
            {
                _config = _config with { Count = n };
                _count.Text = $"{n}";
            }).With(b => b.Height = 30));
        _presets.Content = presets;
        _concurrency.Content = UI.Pills(new[] { 1, 5, 10, 25 }.Select(n => (n, $"{n}")), _config.Concurrency, n =>
        {
            _config = _config with { Concurrency = n };
            Refresh();
        }, height: 28, fontSize: 12.5, stretch: true);
        _run.Content = $"Run {_config.Count} Requests";
        _run.IsEnabled = _config.Count >= 1;
        // From the last single send in this tab, if there was one.
        if (_tab.Response is ResponseState.Done done)
        {
            var seconds = done.Result.Duration * (_config.Count + _config.WarmUp) / Math.Max(_config.Concurrency, 1);
            _estimate.Text = $"About {(seconds < 60 ? $"{Math.Max((int)Math.Round(seconds), 1)} s" : $"{(int)Math.Round(seconds / 60)} min")} at the current latency";
        }
    }

    void Run()
    {
        if (_config.Count < 1) return;
        Close();
        Ws.RunBenchmark(_tab, _config.Valid());
    }

    TextBox NumberField(int value, Action<int> changed)
    {
        var box = new TextBox { Text = $"{value}", Classes = { "code" } };
        box.TextChanged += (_, _) =>
        {
            if (int.TryParse(box.Text, out var v)) changed(v);
            Refresh();
        };
        return box;
    }

    static Control Field(string title, string? note, Control content)
    {
        var column = UI.Column(6, UI.Text(title, 12.5, FontWeight.SemiBold), content);
        if (note != null) column.Children.Add(UI.Text(note, 11, default, "secondary"));
        return column;
    }
}

// MARK: - Benchmark tab

/// <summary>The Benchmark tab: live progress while running, then the results.</summary>
class BenchmarkView : UserControl
{
    static Workspace Ws => Workspace.Shared;

    readonly TabState _tab;
    readonly StackPanel _stack = new() { Spacing = 16, Margin = new Thickness(20) };
    readonly ScrollViewer _scroll = new();
    readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromMilliseconds(250) };
    int _shownSamples = -1;

    public BenchmarkView(TabState tab)
    {
        _tab = tab;
        _scroll.Content = _stack;
        // Samples arrive fast; redraw at most four times a second.
        _timer.Tick += (_, _) => { if (_tab.Benchmark is { } run && run.Samples.Count != _shownSamples) Build(); };
        AttachedToVisualTree += (_, _) => _timer.Start();
        DetachedFromVisualTree += (_, _) => _timer.Stop();
        void OnTheme(object? s, EventArgs e) => Build();
        Application.Current!.ActualThemeVariantChanged += OnTheme;
        DetachedFromVisualTree += (_, _) => Application.Current!.ActualThemeVariantChanged -= OnTheme;
        Build();
    }

    void Build()
    {
        // Rebuilt while running and on theme changes: keep where you'd scrolled to.
        var offset = _scroll.Offset;
        _stack.Children.Clear();
        if (_tab.Benchmark is not { } run)
        {
            Content = UI.EmptyState("chart", "No benchmark yet", "Send this request many times and see p50, p95 and p99.",
                UI.Button("Run Benchmark…", "secondary", () => _ = Ws.Benchmark(_tab)).With(b => b.Height = 28));
            return;
        }
        Content = _scroll;
        _shownSamples = run.Samples.Count;
        if (run.IsRunning) Running(run); else Results(run);
        if (offset != default) Dispatcher.UIThread.Post(() => _scroll.Offset = offset, DispatcherPriority.Loaded);
    }

    void Running(BenchmarkRun run)
    {
        var stats = run.Stats;
        var done = run.Samples.Count;
        var total = run.Config.Count;
        var title = run.MeasuredFrom == null ? $"Warming up · {run.Config.WarmUp} requests not counted" : $"Running · {done} of {total} requests";
        var parts = new List<string>();
        if (run.MeasuredFrom != null)
        {
            parts.Add($"{run.Elapsed.ToString("0.0", CultureInfo.InvariantCulture)} s elapsed");
            if (done > 0) parts.Add($"about {(int)Math.Round(run.Elapsed / done * (total - done))} s left");
        }
        parts.Add($"concurrency {run.Config.Concurrency}");

        var stop = UI.Button(UI.Row(6, new Icon { Kind = "stop", Size = 11, Filled = true, Foreground = Palette.Red }, UI.Text("Stop", 13).With(t => t.Foreground = Palette.Red)),
            "secondary", () => Ws.StopBenchmark(_tab), "Stop and keep the results so far");
        var header = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto") };
        header.Children.Add(UI.Column(4, UI.Text(title, 15, FontWeight.SemiBold), UI.Code(string.Join(" · ", parts), 11.5).With(t => t.Classes.Add("secondary"))));
        header.Children.Add(stop.With(b => Grid.SetColumn(b, 1)));
        _stack.Children.Add(header);

        var bar = new Grid { ColumnDefinitions = new ColumnDefinitions($"{Math.Max(done, 0.001)}*,{Math.Max(total - done, 0.001)}*"), Height = 8 };
        bar.Children.Add(new Border { CornerRadius = new CornerRadius(4), [Grid.ColumnSpanProperty] = 2 }.Bind(Border.BackgroundProperty, "Selected"));
        bar.Children.Add(new Border { CornerRadius = new CornerRadius(4) }.Bind(Border.BackgroundProperty, "Accent"));
        _stack.Children.Add(bar);

        _stack.Children.Add(new UniformGrid
        {
            Columns = 4, ColumnSpacing = 8,
            Children =
            {
                Tile("p50", Ms(stats.Percentile(0.5))),
                Tile("p95", Ms(stats.Percentile(0.95)), highlighted: true),
                Tile("p99", Ms(stats.Percentile(0.99))),
                Tile("errors", $"{run.Failures}", unit: null, valueBrush: run.Failures == 0 ? Palette.Green : Palette.Red),
            },
        });
        _stack.Children.Add(Card("Live latency", "numbers settle as more requests finish", null, new ScatterChart(run, stats.Percentile(0.95))));
        _stack.Children.Add(UI.Text("You can keep working in other tabs while this runs. Stopping keeps the results so far.", 11.5, default, "secondary")
            .With(t => t.TextWrapping = TextWrapping.Wrap));
    }

    void Results(BenchmarkRun run)
    {
        var stats = run.Stats;
        var p95 = stats.Percentile(0.95);
        var ok = run.Samples.Count - run.Failures;

        var details = new List<string> { $"concurrency {run.Config.Concurrency}" };
        if (run.Config.WarmUp > 0) details.Add($"{run.Config.WarmUp} warm-up excluded");
        details.Add($"{run.Elapsed.ToString("0.0", CultureInfo.InvariantCulture)} s");
        if (run.Elapsed > 0) details.Add($"{(run.Samples.Count / run.Elapsed).ToString("0.0", CultureInfo.InvariantCulture)} req/s");
        if (run.Environment != null) details.Add(run.Environment);
        details.Add(run.Created.ToString("t", CultureInfo.CurrentCulture));

        _stack.Children.Add(UI.Column(4,
            UI.Text($"{run.Samples.Count} requests · {run.Name}", 15, FontWeight.SemiBold).With(t => t.TextTrimming = TextTrimming.CharacterEllipsis),
            UI.Code(string.Join(" · ", details), 11.5).With(t => { t.Classes.Add("secondary"); t.TextWrapping = TextWrapping.Wrap; })));

        var export = UI.Button(UI.Row(6, UI.Text("Export", 13), new Icon { Kind = "chevron-down", Size = 9 }), "secondary");
        export.Flyout = new MenuFlyout
        {
            Items =
            {
                new MenuItem { Header = "Every Request as CSV…", Command = new AsyncRelayCommand(() => Dialogs.SaveFile(System.Text.Encoding.UTF8.GetBytes(run.Csv), $"{FileName(run)} benchmark.csv")) },
                new MenuItem { Header = "Summary as Text…", Command = new AsyncRelayCommand(() => Dialogs.SaveFile(System.Text.Encoding.UTF8.GetBytes(run.Table), $"{FileName(run)} benchmark.txt")) },
            },
        };
        _stack.Children.Add(UI.Row(8,
            UI.Button(UI.Row(6, new Icon { Kind = "rerun", Size = 13 }, UI.Text("Re-run", 13)), "secondary", () => _ = Ws.Benchmark(_tab), "Change the options and run again"),
            UI.Button("Copy as Table", "secondary", () => _ = Ws.Copy(run.Table, "benchmark table"), "Tab-separated, so it pastes into a spreadsheet"),
            export));

        var chips = new WrapPanel { ItemSpacing = 8, LineSpacing = 8 };
        if (run.StopReason != null) chips.Children.Add(Chip($"{run.StopReason} after {run.Samples.Count} of {run.Config.Count}", Palette.Amber));
        if (run.Failures == 0)
            chips.Children.Add(Chip($"✓ {ok} / {run.Samples.Count} succeeded", Palette.Green));
        else
            chips.Children.Add(Chip($"{run.Failures} failed · {ok} succeeded", Palette.Red)
                .With(c => ToolTip.SetTip(c, run.Samples.FirstOrDefault(s => !s.Ok) is { } f ? f.Error ?? $"HTTP {f.Status}" : null)));
        if (p95 is { } p)
        {
            var within = p <= run.Config.Budget;
            chips.Children.Add(Chip($"p95 {Ms(p)} ms — {(within ? "within" : "over")} {run.Config.Budget} ms budget", within ? Palette.Green : Palette.Amber));
        }
        if (stats.Mean is { } mean) chips.Children.Add(Chip($"avg {Ms(mean)} ms", null));
        _stack.Children.Add(chips);

        if (stats.Latencies.Count == 0)
        {
            _stack.Children.Add(UI.EmptyState("warning", "No successful requests",
                run.Samples.FirstOrDefault()?.Error ?? "Every request failed, so there's no latency to show."));
            return;
        }

        // One row of six across the pane; two rows of three when it's narrow.
        var tiles = new UniformGrid { Columns = 6, ColumnSpacing = 8, RowSpacing = 8 };
        foreach (var (label, value) in new[] { ("min", stats.Min), ("p50", stats.Percentile(0.5)), ("p90", stats.Percentile(0.9)),
                                               ("p95", p95), ("p99", stats.Percentile(0.99)), ("max", stats.Max) })
            tiles.Children.Add(Tile(label, Ms(value), highlighted: label == "p95"));
        tiles.SizeChanged += (_, e) => tiles.Columns = e.NewSize.Width >= 640 ? 6 : 3;
        _stack.Children.Add(tiles);

        var legend = new WrapPanel { ItemSpacing = 12, LineSpacing = 6 };
        legend.Children.Add(Swatch(UI.Res("Accent"), "under p95"));
        legend.Children.Add(Swatch(Palette.Amber, "slowest 5%"));
        legend.Children.Add(Key("p50", stats.Percentile(0.5), Palette.Secondary));
        legend.Children.Add(Key("p95", p95, Palette.Amber));
        legend.Children.Add(Key("p99", stats.Percentile(0.99), Palette.Red));
        _stack.Children.Add(Card("Latency distribution", null, legend, new Histogram(stats)));
        _stack.Children.Add(Card("Every request, in order", "spikes above the dashed p95 line are highlighted", null, new ScatterChart(run, p95)));

        var bottom = new Grid { ColumnDefinitions = new ColumnDefinitions("*,*"), ColumnSpacing = 16 };
        bottom.Children.Add(Slowest(run));
        bottom.Children.Add(History(Ws.BenchmarkHistory.GetValueOrDefault(run.RequestId.ToString()) ?? []).With(c => Grid.SetColumn(c, 1)));
        _stack.Children.Add(bottom);
    }

    string FileName(BenchmarkRun run) => Format.ResponseFileName(run.Name, _tab.Draft.Url).Replace('/', '-');

    // MARK: Pieces

    internal static string Ms(double? value) => value is { } v ? Math.Round(v).ToString(CultureInfo.InvariantCulture) : "–";

    static Border Tile(string label, string value, string? unit = "ms", bool highlighted = false, IBrush? valueBrush = null)
    {
        var number = UI.Row(3, UI.Code(value, 19, FontWeight.Bold).With(t => { if (valueBrush != null) t.Foreground = valueBrush; }));
        if (unit != null) number.Children.Add(UI.Code(unit, 11).With(t => { t.Classes.Add("secondary"); t.VerticalAlignment = VerticalAlignment.Bottom; t.Margin = new Thickness(0, 0, 0, 2); }));
        var border = new Border
        {
            CornerRadius = new CornerRadius(10),
            BorderThickness = new Thickness(1),
            Padding = new Thickness(14, 12),
            Child = UI.Column(6, UI.Code(label, 11.5, FontWeight.Bold).With(t => t.Foreground = highlighted ? UI.Res("Accent") : UI.Res("TextSecondary")), number),
        };
        border.Bind(Border.BackgroundProperty, highlighted ? "AccentSoft" : "Chrome").Bind(Border.BorderBrushProperty, highlighted ? "Accent" : "Line");
        return border;
    }

    static Border Chip(string text, IBrush? brush)
    {
        var t = brush == null ? UI.Code(text, 11.5) : UI.Text(text, 11.5, FontWeight.SemiBold);
        if (brush != null) t.Foreground = brush;
        var chip = new Border { CornerRadius = new CornerRadius(999), Padding = new Thickness(10, 5), Child = t };
        if (brush != null) chip.Background = Palette.Tint(brush, 0.14); else chip.Bind(Border.BackgroundProperty, "Selected");
        return chip;
    }

    static Control Swatch(IBrush brush, string label) =>
        UI.Row(5, new Border { Width = 9, Height = 9, CornerRadius = new CornerRadius(2), Background = brush }, UI.Text(label, 11.5, default, "secondary"));

    static Control Key(string label, double? value, IBrush brush) =>
        UI.Row(4, new Border { Width = 1, Height = 10, Background = brush }, UI.Code($"{label} {Ms(value)}", 11).With(t => t.Foreground = brush));

    static Border Card(string title, string? note, Control? legend, Control content)
    {
        var head = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto") };
        head.Children.Add(UI.Text(title, 13, FontWeight.SemiBold));
        if (note != null) head.Children.Add(UI.Text(note, 11.5, default, "secondary").With(t => Grid.SetColumn(t, 1)));
        var column = UI.Column(12, head);
        if (legend != null) column.Children.Add(legend);
        column.Children.Add(content);
        return Panel(column);
    }

    static Border Panel(Control child) => new Border
    {
        CornerRadius = new CornerRadius(12),
        BorderThickness = new Thickness(1),
        Padding = new Thickness(16),
        Child = child,
    }.Bind(Border.BackgroundProperty, "Chrome").Bind(Border.BorderBrushProperty, "Line");

    static Border Slowest(BenchmarkRun run)
    {
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,Auto,Auto,Auto"), ColumnSpacing = 14, RowSpacing = 7 };
        void Cell(int row, int col, string text, IBrush? brush = null)
        {
            var t = UI.Code(text, 11.5);
            if (brush != null) t.Foreground = brush; else if (row == 0) t.Classes.Add("secondary");
            Grid.SetRow(t, row);
            Grid.SetColumn(t, col);
            grid.Children.Add(t);
        }
        var slowest = run.Samples.Where(s => s.Ok).OrderByDescending(s => s.Ms).Take(5).ToList();
        grid.RowDefinitions = new RowDefinitions(string.Join(",", Enumerable.Repeat("Auto", slowest.Count + 1)));
        string[] heads = ["#", "Latency", "Started", "Status"];
        for (var c = 0; c < heads.Length; c++) Cell(0, c, heads[c]);
        for (var i = 0; i < slowest.Count; i++)
        {
            var s = slowest[i];
            Cell(i + 1, 0, $"#{s.Index}", UI.Res("Text"));
            Cell(i + 1, 1, $"{Ms(s.Ms)} ms", Palette.Amber);
            Cell(i + 1, 2, $"+{s.StartedAt.ToString("0.0", CultureInfo.InvariantCulture)} s", UI.Res("TextSecondary"));
            Cell(i + 1, 3, s.Status?.ToString() ?? "–", Palette.Status(s.Status ?? 0));
        }
        return Panel(UI.Column(10, UI.Text("Slowest requests", 13, FontWeight.SemiBold), grid));
    }

    static Border History(List<BenchmarkRecord> records)
    {
        var budget = (double)(records.FirstOrDefault()?.Budget ?? 800);
        var scale = Math.Max(budget * 1.25, records.Count == 0 ? 0 : records.Max(r => r.P95));
        var column = UI.Column(10, UI.Text("p95 across runs", 13, FontWeight.SemiBold));
        foreach (var r in records.Take(5))
        {
            var brush = r.WithinBudget ? Palette.Green : Palette.Amber;
            var share = Math.Min(r.P95 / scale, 1);
            var bar = new Grid { ColumnDefinitions = new ColumnDefinitions($"{Math.Max(share, 0.001)}*,{Math.Max(1 - share, 0.001)}*"), Height = 8, VerticalAlignment = VerticalAlignment.Center };
            bar.Children.Add(new Border { CornerRadius = new CornerRadius(4), [Grid.ColumnSpanProperty] = 2 }.Bind(Border.BackgroundProperty, "Selected"));
            bar.Children.Add(new Border { CornerRadius = new CornerRadius(4), Background = brush });
            var row = new Grid { ColumnDefinitions = new ColumnDefinitions("110,*,64"), ColumnSpacing = 10 };
            row.Children.Add(UI.Text(Ago(r.Date), 11.5).With(t => t.TextTrimming = TextTrimming.CharacterEllipsis));
            row.Children.Add(bar.With(b => Grid.SetColumn(b, 1)));
            row.Children.Add(UI.Code($"{Ms(r.P95)} ms", 11.5).With(t => { t.Foreground = brush; t.HorizontalAlignment = HorizontalAlignment.Right; Grid.SetColumn(t, 2); }));
            column.Children.Add(row);
        }
        column.Children.Add(UI.Text($"Bar = p95 against the {budget} ms budget", 11, default, "secondary"));
        return Panel(column);
    }

    static string Ago(DateTime date)
    {
        date = date.ToLocalTime();  // stored dates load back as UTC
        var span = DateTime.Now - date;
        return span.TotalSeconds < 60 ? "just now"
            : span.TotalMinutes < 60 ? $"{(int)span.TotalMinutes} min ago"
            : span.TotalHours < 24 ? $"{(int)span.TotalHours} h ago"
            : date.ToString("d MMM, HH:mm", CultureInfo.CurrentCulture);
    }
}

// MARK: - Charts

/// <summary>Shared drawing for the two charts: a plot area with value labels on the right.</summary>
abstract class Chart : Control
{
    protected const double RightGutter = 40, BottomGutter = 20, TopGutter = 6;

    protected static FormattedText Label(string text, IBrush brush, double size = 10.5) =>
        new(text, CultureInfo.CurrentCulture, FlowDirection.LeftToRight,
            new Typeface(Application.Current!.FindResource("CodeFont") as FontFamily ?? FontFamily.Default), size, brush);

    /// <summary>A round step (1, 2 or 5 × a power of ten) for about four ticks across a range.</summary>
    protected static double Step(double range)
    {
        var raw = Math.Max(range, 1e-6) / 4;
        var power = Math.Pow(10, Math.Floor(Math.Log10(raw)));
        return new[] { 1, 2, 5, 10 }.Select(m => m * power).First(s => s >= raw);
    }

    protected static readonly IDashStyle Dashed = new DashStyle([4, 3], 0);
}

/// <summary>Every request in order: latency against request number, with the p95 line.</summary>
sealed class ScatterChart(BenchmarkRun run, double? p95) : Chart
{
    protected override Size MeasureOverride(Size availableSize) => new(0, 170);

    public override void Render(DrawingContext ctx)
    {
        var w = Bounds.Width - RightGutter;
        var h = Bounds.Height - BottomGutter - TopGutter;
        if (w <= 0) return;
        var samples = run.Samples;
        var top = samples.Count == 0 ? 100 : samples.Max(s => s.Ms) * 1.1;
        var step = Step(top);
        top = Math.Ceiling(top / step) * step;
        var count = Math.Max(run.Config.Count, 2);
        double X(double index) => (index - 1) / (count - 1) * w;
        double Y(double ms) => TopGutter + h - ms / top * h;

        var grid = new Pen(UI.Res("Line"), 1);
        var secondary = UI.Res("TextSecondary");
        for (var v = 0.0; v <= top + 1e-6; v += step)
        {
            ctx.DrawLine(grid, new Point(0, Y(v)), new Point(w, Y(v)));
            ctx.DrawText(Label(BenchmarkView.Ms(v), secondary), new Point(w + 8, Y(v) - 7));
        }
        var xStep = Math.Max(Step(count), 1);
        for (var i = xStep; i < count; i += xStep)
            ctx.DrawText(Label($"#{i}", secondary), new Point(X(i) - 10, TopGutter + h + 4));

        var accent = Palette.Tint(UI.Res("Accent"), 0.85);
        foreach (var s in samples)
        {
            var point = new Point(X(s.Index), Y(Math.Min(s.Ms, top)));
            if (s.Ok)
                ctx.DrawEllipse(p95 is { } limit && s.Ms > limit ? Palette.Amber : accent, null, point, 2.5, 2.5);
            else
            {
                var red = new Pen(Palette.Red, 1.6);
                ctx.DrawLine(red, point + new Point(-3, -3), point + new Point(3, 3));
                ctx.DrawLine(red, point + new Point(-3, 3), point + new Point(3, -3));
            }
        }
        if (p95 is { } p)
        {
            ctx.DrawLine(new Pen(Palette.Amber, 1, Dashed), new Point(0, Y(p)), new Point(w, Y(p)));
            var label = Label($"p95 {BenchmarkView.Ms(p)}", Palette.Amber);
            ctx.DrawText(label, new Point(w - label.Width - 4, Y(p) - 16));
        }
    }
}

/// <summary>How latencies spread: about 20 equal-width bins, the slowest 5% in amber.</summary>
sealed class Histogram(BenchmarkStats stats) : Chart
{
    protected override Size MeasureOverride(Size availableSize) => new(0, 180);

    public override void Render(DrawingContext ctx)
    {
        var w = Bounds.Width - RightGutter;
        var h = Bounds.Height - BottomGutter - TopGutter;
        if (w <= 0 || stats.Min is not { } lo || stats.Max is not { } max) return;
        var hi = Math.Max(max, lo + 1);
        const int bins = 20;
        var width = (hi - lo) / bins;
        var counts = new int[bins];
        foreach (var ms in stats.Latencies) counts[Math.Min((int)((ms - lo) / width), bins - 1)]++;
        var tallest = Math.Max(counts.Max(), 1);
        var right = hi + (hi - lo) * 0.06;  // room so the last label isn't clipped
        double X(double ms) => (ms - lo) / (right - lo) * w;
        var bottom = TopGutter + h;

        var grid = new Pen(UI.Res("Line"), 1);
        for (var i = 0; i <= 4; i++) ctx.DrawLine(grid, new Point(0, TopGutter + h * i / 4), new Point(w, TopGutter + h * i / 4));
        var secondary = UI.Res("TextSecondary");
        var step = Step(hi - lo);
        for (var v = Math.Ceiling(lo / step) * step; v <= right; v += step)
        {
            var label = Label($"{BenchmarkView.Ms(v)} ms", secondary);
            ctx.DrawText(label, new Point(Math.Min(X(v) - label.Width / 2, w - label.Width), bottom + 4));
        }

        var p95 = stats.Percentile(0.95) ?? hi;
        var accent = UI.Res("Accent");
        for (var i = 0; i < bins; i++)
        {
            if (counts[i] == 0) continue;
            var from = lo + i * width;
            var barHeight = Math.Max(counts[i] / (double)tallest * h, 2);
            var rect = new Rect(X(from) + 0.5, bottom - barHeight, Math.Max(X(from + width) - X(from) - 1, 1), barHeight);
            ctx.DrawRectangle(from + width > p95 + 0.5 ? Palette.Amber : accent, null, rect, 2, 2);
        }
        foreach (var (p, brush) in new[] { (0.5, Palette.Secondary), (0.95, Palette.Amber), (0.99, Palette.Red) })
            if (stats.Percentile(p) is { } v)
                ctx.DrawLine(new Pen(brush, 1, Dashed), new Point(X(v), TopGutter), new Point(X(v), bottom));
    }
}
