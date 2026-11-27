using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Interactivity;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Immutable;
using Avalonia.Rendering;
using Avalonia.Styling;
using Avalonia.Threading;
using BackdropEffectMemory.Repro.Controls;
using BackdropEffectMemory.Repro.Diagnostics;
using TKCode.Arc;

namespace BackdropEffectMemory.Repro;

public partial class MainWindow : Window
{
    private const string MetricsDisabledHint =
        "HUD metrics OFF by default (zero-interference baseline; inspect via Task Manager or run benchmark script)";

    private static readonly VolatileBackdropEffectCache s_volatileCache = new();
    private static readonly ImmutableBlurEffect s_rawNativeBlur = new(22);

    private readonly ReproLaunchOptions _options;
    private readonly DispatcherTimer _hudTimer;
    private readonly CancellationTokenSource _sampleCts = new();

    private WindowsProcessMetrics? _hudMetrics;
    private bool _metricsEnabled;
    private bool _isSamplingHud;
    private Border? _rawNativeBorder;
    private Visual _activeBackdropVisual;

    public MainWindow() : this(new ReproLaunchOptions(ReproMode.RawNative, BackdropKind.Lottie, true, false, true, null, null, null, 10, 0, null))
    {
    }

    public MainWindow(ReproLaunchOptions options)
    {
        _options = options;
        InitializeComponent();

        if (options.WindowX.HasValue && options.WindowY.HasValue)
        {
            WindowStartupLocation = WindowStartupLocation.Manual;
            Position = new PixelPoint(options.WindowX.Value, options.WindowY.Value);
        }
        else
        {
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
        }

        _activeBackdropVisual = ConfigureBackdrop();
        IsLiveCheckBox.IsChecked = options.IsLive;
        OpacityMaskCheckBox.IsChecked = options.UseOpacityMask;
        ApplyOpacityMask(options.UseOpacityMask);
        ConfigureBlurTarget();
        WireControls();

        _hudTimer = new DispatcherTimer
        {
            Interval = TimeSpan.FromSeconds(1)
        };
        _hudTimer.Tick += OnHudTimerTick;

        Opened += OnWindowOpened;
        Closed += OnWindowClosed;
    }

    private Visual ConfigureBackdrop()
    {
        if (_options.Backdrop == BackdropKind.Avalonia)
        {
            LottieBackdrop.IsVisible = false;
            LottieBackdrop.Path = null;
            PureAvaloniaBackdrop.IsVisible = true;
            StageSubtitle.Text = "Backdrop: Pure Avalonia 60fps Animated Gradients (Zero Skottie)";
            return PureAvaloniaBackdrop;
        }

        LottieBackdrop.IsVisible = true;
        PureAvaloniaBackdrop.IsVisible = false;
        StageSubtitle.Text = "Backdrop: SkiaSharp.Skottie Lottie (560x560, 60fps)";
        return LottieBackdrop;
    }

