# Avalonia 12.2 Windows `Visual.BackdropEffect` Benchmark Report

Generated: `2026-11-27 07:53:54 UTC`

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

## 2. Test Case Matrix (11 Cases: 8 Orthogonal + 3 Skia Cache Threshold Proofs)

| # | Case | Backdrop | OpacityMask | Foreground Overlay | Cache Mode | Skia GPU Cache Cap | What It Isolates |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 01 | Control: Lottie (No Mask, No Blur) | lottie | OFF | Plain Border (No Blur) | N/A | Default (~28MB) | Isolates bare 60fps Skottie Lottie without OpacityMask or blur |
| 02 | Control: Lottie (+Mask, No Blur) | lottie | ON | Plain Border (No Blur) | N/A | Default (~28MB) | Isolates whether RadialGradientBrush OpacityMask triggers unmanaged swings |
| 03 | Arc Brush (Lottie, IsLive=True) | lottie | ON | TKCode.Arc GlassSegmented (Brush) | VisualBrush + BlurEffect | Default (~28MB) | Legacy TKCode.Arc VisualBrush pipeline baseline |
| 04 | Arc Native (Lottie, Volatile) | lottie | ON | TKCode.Arc GlassSegmented (Native) | VolatileBackdropEffectCache | Default (~28MB) | TKCode.Arc Native mode with IsLive=True (Volatile cache) over Lottie |
| 05 | Arc Native (Lottie, Retained) | lottie | ON | TKCode.Arc GlassSegmented (Native) | Default Retained (null) | Default (~28MB) | TKCode.Arc Native mode with IsLive=False (Retained cache) over Lottie |
| 06 | Raw Border (Lottie, Volatile) | lottie | ON | Raw <Border BackdropEffect='blur(22)' /> | VolatileBackdropEffectCache | Default (~28MB) | Zero TKCode.Arc: isolates Avalonia 12.2 BackdropEffect over Lottie |
| 07 | Arc Native (Pure Anim, Volatile) | avalonia | ON | TKCode.Arc GlassSegmented (Native) | VolatileBackdropEffectCache | Default (~28MB) | Zero Skottie/Lottie: tests GlassSegmented Native over pure Avalonia animation |
| 08 | Raw Border (Pure Anim, Retained) | avalonia | ON | Raw <Border BackdropEffect='blur(22)' /> | Default Retained (null) | Default (~28MB) | Zero TKCode.Arc AND zero Skottie: pure Avalonia animation + BackdropEffect |
| 09 | Proof: Arc Brush (Lottie, Cache=128MB) | lottie | ON | TKCode.Arc GlassSegmented (Brush) | VisualBrush + BlurEffect | 128 MB | Lifts default ~28MB Skia cache cap on #03 to reveal Brush's true GPU cache footprint |
| 10 | Proof: Arc Native (Lottie, Cache=16MB) | lottie | ON | TKCode.Arc GlassSegmented (Native) | VolatileBackdropEffectCache | 16 MB | Forces per-frame Skia cache eviction on Case 04 to match Case 03's eviction behavior |
| 11 | Proof: Arc Native (Lottie, Cache=128MB) | lottie | ON | TKCode.Arc GlassSegmented (Native) | VolatileBackdropEffectCache | 128 MB | Apples-to-apples 128MB cap comparison against Case 09 (Arc Brush @ 128MB) |

## 3. Measured Resource Usage (Memory in MB, `min~max (d=max-min)`)

