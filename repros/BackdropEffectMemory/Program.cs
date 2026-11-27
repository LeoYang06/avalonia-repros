using System;
using Avalonia;
using Avalonia.Media;
using TKCode.Arc;
using TKCode.Arc.Fonts;
using TKCode.Arc.Themes.Corners;

namespace BackdropEffectMemory.Repro;

public enum ReproMode
{
    RawNone,
    RawNative,
    ArcBrush,
    ArcNative
}

public enum BackdropKind
{
    Lottie,
    Avalonia
}

public sealed record ReproLaunchOptions(
    ReproMode Mode,
    BackdropKind Backdrop,
    bool IsDarkTheme,
    bool IsLive,
    bool UseOpacityMask,
    int? SkiaCacheMb,
    int? WindowX,
    int? WindowY,
    int WarmupSeconds,
    int SampleSeconds,
    string? OutputCsvPath);

internal static class Program
{
    public static ReproLaunchOptions LaunchOptions { get; private set; } =
        new(ReproMode.RawNative, BackdropKind.Lottie, true, false, true, null, null, null, 10, 0, null);

    [STAThread]
    public static void Main(string[] args)
    {
        LaunchOptions = ParseArgs(args);
        BuildAvaloniaApp().StartWithClassicDesktopLifetime(args);
    }

    public static AppBuilder BuildAvaloniaApp()
    {
        var builder = AppBuilder.Configure<App>()
            .UsePlatformDetect()
            .WithInterFont()
            .WithArcFonts()
            .UseArc(arc => arc
                .UseArcControls()
                .UseArcCorners()
                .UseArcSpecial()
                .WithTheme(t => t.Accent(Color.Parse("#1B1FEB"))))
            .LogToTrace();

        if (LaunchOptions.SkiaCacheMb is { } cacheMb && cacheMb > 0)
        {
            builder = builder.With(new SkiaOptions
            {
                MaxGpuResourceSizeBytes = (long)cacheMb * 1024L * 1024L
            });
        }

        return builder;
    }

    private static ReproLaunchOptions ParseArgs(string[] args)
    {
        var mode = ReproMode.RawNative;
        var backdrop = BackdropKind.Lottie;
        var isDark = true;
        var isLive = false;
        var useOpacityMask = true;
        int? skiaCacheMb = null;
        int? x = null;
        int? y = null;
        var warmupSeconds = 10;
        var sampleSeconds = 0;
        string? outputCsvPath = null;

        for (var i = 0; i < args.Length; i++)
        {
            var arg = args[i];
            if (arg.Equals("--mode", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
            {
                var value = args[++i].ToLowerInvariant();
                mode = value switch
                {
                    "raw-none" or "none" => ReproMode.RawNone,
                    "raw-native" or "rawnative" => ReproMode.RawNative,
                    "arc-brush" or "brush" => ReproMode.ArcBrush,
                    "arc-native" or "native" => ReproMode.ArcNative,
                    _ => ReproMode.RawNative
                };
            }
            else if (arg.Equals("--backdrop", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
            {
                var value = args[++i];
                backdrop = value.Equals("avalonia", StringComparison.OrdinalIgnoreCase)
                    ? BackdropKind.Avalonia
                    : BackdropKind.Lottie;
            }
            else if (arg.Equals("--theme", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
            {
                var value = args[++i];
                isDark = !value.Equals("light", StringComparison.OrdinalIgnoreCase);
            }
            else if (arg.Equals("--live", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
            {
                var value = args[++i];
                isLive = value.Equals("true", StringComparison.OrdinalIgnoreCase) || value == "1";
            }
            else if (arg.Equals("--mask", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
            {
                var value = args[++i];
                useOpacityMask = !value.Equals("false", StringComparison.OrdinalIgnoreCase) && value != "0";
            }
            else if (arg.Equals("--skia-cache-mb", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length && int.TryParse(args[++i], out var parsedCacheMb) && parsedCacheMb > 0)
            {
                skiaCacheMb = parsedCacheMb;
            }
            else if (arg.Equals("--x", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length && int.TryParse(args[++i], out var parsedX))
            {
                x = parsedX;
            }
            else if (arg.Equals("--y", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length && int.TryParse(args[++i], out var parsedY))
            {
                y = parsedY;
            }
            else if (arg.Equals("--warmup-seconds", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length && int.TryParse(args[++i], out var parsedWarmup))
            {
                warmupSeconds = Math.Max(0, parsedWarmup);
            }
            else if (arg.Equals("--sample-seconds", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length && int.TryParse(args[++i], out var parsedSample))
            {
                sampleSeconds = Math.Max(0, parsedSample);
            }
            else if (arg.Equals("--output", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
            {
                outputCsvPath = args[++i];
            }
        }

        return new ReproLaunchOptions(mode, backdrop, isDark, isLive, useOpacityMask, skiaCacheMb, x, y, warmupSeconds, sampleSeconds, outputCsvPath);
    }
}