    private void ConfigureBlurTarget()
    {
        var pid = Environment.ProcessId;
        PidText.Text = $"PID: {pid}";

        switch (_options.Mode)
        {
            case ReproMode.RawNone:
                Title = $"[CONTROL: NO BLUR] Avalonia BackdropEffect Repro (PID {pid})";
                ModeBadgeText.Text = "CONTROL";
                ModeBadgeBorder.Background = new SolidColorBrush(Color.Parse("#475569"));
                ModeDetailText.Text = "Animated Backdrop Only (No BackdropEffect, No TKCode.Arc)";
                StageHeadline.Text = "Control Baseline (No Blur)";
                GlassHostPanel.Children.Clear();
                GlassHostPanel.Children.Add(new Border
                {
                    Width = 238,
                    Height = 34,
                    CornerRadius = new CornerRadius(17),
                    Background = new SolidColorBrush(Color.FromArgb(40, 255, 255, 255)),
                    BorderBrush = new SolidColorBrush(Color.FromArgb(90, 255, 255, 255)),
                    BorderThickness = new Thickness(1),
                    Child = new TextBlock
                    {
                        Text = "Control Border (No BackdropEffect)",
                        FontSize = 12,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    }
                });
                break;

            case ReproMode.RawNative:
                var cacheLabel = _options.IsLive ? "VolatileBackdropEffectCache" : "Default Retained Cache";
                Title = $"[RAW AVALONIA: {(_options.IsLive ? "VOLATILE" : "RETAINED")}] Repro (PID {pid})";
                ModeBadgeText.Text = "RAW AVALONIA";
                ModeBadgeBorder.Background = new SolidColorBrush(Color.Parse("#059669"));
                ModeDetailText.Text = $"Pure Avalonia <Border BackdropEffect=\"blur(22)\" /> ({cacheLabel})";
                StageHeadline.Text = "Raw Avalonia BackdropEffect";

                GlassHostPanel.Children.Clear();
                _rawNativeBorder = new Border
                {
                    Width = 238,
                    Height = 34,
                    CornerRadius = new CornerRadius(17),
                    Background = new SolidColorBrush(Color.FromArgb(40, 255, 255, 255)),
                    BorderBrush = new SolidColorBrush(Color.FromArgb(90, 255, 255, 255)),
                    BorderThickness = new Thickness(1),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    BackdropEffect = s_rawNativeBlur,
                    BackdropEffectCache = _options.IsLive ? s_volatileCache : null,
                    Child = new TextBlock
                    {
                        Text = "Raw Border BackdropEffect blur(22)",
                        FontSize = 12,
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    }
                };
                GlassHostPanel.Children.Add(_rawNativeBorder);
                break;

            case ReproMode.ArcNative:
                Title = $"[ARC NATIVE] Avalonia BackdropEffect Repro (PID {pid})";
                ModeBadgeText.Text = "ARC NATIVE";
                ModeBadgeBorder.Background = new SolidColorBrush(Color.Parse("#7C3AED"));
                ModeDetailText.Text = $"TKCode.Arc GlassSegmented + GlassBackdrop.Mode=Native (IsLive={_options.IsLive})";
                StageHeadline.Text = "TKCode.Arc: Native";

                GlassBackdrop.SetMode(ArcGlassSegmented, GlassBackdropMode.Native);
                GlassBackdrop.SetSource(ArcGlassSegmented, null);
                GlassBackdrop.SetIsLive(ArcGlassSegmented, _options.IsLive);
                break;

            case ReproMode.ArcBrush:
                Title = $"[ARC BRUSH] Avalonia BackdropEffect Repro (PID {pid})";
                ModeBadgeText.Text = "ARC BRUSH";
                ModeBadgeBorder.Background = new SolidColorBrush(Color.Parse("#0284C7"));
                ModeDetailText.Text = $"TKCode.Arc GlassSegmented + GlassBackdrop.Mode=Brush (IsLive={_options.IsLive})";
                StageHeadline.Text = "TKCode.Arc: Brush";

                GlassBackdrop.SetMode(ArcGlassSegmented, GlassBackdropMode.Brush);
                GlassBackdrop.SetSource(ArcGlassSegmented, _activeBackdropVisual);
                GlassBackdrop.SetIsLive(ArcGlassSegmented, _options.IsLive);
                break;
        }

        TelemetryText.Text = MetricsDisabledHint;
    }

    private void WireControls()
    {
        ShowMetricsCheckBox.IsCheckedChanged += (_, _) =>
        {
            SetMetricsEnabled(ShowMetricsCheckBox.IsChecked == true);
        };

        IsLiveCheckBox.IsCheckedChanged += (_, _) =>
        {
            var isLive = IsLiveCheckBox.IsChecked == true;
            if (_rawNativeBorder is not null)
            {
                _rawNativeBorder.BackdropEffectCache = isLive ? s_volatileCache : null;
            }
            else if (_options.Mode is ReproMode.ArcBrush or ReproMode.ArcNative)
            {
                GlassBackdrop.SetIsLive(ArcGlassSegmented, isLive);
            }
        };

        OpacityMaskCheckBox.IsCheckedChanged += (_, _) =>
        {
            ApplyOpacityMask(OpacityMaskCheckBox.IsChecked == true);
        };

        FpsOverlayCheckBox.IsCheckedChanged += (_, _) => UpdateDebugOverlays();
        DirtyRectsCheckBox.IsCheckedChanged += (_, _) => UpdateDebugOverlays();
        ToggleThemeButton.Click += OnToggleThemeClick;
    }