| # | Case | GC Managed (GC.GetTotalMemory) | Private Commit (PrivateUsage) | Working Set (WorkingSetSize) | GPU Shared (PDH Shared Usage) | Skia Cache (Used / Limit) | GPU 3D (Median) | CPU (Median) | GC Gen0/1/2 | Raw CSV |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 01 | Control: Lottie (No Mask, No Blur) | 4.7~14.3 (d9.5) | **335.6~454.1 (d118.5)** | 414.5~533.0 (d118.5) | **212.0~333.1 (d121.2)** | 25.4 / 28.1 MB | 11.4% | 1.2% | 1/1/0 | [CSV](results/01_control_lottie_no_mask.csv) |
| 02 | Control: Lottie (+Mask, No Blur) | 4.9~13.1 (d8.1) | **268.4~442.0 (d173.6)** | 342.0~521.8 (d179.8) | **166.5~329.0 (d162.5)** | 25.4 / 28.1 MB | 12.7% | 1.5% | 1/0/0 | [CSV](results/02_control_lottie_with_mask.csv) |
| 03 | Arc Brush (Lottie, IsLive=True) | 4.3~14.7 (d10.4) | **196.7~202.5 (d5.9)** | 273.9~278.6 (d4.7) | **70.6~88.0 (d17.4)** | 24.2 / 28.1 MB | 25.4% | 3.8% | 2/1/0 | [CSV](results/03_arc_brush_lottie.csv) |
| 04 | Arc Native (Lottie, Volatile) | 4.5~14.4 (d9.9) | **204.9~322.1 (d117.2)** | 282.8~399.1 (d116.3) | **72.7~229.1 (d156.4)** | 26.5 / 28.1 MB | 24.3% | 2.8% | 1/1/0 | [CSV](results/04_arc_native_lottie_volatile.csv) |
| 05 | Arc Native (Lottie, Retained) | 4.8~14.7 (d9.9) | **317.3~367.1 (d49.8)** | 393.4~441.6 (d48.2) | **221.1~247.9 (d26.7)** | 26.5 / 28.1 MB | 27.5% | 3.1% | 1/1/0 | [CSV](results/05_arc_native_lottie_retained.csv) |
| 06 | Raw Border (Lottie, Volatile) | 5.0~14.3 (d9.3) | **282.6~405.6 (d123.0)** | 356.4~480.4 (d124.0) | **74.1~311.9 (d237.8)** | 25.7 / 28.1 MB | 27.0% | 1.7% | 2/1/0 | [CSV](results/06_raw_border_lottie_volatile.csv) |
| 07 | Arc Native (Pure Anim, Volatile) | 4.2~14.2 (d10.0) | **145.5~157.1 (d11.6)** | 227.5~239.8 (d12.2) | **61.6~61.9 (d0.3)** | N/A | 13.3% | 1.0% | 1/1/0 | [CSV](results/07_arc_native_pure_anim_volatile.csv) |
| 08 | Raw Border (Pure Anim, Retained) | 5.2~14.4 (d9.3) | **146.3~151.9 (d5.6)** | 228.5~233.8 (d5.3) | **65.3~71.5 (d6.3)** | N/A | 13.1% | 0.9% | 1/1/0 | [CSV](results/08_raw_border_pure_anim_retained.csv) |
| 09 | Proof: Arc Brush (Lottie, Cache=128MB) | 4.2~14.0 (d9.7) | **336.2~466.7 (d130.5)** | 417.0~547.5 (d130.5) | **185.0~357.3 (d172.3)** | 126.9 / 128.0 MB | 45.9% | 2.2% | 2/1/0 | [CSV](results/09_proof_arc_brush_lottie_cache128.csv) |
| 10 | Proof: Arc Native (Lottie, Cache=16MB) | 4.9~14.8 (d9.9) | **182.7~221.9 (d39.2)** | 264.6~303.9 (d39.3) | **65.2~68.5 (d3.3)** | 13.9 / 16.0 MB | 29.7% | 2.2% | 1/1/0 | [CSV](results/10_proof_arc_native_lottie_cache16.csv) |
| 11 | Proof: Arc Native (Lottie, Cache=128MB) | 4.9~14.8 (d9.9) | **313.8~373.2 (d59.4)** | 393.5~452.8 (d59.3) | **218.8~243.8 (d25.1)** | 30.5 / 128.0 MB | 28.9% | 1.5% | 1/1/0 | [CSV](results/11_proof_arc_native_lottie_cache128.csv) |

## 4. Automated Summary of This Run

- **Managed Heap Stability**: Across all 11 cases, `GC.GetTotalMemory(false)` peak-to-peak delta never exceeded **10.4 MB**, confirming that large memory swings are unmanaged rather than .NET managed heap leaks.
- **Skottie vs OpacityMask Isolation (No Blur)**: Bare Lottie without OpacityMask (Case 01) Private Commit = **335.6~454.1 (d118.5) MB** (Skia Cache **25.4 / 28.1 MB**); Lottie with OpacityMask (Case 02) Private Commit = **268.4~442.0 (d173.6) MB**.
- **Lottie + Glass Comparison (Default ~28MB Skia Cap)**: Arc Brush (Case 03) Private = **196.7~202.5 (d5.9) MB**, GPU Shared = **70.6~88.0 (d17.4) MB**, GPU 3D = **25.4%**; Arc Native Volatile (Case 04) Private = **204.9~322.1 (d117.2) MB**, GPU Shared = **72.7~229.1 (d156.4) MB**, GPU 3D = **24.3%**; Raw Avalonia Border Volatile (Case 06) Private = **282.6~405.6 (d123.0) MB**, GPU 3D = **27.0%**.
- **Zero-Lottie Cross Check (Pure Avalonia Animation)**: Arc Native (Case 07) Private Commit = **145.5~157.1 (d11.6) MB** (GPU 3D **13.3%**); Raw Avalonia Border (Case 08) Private Commit = **146.3~151.9 (d5.6) MB** (GPU 3D **13.1%**).
- **Skia `GrResourceCache` Threshold Self-Proof (Case 03 vs 09, Case 04 vs 10, Case 09 vs 11)**:
  - Lifting the default ~28 MB cap on **Arc Brush** (Case 03 -> Case 09, `--skia-cache-mb 128`) raises Skia Cache from **24.2 / 28.1 MB** to **126.9 / 128.0 MB**, Private Commit from **196.7~202.5 (d5.9) MB** to **336.2~466.7 (d130.5) MB**, and GPU Shared from **70.6~88.0 (d17.4) MB** to **185.0~357.3 (d172.3) MB**.
  - Under the **same 128 MB cap**, **Arc Native** (Case 11) uses Skia Cache **30.5 / 128.0 MB**, Private Commit **313.8~373.2 (d59.4) MB**, GPU Shared **218.8~243.8 (d25.1) MB**, and GPU 3D **28.9%** vs **Arc Brush** (Case 09) Skia Cache **126.9 / 128.0 MB**, Private Commit **336.2~466.7 (d130.5) MB**, GPU Shared **185.0~357.3 (d172.3) MB**, and GPU 3D **45.9%**.
  - Lowering the cap on **Arc Native** (Case 04 -> Case 10, `--skia-cache-mb 16`) forces per-frame Skia eviction (**26.5 / 28.1 MB** -> **13.9 / 16.0 MB**), dropping Private Commit from **204.9~322.1 (d117.2) MB** to **182.7~221.9 (d39.2) MB** and GPU Shared from **72.7~229.1 (d156.4) MB** to **65.2~68.5 (d3.3) MB**.
