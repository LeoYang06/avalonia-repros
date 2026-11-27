# BackdropEffectMemory.Repro

English | [简体中文](README.zh-CN.md)

A minimal, self-contained reproduction and diagnostic benchmark for investigating **Windows unmanaged / GPU shared memory fluctuations** when using **Avalonia 12.2.0 `Visual.BackdropEffect`** (`ImmutableBlurEffect`) over continuously animated 60fps backdrops, alongside a controlled A/B comparison with `TKCode.Arc` (`GlassBackdropMode.Brush` vs `GlassBackdropMode.Native`).

> Related issue: [TKCode.Arc #188](https://github.com/AIDotNet/TKCode.Arc/issues/188)

---

## 1. What This Repro Tests (7 Controlled Cases)

Each case runs in an **isolated Release process** (same 720×640 window size, same position, `Topmost=True` during sampling, HUD disabled to eliminate measurement redraw interference). Only one variable changes at a time:

| # | Case Name | Animated Backdrop (560×560, 60fps) | Foreground Overlay (238×34) | Blur / Cache Mechanism | What Variable It Isolates |
| --- | --- | --- | --- | --- | --- |
| **01** | `Control: Lottie Only (No Blur)` | Skottie Lottie + `OpacityMask` | Plain translucent `Border` (no blur) | None | **Control baseline**: measures the baseline CPU/GPU/memory behavior of the animated Lottie + `OpacityMask` layer alone, with zero blur effects. |
| **02** | `TKCode.Arc Brush (Lottie, IsLive=True)` | Skottie Lottie + `OpacityMask` | `TKCode.Arc` `GlassSegmented` | `VisualBrush` + `BlurEffect` (redrawn every frame) | **Legacy Brush path**: measures CPU/GPU/memory of `TKCode.Arc`'s software/VisualBrush backdrop copy pipeline. |
| **03** | `TKCode.Arc Native (Lottie, Volatile)` | Skottie Lottie + `OpacityMask` | `TKCode.Arc` `GlassSegmented` | `Visual.BackdropEffect` + `VolatileBackdropEffectCache` | **Arc Native (`IsLive=True`)**: tests `TKCode.Arc` using Avalonia 12.2 native `BackdropEffect` with `Volatile` cache. |
| **04** | `TKCode.Arc Native (Lottie, Retained)` | Skottie Lottie + `OpacityMask` | `TKCode.Arc` `GlassSegmented` | `Visual.BackdropEffect` + default `Retained` (`null`) | **Arc Native (`IsLive=False`)**: compares Avalonia's default `Retained` backdrop cache against `Volatile` under `TKCode.Arc`. |
| **05** | `Raw Avalonia Border (Lottie, Volatile)` | Skottie Lottie + `OpacityMask` | Pure Avalonia `<Border BackdropEffect="blur(22)" />` | `Visual.BackdropEffect` + `VolatileBackdropEffectCache` | **Zero `TKCode.Arc` (`Volatile`)**: removes `GlassSegmented` completely from the visual tree to verify whether memory swings originate in Avalonia 12.2 itself. |
| **06** | `Raw Avalonia Border (Lottie, Retained)` | Skottie Lottie + `OpacityMask` | Pure Avalonia `<Border BackdropEffect="blur(22)" />` | `Visual.BackdropEffect` + default `Retained` (`null`) | **Zero `TKCode.Arc` (`Retained`)**: same as #05 with Avalonia's default `Retained` cache. |
| **07** | `Raw Avalonia Border (Pure Anim, Retained)` | Pure Avalonia rotating `RadialGradientBrush` `Canvas` | Pure Avalonia `<Border BackdropEffect="blur(22)" />` | `Visual.BackdropEffect` + default `Retained` (`null`) | **Zero `TKCode.Arc` & Zero `Skottie`**: removes `SkiaSharp.Skottie` entirely to verify behavior on a 100% pure Avalonia animated backdrop. |

---

## 2. Metrics Collected & Methodology

All metrics are sampled at **1 Hz on a background thread** after an initial warmup period (default `8s` warmup + `25s` sampling), with zero UI updates during sampling:

| Metric | Source API | What It Tells You |
| --- | --- | --- |
| **GC Managed (MB)** | `GC.GetTotalMemory(false)` + `GC.CollectionCount(0/1/2)` | Managed .NET heap size. If this stays flat while Private/WorkingSet swings by tens of MB, the fluctuation is **unmanaged**. |
| **Private Commit (MB)** | Win32 `K32GetProcessMemoryInfo` → `PrivateUsage` | Process private commit charge. Unlike Working Set, it is **immune to OS working-set trimming**. |
| **Working Set (MB)** | Win32 `K32GetProcessMemoryInfo` → `WorkingSetSize` | Physical RAM resident in the process (corresponds closely to Task Manager's Memory column). |
| **GPU Shared (MB)** | Windows PDH `\GPU Process Memory(pid_*)\Shared Usage` | Per-process shared system memory used by the GPU/driver (critical on integrated GPUs such as Intel Iris Xe + ANGLE/D3D11). |
| **GPU 3D (%)** | Windows PDH `\GPU Engine(pid_*engtype_3D)\Utilization Percentage` | Per-process GPU 3D engine utilization (matches Windows Task Manager's `GPU 0 - 3D` column). |
| **CPU (%)** | `Process.TotalProcessorTime` | Normalized process CPU utilization across all logical cores. |

> **Why not BenchmarkDotNet?** BenchmarkDotNet targets synchronous managed micro-benchmarks and its `MemoryDiagnoser` tracks managed GC allocations only. This investigation requires measuring unmanaged / GPU shared memory during a live 60fps Win32 + ANGLE (D3D11) compositor loop.

---

## 3. Quick Start

### Option A: Automated 7-Case Benchmark + Markdown Report (Recommended)

```powershell
cd repros/BackdropEffectMemory
.\scripts\run-benchmark.ps1
```

What it does:
1. Builds `BackdropEffectMemory.Repro` in `Release` (`net10.0`, `win-x64`).
2. Runs all 7 cases sequentially (each window stays `Topmost` and auto-closes after sampling).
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
--live <true|false>            # VolatileBackdropEffectCache vs default Retained (or GlassBackdrop.IsLive)
--theme <dark|light>
--x <int> --y <int>            # Manual window position
--warmup-seconds <int>         # Warmup duration before background sampling (default: 10)
--sample-seconds <int>         # Enable zero-UI background sampling for N seconds and auto-exit
--output <path.csv>            # Output CSV file path for background sampling
```

---

## 5. Latest Measured Results

See [`BENCHMARK_REPORT.md`](BENCHMARK_REPORT.md) (generated automatically by `.\scripts\run-benchmark.ps1`) for the full environment fingerprint, summary comparison table, automated observations, and links to raw per-second CSV files.