    private void ApplyOpacityMask(bool enabled)
    {
        IBrush? mask = null;
        if (enabled &&
            this.TryFindResource("ReproLottieOpacityMask", ActualThemeVariant, out var maskObj) &&
            maskObj is IBrush resolved)
        {
            mask = resolved;
        }

        LottieBackdrop.OpacityMask = mask;
        PureAvaloniaBackdrop.OpacityMask = mask;
    }

    private void OnWindowOpened(object? sender, EventArgs e)
    {
        if (_options.SampleSeconds > 0)
        {
            Topmost = true;
            var dpiScale = RenderScaling;
            _ = Task.Run(() => RunBackgroundSamplingAsync(dpiScale, _sampleCts.Token));
        }
    }

    private async Task RunBackgroundSamplingAsync(double dpiScale, CancellationToken ct)
    {
        try
        {
            using var sampler = new WindowsProcessMetrics();

            if (_options.WarmupSeconds > 0)
            {
                await Task.Delay(TimeSpan.FromSeconds(_options.WarmupSeconds), ct);
            }

            // Prime CPU & PDH delta right after warmup
            _ = sampler.Capture();
            var gen0Start = GC.CollectionCount(0);
            var gen1Start = GC.CollectionCount(1);
            var gen2Start = GC.CollectionCount(2);

            var rows = new List<(int Sec, ProcessMetricsSnapshot Snap, double? SkiaUsedMb, double? SkiaLimitMb, int? SkiaCount)>(_options.SampleSeconds);
            for (var sec = 1; sec <= _options.SampleSeconds; sec++)
            {
                await Task.Delay(TimeSpan.FromSeconds(1), ct);
                ct.ThrowIfCancellationRequested();
                double? skiaUsed = null;
                double? skiaLimit = null;
                int? skiaCount = null;
                if (SkiaLottieView.TryGetLatestSkiaCacheSnapshot(out var usedMb, out var limitMb, out var count))
                {
                    skiaUsed = usedMb;
                    skiaLimit = limitMb;
                    skiaCount = count;
                }
                rows.Add((sec, sampler.Capture(), skiaUsed, skiaLimit, skiaCount));
            }

            var gen0Delta = GC.CollectionCount(0) - gen0Start;
            var gen1Delta = GC.CollectionCount(1) - gen1Start;
            var gen2Delta = GC.CollectionCount(2) - gen2Start;

            if (!string.IsNullOrWhiteSpace(_options.OutputCsvPath) && rows.Count > 0)
            {
                var skiaLimitSetting = _options.SkiaCacheMb.HasValue ? $"{_options.SkiaCacheMb.Value}MB" : "default";
                var sb = new StringBuilder();
                sb.AppendLine(string.Create(
                    CultureInfo.InvariantCulture,
                    $"# mode={_options.Mode},backdrop={_options.Backdrop},mask={_options.UseOpacityMask},isLive={_options.IsLive},skiaCache={skiaLimitSetting},theme={(_options.IsDarkTheme ? "dark" : "light")},dpiScale={dpiScale:0.##},warmup={_options.WarmupSeconds}s,duration={_options.SampleSeconds}s,gen0={gen0Delta},gen1={gen1Delta},gen2={gen2Delta}"));
                sb.AppendLine("Second,GcManagedMB,WorkingSetMB,PrivateCommitMB,GpuSharedMB,GpuDedicatedMB,Gpu3DPercent,CpuPercent,SkiaCacheUsedMB,SkiaCacheLimitMB,SkiaCacheCount");

                foreach (var (sec, s, skiaUsed, skiaLimit, skiaCount) in rows)
                {
                    var gpuShared = s.GpuSharedMb.HasValue ? s.GpuSharedMb.Value.ToString("0.00", CultureInfo.InvariantCulture) : "";
                    var gpuDed = s.GpuDedicatedMb.HasValue ? s.GpuDedicatedMb.Value.ToString("0.00", CultureInfo.InvariantCulture) : "";
                    var gpu3d = s.Gpu3DPercent.HasValue ? s.Gpu3DPercent.Value.ToString("0.00", CultureInfo.InvariantCulture) : "";
                    var skUsedStr = skiaUsed.HasValue ? skiaUsed.Value.ToString("0.00", CultureInfo.InvariantCulture) : "";
                    var skLimStr = skiaLimit.HasValue ? skiaLimit.Value.ToString("0.00", CultureInfo.InvariantCulture) : "";
                    var skCntStr = skiaCount.HasValue ? skiaCount.Value.ToString(CultureInfo.InvariantCulture) : "";
                    sb.AppendLine(string.Create(
                        CultureInfo.InvariantCulture,
                        $"{sec},{s.GcManagedMb:0.00},{s.WorkingSetMb:0.00},{s.PrivateCommitMb:0.00},{gpuShared},{gpuDed},{gpu3d},{s.CpuPercent:0.00},{skUsedStr},{skLimStr},{skCntStr}"));
                }

                var dir = Path.GetDirectoryName(_options.OutputCsvPath);
                if (!string.IsNullOrEmpty(dir))
                {
                    Directory.CreateDirectory(dir);
                }

                await File.WriteAllTextAsync(_options.OutputCsvPath, sb.ToString(), ct);
            }

            await Dispatcher.UIThread.InvokeAsync(Close);
        }
        catch (OperationCanceledException)
        {
            // Closed manually before sampling completed.
        }
    }

