# Avalonia 12.2 Windows `Visual.BackdropEffect` Benchmark Report

Generated: `2026-11-27 03:52:02 UTC`

## 1. Environment

| Item | Value |
| --- | --- |
| OS | Microsoft Windows 11 专业版 (10.0.26300) |
| CPU | 12th Gen Intel(R) Core(TM) i5-12500H |
| GPU(s) | NVIDIA GeForce RTX 3060 Laptop GPU (Driver 32.0.15.6094); Intel(R) Iris(R) Xe Graphics (Driver 31.0.101.5522) |
| Display Scaling (DPI) | 1.5x |
| .NET SDK / TFM | 11.0.100 / `net10.0` (`win-x64`, `Release`) |
| Avalonia | `12.2.0` |
| TKCode.Arc | `1.3.2-preview.3` |
| Sampling Protocol | Isolated single process per case, `8s` warmup + `25s` 1Hz background sampling (Topmost=True, HUD disabled) |

## 2. Test Case Matrix

| # | Case | Backdrop | Foreground Overlay | Cache Mode | What It Isolates |
| --- | --- | --- | --- | --- | --- |
| 01 | Control: Lottie Only (No Blur) | `lottie` | Plain Border (No BackdropEffect) | N/A | Baseline cost of 60fps Skottie Lottie + OpacityMask without any blur effect |
| 02 | TKCode.Arc Brush (Lottie, IsLive=True) | `lottie` | TKCode.Arc GlassSegmented (Brush + Source) | VisualBrush + BlurEffect | Legacy TKCode.Arc VisualBrush pipeline (redraws blurred copy every frame) |
| 03 | TKCode.Arc Native (Lottie, Volatile) | `lottie` | TKCode.Arc GlassSegmented (Native) | VolatileBackdropEffectCache | TKCode.Arc Native mode with IsLive=True (uses Volatile cache) |
| 04 | TKCode.Arc Native (Lottie, Retained) | `lottie` | TKCode.Arc GlassSegmented (Native) | Default Retained (null) | TKCode.Arc Native mode with IsLive=False (uses Avalonia default Retained cache) |
| 05 | Raw Avalonia Border (Lottie, Volatile) | `lottie` | Raw <Border BackdropEffect='blur(22)' /> | VolatileBackdropEffectCache | Zero TKCode.Arc: isolates Avalonia 12.2 BackdropEffect + Volatile over Lottie |
| 06 | Raw Avalonia Border (Lottie, Retained) | `lottie` | Raw <Border BackdropEffect='blur(22)' /> | Default Retained (null) | Zero TKCode.Arc: isolates Avalonia 12.2 BackdropEffect + Retained over Lottie |
| 07 | Raw Avalonia Border (Pure Anim, Retained) | `avalonia` | Raw <Border BackdropEffect='blur(22)' /> | Default Retained (null) | Zero TKCode.Arc AND zero Skottie: pure Avalonia 60fps gradient animation |

## 3. Measured Resource Usage (Memory in MB, `min~max (d=max-min)`)

| # | Case | GC Managed (`GC.GetTotalMemory`) | Private Commit (`PrivateUsage`) | Working Set (`WorkingSetSize`) | GPU Shared (`PDH Shared Usage`) | GPU 3D (Median) | CPU (Median) | GC Gen0/1/2 | Raw CSV |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 01 | Control: Lottie Only (No Blur) | 4.9~12.3 (d7.4) | **220.9~287.5 (d66.6)** | 300.6~354.2 (d53.6) | **133.1~166.6 (d33.5)** | 7.1% | 1.2% | 1/0/0 | [CSV](results/01_control_lottie_no_blur.csv) |
| 02 | TKCode.Arc Brush (Lottie, IsLive=True) | 4.7~14.7 (d10.1) | **212.7~217.4 (d4.7)** | 289.3~294.3 (d5.0) | **70.6~82.7 (d12.1)** | 10.6% | 2.3% | 1/1/0 | [CSV](results/02_arc_brush_lottie.csv) |
| 03 | TKCode.Arc Native (Lottie, Volatile) | 4.6~13.8 (d9.2) | **189.5~265.9 (d76.5)** | 265.8~342.0 (d76.1) | **72.4~183.1 (d110.7)** | 6.2% | 1.7% | 1/0/0 | [CSV](results/03_arc_native_lottie_volatile.csv) |
| 04 | TKCode.Arc Native (Lottie, Retained) | 4.4~12.7 (d8.3) | **261.3~291.7 (d30.4)** | 337.2~367.4 (d30.2) | **156.7~194.0 (d37.3)** | 6.6% | 1.5% | 1/0/0 | [CSV](results/04_arc_native_lottie_retained.csv) |
| 05 | Raw Avalonia Border (Lottie, Volatile) | 5.0~12.8 (d7.8) | **245.0~301.6 (d56.7)** | 318.9~376.0 (d57.1) | **160.9~206.6 (d45.8)** | 6.2% | 1.4% | 1/0/0 | [CSV](results/05_raw_border_lottie_volatile.csv) |
| 06 | Raw Avalonia Border (Lottie, Retained) | 4.9~11.3 (d6.5) | **259.9~295.4 (d35.5)** | 334.3~370.7 (d36.3) | **162.5~197.6 (d35.1)** | 6.3% | 1.5% | 1/0/0 | [CSV](results/06_raw_border_lottie_retained.csv) |
| 07 | Raw Avalonia Border (Pure Anim, Retained) | 4.9~13.8 (d8.9) | **137.3~142.1 (d4.8)** | 213.2~218.8 (d5.6) | **59.0~71.5 (d12.5)** | 4.2% | 0.9% | 1/0/0 | [CSV](results/07_raw_border_pure_anim_retained.csv) |

## 4. Automated Summary of This Run

- **Managed Heap Stability**: Across all 7 cases, `GC.GetTotalMemory(false)` peak-to-peak delta never exceeded **10.1 MB**, confirming that large memory swings are unmanaged rather than .NET managed heap leaks.
- **TKCode.Arc Brush vs Native (Lottie)**: Brush Private Commit delta = **4.7 MB** (GPU 3D median **10.6%**); Native Volatile Private Commit delta = **76.5 MB** (GPU 3D median **6.2%**).
- **Zero TKCode.Arc (Raw Avalonia Border over Lottie)**: Volatile Private Commit delta = **56.7 MB** (GPU Shared delta **45.8 MB**); Retained Private Commit delta = **35.5 MB** (GPU Shared delta **35.1 MB**).
- **Zero TKCode.Arc & Zero Skottie (Pure Avalonia Animation)**: Private Commit delta = **4.8 MB**, GPU Shared delta = **12.5 MB**, GPU 3D median = **4.2%**.
