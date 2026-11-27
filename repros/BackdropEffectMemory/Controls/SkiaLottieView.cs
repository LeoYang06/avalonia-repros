using System;
using System.IO;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;
using Avalonia.Platform;
using Avalonia.Rendering.SceneGraph;
using Avalonia.Skia;
using SkiaSharp;
using SkiaSharp.Skottie;

namespace BackdropEffectMemory.Repro.Controls;

/// <summary>
/// Minimal self-contained Skottie Lottie player for Avalonia 12.2.
/// Drives 60fps frames via TopLevel.RequestAnimationFrame and renders directly to Skia canvas.
/// </summary>
public sealed class SkiaLottieView : Control
{
    public static readonly StyledProperty<string?> PathProperty =
        AvaloniaProperty.Register<SkiaLottieView, string?>(nameof(Path));

    private readonly object _renderLock = new();
    private Animation? _animation;
    private TimeSpan _elapsed;
    private TimeSpan? _lastFrameTime;
    private bool _loopActive;

    public string? Path
    {
        get => GetValue(PathProperty);
        set => SetValue(PathProperty, value);
    }

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property == PathProperty)
        {
            LoadAnimation(change.GetNewValue<string?>());
        }
    }

    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        if (_animation is null && !string.IsNullOrWhiteSpace(Path))
        {
            LoadAnimation(Path);
        }

        StartLoop();
    }

    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnDetachedFromVisualTree(e);
        _loopActive = false;
        _lastFrameTime = null;
        DisposeAnimation();
    }

    private void LoadAnimation(string? path)
    {
        DisposeAnimation();
        if (string.IsNullOrWhiteSpace(path))
        {
            return;
        }

        try
        {
            using Stream stream = path.StartsWith("avares://", StringComparison.OrdinalIgnoreCase)
                ? AssetLoader.Open(new Uri(path))
                : File.OpenRead(path);

            using var skData = SKData.Create(stream);
            if (skData is not null && Animation.TryCreate(skData, out var animation))
            {
                lock (_renderLock)
                {
                    _animation = animation;
                    _elapsed = TimeSpan.Zero;
                    _lastFrameTime = null;
                }

                StartLoop();
                InvalidateVisual();
            }
        }
        catch
        {
            // Ignore malformed paths in repro tool.
        }
    }

    private void StartLoop()
    {
        if (_loopActive || _animation is null || TopLevel.GetTopLevel(this) is not { } topLevel)
        {
            return;
        }

        _loopActive = true;
        topLevel.RequestAnimationFrame(OnAnimationFrame);
    }

    private void OnAnimationFrame(TimeSpan frameTime)
    {
        if (!_loopActive || _animation is null || TopLevel.GetTopLevel(this) is not { } topLevel)
        {
            _loopActive = false;
            return;
        }

        if (_lastFrameTime.HasValue)
        {
            var dt = frameTime - _lastFrameTime.Value;
            if (dt > TimeSpan.Zero && dt < TimeSpan.FromSeconds(1))
            {
                _elapsed += dt;
                var duration = _animation.Duration;
                if (duration > TimeSpan.Zero && _elapsed >= duration)
                {
                    _elapsed = TimeSpan.FromTicks(_elapsed.Ticks % duration.Ticks);
                }
            }
        }

        _lastFrameTime = frameTime;
        InvalidateVisual();
        topLevel.RequestAnimationFrame(OnAnimationFrame);
    }

    public override void Render(DrawingContext context)
    {
        base.Render(context);
        if (_animation is null || Bounds.Width <= 0 || Bounds.Height <= 0)
        {
            return;
        }

        context.Custom(new SkottieDrawOp(new Rect(Bounds.Size), _animation, _renderLock, _elapsed.TotalSeconds));
    }

    private void DisposeAnimation()
    {
        lock (_renderLock)
        {
            _animation?.Dispose();
            _animation = null;
        }
    }

    private sealed class SkottieDrawOp : ICustomDrawOperation
    {
        private readonly Animation _animation;
        private readonly object _renderLock;
        private readonly double _seconds;

        public SkottieDrawOp(Rect bounds, Animation animation, object renderLock, double seconds)
        {
            Bounds = bounds;
            _animation = animation;
            _renderLock = renderLock;
            _seconds = seconds;
        }

        public Rect Bounds { get; }

        public void Dispose()
        {
        }

        public bool Equals(ICustomDrawOperation? other) => false;

        public bool HitTest(Point p) => false;

        public void Render(ImmediateDrawingContext context)
        {
            var leaseFeature = context.TryGetFeature(typeof(ISkiaSharpApiLeaseFeature)) as ISkiaSharpApiLeaseFeature;
            if (leaseFeature is null)
            {
                return;
            }

            using var lease = leaseFeature.Lease();
            var canvas = lease.SkCanvas;
            var dst = new SKRect(0, 0, (float)Bounds.Width, (float)Bounds.Height);

            lock (_renderLock)
            {
                _animation.SeekFrameTime(_seconds);
                _animation.Render(canvas, dst);
            }
        }
    }
}
