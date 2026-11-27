# BackdropEffectMemory.Repro

English | [简体中文](README.zh-CN.md)

A minimal, self-contained reproduction and diagnostic benchmark for investigating **Windows unmanaged / GPU shared memory fluctuations** when using **Avalonia 12.2.0 `Visual.BackdropEffect`** (`ImmutableBlurEffect`) over continuously animated 60fps backdrops, alongside a controlled A/B comparison with `TKCode.Arc` (`GlassBackdropMode.Brush` vs `GlassBackdropMode.Native`).

> Related issue: [TKCode.Arc #188](https://github.com/AIDotNet/TKCode.Arc/issues/188)

---

## 1. What This Repro Tests (11 Cases: 8 Orthogonal + 3 Skia Cache Threshold Proofs)

Each case runs in an **isolated Release process** (same 720×640 window size, same position, `Topmost=True` during sampling, HUD disabled to eliminate measurement redraw interference). Cases `01–08` isolate **Skottie vs Pure Avalonia animation**, **`OpacityMask` ON vs OFF**, **`TKCode.Arc` vs Raw Avalonia `Border`**, and **`Volatile` vs `Retained` cache**; cases `09–11` test Avalonia's default `~28.1 MB` Skia `GrResourceCache` threshold (`SkiaOptions.MaxGpuResourceSizeBytes`) including an apples-to-apples `128 MB` comparison between `Arc Brush` and `Arc Native`:

| # | Case Name | Animated Backdrop (560×560, 60fps) | `OpacityMask` | Foreground Overlay (238×34) | Blur / Cache Mechanism | Skia GPU Cache Cap | What Variable It Isolates |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **01** | `Control: Lottie (No Mask, No Blur)` | Skottie Lottie | **OFF** | Plain `Border` (no blur) | None | Default (~28 MB) | **Bare Skottie baseline**: checks whether `SkiaSharp.Skottie` alone causes unmanaged swings. |
| **02** | `Control: Lottie (+Mask, No Blur)` | Skottie Lottie | **ON** | Plain `Border` (no blur) | None | Default (~28 MB) | **`OpacityMask` isolation**: checks whether `RadialGradientBrush` `OpacityMask` (`SaveLayer`) triggers unmanaged swings. |
| **03** | `Arc Brush (Lottie, IsLive=True)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `VisualBrush` + `BlurEffect` | Default (~28 MB) | **Legacy Brush baseline**: measures CPU/GPU/memory of `TKCode.Arc`'s `VisualBrush` pipeline. |
| **04** | `Arc Native (Lottie, Volatile)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `BackdropEffect` + `Volatile` | Default (~28 MB) | **Arc Native (`IsLive=True`)** over Lottie. |
| **05** | `Arc Native (Lottie, Retained)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `BackdropEffect` + `Retained` (`null`) | Default (~28 MB) | **Arc Native (`IsLive=False`)** over Lottie (`Volatile` vs `Retained`). |
| **06** | `Raw Border (Lottie, Volatile)` | Skottie Lottie | ON | Pure Avalonia `<Border BackdropEffect="blur(22)" />` | `BackdropEffect` + `Volatile` | Default (~28 MB) | **Zero `TKCode.Arc`**: verifies behavior without `GlassSegmented` over Lottie. |
| **07** | `Arc Native (Pure Anim, Volatile)` | Pure Avalonia rotating gradients | ON | `TKCode.Arc` `GlassSegmented` | `BackdropEffect` + `Volatile` | Default (~28 MB) | **Zero Skottie/Lottie cross-check**: verifies whether `GlassSegmented` + `Native` stays flat without Skottie. |
| **08** | `Raw Border (Pure Anim, Retained)` | Pure Avalonia rotating gradients | ON | Pure Avalonia `<Border BackdropEffect="blur(22)" />` | `BackdropEffect` + `Retained` (`null`) | Default (~28 MB) | **Zero `TKCode.Arc` & Zero `Skottie`**: ultimate pure-Avalonia control. |
| **09** | `Proof: Arc Brush (Lottie, Cache=128MB)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `VisualBrush` + `BlurEffect` | **128 MB** | **Threshold Proof A (`03 vs 09`)**: lifts the `~28 MB` cap on Case 03 to reveal `Arc Brush`'s GPU cache footprint. |
| **10** | `Proof: Arc Native (Lottie, Cache=16MB)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `BackdropEffect` + `Volatile` | **16 MB** | **Threshold Proof B (`04 vs 10`)**: forces per-frame Skia cache eviction on Case 04 to match Case 03's eviction behavior. |
| **11** | `Proof: Arc Native (Lottie, Cache=128MB)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `BackdropEffect` + `Volatile` | **128 MB** | **Threshold Proof C (`09 vs 11`)**: apples-to-apples `128 MB` cap comparison between `Arc Native` and `Arc Brush`. |

---

## 2. Metrics Collected & Methodology

All metrics are sampled at **1 Hz on a background thread** after an initial warmup period (default `8s` warmup + `25s` sampling), with zero UI updates during sampling:

| Metric | Source API | What It Tells You |
| --- | --- | --- |
| **GC Managed (MB)** | `GC.GetTotalMemory(false)` + `GC.CollectionCount(0/1/2)` | Managed .NET heap size. If this stays flat while Private/WorkingSet swings by tens of MB, the fluctuation is **unmanaged**. |
| **Private Commit (MB)** | Win32 `K32GetProcessMemoryInfo` → `PrivateUsage` | Process private commit charge. Unlike Working Set, it is **immune to OS working-set trimming**. |
| **Working Set (MB)** | Win32 `K32GetProcessMemoryInfo` → `WorkingSetSize` | Physical RAM resident in the process (corresponds closely to Task Manager's Memory column). |
| **GPU Shared (MB)** | Windows PDH `\GPU Process Memory(pid_*)\Shared Usage` | Per-process shared system memory used by the GPU/driver (critical on integrated GPUs such as Intel Iris Xe + ANGLE/D3D11). |
| **Skia Cache (Used / Limit)** | `GRContext.GetResourceCacheUsage` / `GetResourceCacheLimit` | Passively read from the Skia render pass (zero allocation); reveals whether Skia stays under Avalonia's `~28.1 MB` budget or triggers per-frame cache eviction. |
| **GPU 3D (%)** | Windows PDH `\GPU Engine(pid_*engtype_3D)\Utilization Percentage` | Per-process GPU 3D engine utilization (matches Windows Task Manager's `GPU 0 - 3D` column). |
| **CPU (%)** | `Process.TotalProcessorTime` | Normalized process CPU utilization across all logical cores. |

> **Why not BenchmarkDotNet?** BenchmarkDotNet targets synchronous managed micro-benchmarks and its `MemoryDiagnoser` tracks managed GC allocations only. This investigation requires measuring unmanaged / GPU shared memory during a live 60fps Win32 + ANGLE (D3D11) compositor loop.

---

## 3. Quick Start

### Option A: Automated 11-Case Benchmark + Markdown Report (Recommended)

```powershell
cd repros/BackdropEffectMemory
.\scripts\run-benchmark.ps1
```

What it does:
1. Builds `BackdropEffectMemory.Repro` in `Release` (`net10.0`, `win-x64`).
2. Runs all 11 cases sequentially (each window stays `Topmost` and auto-closes after sampling).
3. Prints live per-case metrics + a full formatted summary table directly in the PowerShell console (and waits for `Enter` before exiting so you can inspect it).
4. Writes the complete Markdown report to [`BENCHMARK_REPORT.md`](BENCHMARK_REPORT.md) and raw per-second CSV files to `results/`.

*(Optional parameters: `-WarmupSeconds 8 -SampleSeconds 25 -Theme dark|light -NoBuild -NoPause`)*

### Option B: Interactive Side-by-Side Visual & Task Manager Comparison

```powershell
cd repros/BackdropEffectMemory
.\scripts\run-side-by-side.ps1 -LeftMode arc-brush -RightMode raw-native
```

Launches two independent processes side-by-side with HUD metrics disabled by default so you can inspect both PIDs directly in Windows Task Manager. You can toggle **Show HUD Metrics**, **Volatile / IsLive**, **OpacityMask**, **Avalonia FPS**, **DirtyRects**, and **Dark / Light** theme live in the window.

---

## 4. CLI Options

```text
--mode <raw-none|raw-native|arc-brush|arc-native>
--backdrop <lottie|avalonia>
--mask <true|false>            # Enable/disable RadialGradientBrush OpacityMask on the backdrop (default: true)
--live <true|false>            # VolatileBackdropEffectCache vs default Retained (or GlassBackdrop.IsLive)
--skia-cache-mb <int>          # Optional SkiaOptions.MaxGpuResourceSizeBytes override in MB (default: Avalonia ~28.1 MB)
--theme <dark|light>
--x <int> --y <int>            # Manual window position
--warmup-seconds <int>         # Warmup duration before background sampling (default: 10)
--sample-seconds <int>         # Enable zero-UI background sampling for N seconds and auto-exit
--output <path.csv>            # Output CSV file path for background sampling
```

---

## 5. Latest Measured Results

See [`BENCHMARK_REPORT.md`](BENCHMARK_REPORT.md) (generated automatically by `.\scripts\run-benchmark.ps1`) for the full environment fingerprint, summary comparison table, automated observations, and links to raw per-second CSV files.