    private void SetMetricsEnabled(bool enabled)
    {
        if (_metricsEnabled == enabled)
        {
            return;
        }

        _metricsEnabled = enabled;
        if (enabled)
        {
            _hudMetrics = new WindowsProcessMetrics();
            TelemetryText.Text = "Sampling OS memory & GPU PDH counters...";
            _hudTimer.Start();
        }
        else
        {
            _hudTimer.Stop();
            _hudMetrics?.Dispose();
            _hudMetrics = null;
            TelemetryText.Text = MetricsDisabledHint;
        }
    }

    private void OnHudTimerTick(object? sender, EventArgs e)
    {
        if (!_metricsEnabled || _isSamplingHud || _hudMetrics is null)
        {
            return;
        }

        var metrics = _hudMetrics;
        _isSamplingHud = true;
        _ = Task.Run(metrics.Capture).ContinueWith(t =>
        {
            _isSamplingHud = false;
            if (!_metricsEnabled || t.IsFaulted)
            {
                return;
            }

            var s = t.Result;
            var gpu3d = s.Gpu3DPercent.HasValue ? $"{s.Gpu3DPercent.Value:0.0}%" : "--";
            var gpuShared = s.GpuSharedMb.HasValue ? $"{s.GpuSharedMb.Value:0.0} MB" : "--";
            TelemetryText.Text =
                $"GPU 3D: {gpu3d} | GPU Shared: {gpuShared} | CPU: {s.CpuPercent:0.0}% | GC: {s.GcManagedMb:0.0} MB | Private: {s.PrivateCommitMb:0.0} MB | WS: {s.WorkingSetMb:0.0} MB";
        }, TaskScheduler.FromCurrentSynchronizationContext());
    }

    private void OnToggleThemeClick(object? sender, RoutedEventArgs e)
    {
        if (Application.Current is null)
        {
            return;
        }

        var nextIsDark = ActualThemeVariant != ThemeVariant.Dark;
        Application.Current.RequestedThemeVariant = nextIsDark ? ThemeVariant.Dark : ThemeVariant.Light;
    }

    private void UpdateDebugOverlays()
    {
        var overlays = RendererDebugOverlays.None;
        if (FpsOverlayCheckBox.IsChecked == true)
        {
            overlays |= RendererDebugOverlays.Fps;
        }

        if (DirtyRectsCheckBox.IsChecked == true)
        {
            overlays |= RendererDebugOverlays.DirtyRects;
        }

        RendererDiagnostics.DebugOverlays = overlays;
    }

    private void OnWindowClosed(object? sender, EventArgs e)
    {
        _sampleCts.Cancel();
        _sampleCts.Dispose();
        SetMetricsEnabled(false);
    }
}
