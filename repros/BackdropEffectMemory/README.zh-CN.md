# BackdropEffectMemory.Repro（中文说明）

[English](README.md) | 简体中文

这是一个完全独立、零外部业务依赖的最小复现与性能诊断工程，用于排查 **Windows 平台下 Avalonia 12.2.0 `Visual.BackdropEffect`**（`ImmutableBlurEffect`）叠加在 60fps 动态背景上时出现的**非托管内存 / 核显共享内存大幅波动**问题，同时提供与 `TKCode.Arc`（`GlassBackdropMode.Brush` vs `GlassBackdropMode.Native`）的严格对照实验。

> 关联 Issue：[TKCode.Arc #188](https://github.com/AIDotNet/TKCode.Arc/issues/188)

---

## 1. 全部 11 组测试用例设计（8 组正交交叉 + 3 组 Skia 缓存阈值自证）

每组用例都在**独立的 Release 进程**中运行（相同 720×640 窗口尺寸、相同位置、自动采样期间窗口 `Topmost=True` 防止遮挡降频、默认关闭界面 HUD 以消除测量自身引发的重绘干扰）。其中 `01–08` 覆盖 **Skottie vs 纯 Avalonia 动画**、**`OpacityMask` 开/关**、**`TKCode.Arc` vs 裸 `Border`**、**`Volatile` vs `Retained`** 四个正交维度，`09–11` 调节 `SkiaOptions.MaxGpuResourceSizeBytes` 以自证 Avalonia 默认 `~28.1 MB` 缓存阈值效应并完成 `128 MB` 同上限下的 Brush vs Native 公平对照：

| 编号 | 用例名称 | 动态背景（560×560，60fps） | `OpacityMask` | 前景覆盖层（238×34） | 模糊与缓存机制 | Skia GPU 缓存上限 | 设计目的 / 隔离的变量 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **01** | `Control: Lottie (No Mask, No Blur)` | Skottie Lottie | **OFF** | 普通 `Border`（无模糊） | 无 | 默认（~28 MB） | **纯 Skottie 基线**：验证不含 `OpacityMask` 和模糊时，Skottie 自身是否波动。 |
| **02** | `Control: Lottie (+Mask, No Blur)` | Skottie Lottie | **ON** | 普通 `Border`（无模糊） | 无 | 默认（~28 MB） | **`OpacityMask` 隔离**：验证 `RadialGradientBrush` `OpacityMask`（`SaveLayer`）是否为独立诱因。 |
| **03** | `Arc Brush (Lottie, IsLive=True)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `VisualBrush` + `BlurEffect` | 默认（~28 MB） | **旧版 Brush 基线**：测量 `VisualBrush` 管线的 CPU / GPU / 内存表现。 |
| **04** | `Arc Native (Lottie, Volatile)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `BackdropEffect` + `Volatile` | 默认（~28 MB） | **Arc Native（`IsLive=True`）** + Lottie。 |
| **05** | `Arc Native (Lottie, Retained)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `BackdropEffect` + `Retained`（`null`） | 默认（~28 MB） | **Arc Native（`IsLive=False`）** + Lottie（对比 `Volatile` vs `Retained`）。 |
| **06** | `Raw Border (Lottie, Volatile)` | Skottie Lottie | ON | 纯 Avalonia `<Border BackdropEffect="blur(22)" />` | `BackdropEffect` + `Volatile` | 默认（~28 MB） | **零 `TKCode.Arc`**：彻底移除 `GlassSegmented`，验证非 `TKCode.Arc` 问题。 |
| **07** | `Arc Native (Pure Anim, Volatile)` | 纯 Avalonia 旋转渐变 | ON | `TKCode.Arc` `GlassSegmented` | `BackdropEffect` + `Volatile` | 默认（~28 MB） | **零 Lottie 交叉验证**：验证去掉 Skottie 后 `GlassSegmented + Native` 是否平稳。 |
| **08** | `Raw Border (Pure Anim, Retained)` | 纯 Avalonia 旋转渐变 | ON | 纯 Avalonia `<Border BackdropEffect="blur(22)" />` | `BackdropEffect` + `Retained`（`null`） | 默认（~28 MB） | **零 `TKCode.Arc` 且零 `Skottie`**：纯 Avalonia 终极对照组。 |
| **09** | `Proof: Arc Brush (Lottie, Cache=128MB)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `VisualBrush` + `BlurEffect` | **128 MB** | **阈值自证 A（`03 vs 09`）**：放宽用例 03 的默认 ~28 MB 上限，实测 Brush 路径的 GPU 缓存占用。 |
| **10** | `Proof: Arc Native (Lottie, Cache=16MB)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `BackdropEffect` + `Volatile` | **16 MB** | **阈值自证 B（`04 vs 10`）**：强制用例 04 每帧触发 Skia 缓存驱逐，复现用例 03 的低位平稳行为。 |
| **11** | `Proof: Arc Native (Lottie, Cache=128MB)` | Skottie Lottie | ON | `TKCode.Arc` `GlassSegmented` | `BackdropEffect` + `Volatile` | **128 MB** | **阈值自证 C（`09 vs 11`）**：与用例 09 同为 `128 MB` 上限下的公平对比（Native vs Brush）。 |

---

## 2. 采集的指标与可信度说明

自动测试模式下，所有指标都在**独立后台线程每秒采集 1 次**（默认预热 `8s` + 采样 `25s`），期间不刷新任何窗口文本、不触发额外重绘：

| 指标 | 采集接口 | 含义与判读方式 |
| --- | --- | --- |
| **GC Managed (MB)** | `GC.GetTotalMemory(false)` + `GC Gen0/1/2` | .NET 托管堆大小。若该值平稳（仅几 MB 常规 GC 周期）而 Private/WorkingSet 大幅波动，则说明波动**完全在非托管侧**。 |
| **Private Commit (MB)** | Win32 `K32GetProcessMemoryInfo` → `PrivateUsage` | 进程私有提交内存。**不受 Windows 工作集自动裁剪（WorkingSet Trim）影响**，是最硬核的内存指标。 |
| **Working Set (MB)** | Win32 `K32GetProcessMemoryInfo` → `WorkingSetSize` | 进程常驻物理内存（与任务管理器「内存」列对应）。 |
| **GPU Shared (MB)** | Windows PDH `\GPU Process Memory(pid_*)\Shared Usage` | 单进程占用的 GPU 共享系统内存（在 Intel Iris Xe 等核显 + ANGLE/D3D11 环境下直接反映离屏纹理/缓冲占用）。 |
| **Skia Cache (Used / Limit)** | `GRContext.GetResourceCacheUsage` / `GetResourceCacheLimit` | 从 Skia 渲染通道被动读取（零分配），直接观测 Skia 资源缓存是否贴近或击穿 Avalonia 默认 `~28.1 MB` 上限。 |
| **GPU 3D (%)** | Windows PDH `\GPU Engine(pid_*engtype_3D)\Utilization Percentage` | 单进程 GPU 3D 引擎占用率（与任务管理器 `GPU 0 - 3D` 列同源）。 |
| **CPU (%)** | `Process.TotalProcessorTime` | 折算全核心后的进程 CPU 占用率。 |

> **为什么不用 BenchmarkDotNet？** BenchmarkDotNet 面向同步托管微基准测试，其 `MemoryDiagnoser` 只能统计托管 GC 分配，无法驱动真实 60fps Win32 + ANGLE（D3D11）桌面合成循环，也看不到非托管/核显共享内存。因此本工程直接采用 Windows 内核与 PDH 权威计数器。

---

## 3. 快速运行

### 方式 A：一键运行 11 组自动化采集并生成 Markdown 报告（推荐）

```powershell
cd repros/BackdropEffectMemory
.\scripts\run-benchmark.ps1
```

脚本会自动完成：
1. Release 构建 `BackdropEffectMemory.Repro`（`net10.0`，`win-x64`）。
2. 依次运行上述 11 组独立进程（采样窗口自动置顶，采集结束后自动关闭）。
3. 每组跑完实时打印单组结果，全部结束后在 PowerShell 控制台完整输出汇总对比表并暂停（按回车退出，不会闪退）。
4. 自动生成包含环境指纹、用例矩阵、实测数据表与自动摘要的 [`BENCHMARK_REPORT.md`](BENCHMARK_REPORT.md)，原始逐秒数据保存在 `results/*.csv`。

*（可选参数：`-WarmupSeconds 8 -SampleSeconds 25 -Theme dark|light -NoBuild -NoPause`）*

### 方式 B：双进程并排直观对照（任务管理器实测）

```powershell
cd repros/BackdropEffectMemory
.\scripts\run-side-by-side.ps1 -LeftMode arc-brush -RightMode raw-native
```

同时并排拉起两个独立进程，默认关闭所有 HUD 指标以提供零干扰基线，可直接在 Windows 任务管理器中按 PID 实时对比 CPU、GPU 3D 与内存；也可在窗口底部随时勾选 **Show HUD Metrics**、**Volatile / IsLive**、**OpacityMask**、**Avalonia FPS**、**DirtyRects** 或切换 **Dark / Light** 主题。

---

## 4. 实测数据与结论查看

运行完 `.\scripts\run-benchmark.ps1` 后，请直接查看同目录下的 [`BENCHMARK_REPORT.md`](BENCHMARK_REPORT.md)（包含当前机器的完整软硬件信息、11 组资源占用与 Skia Cache 对比表、自动生成的数据结论与逐秒 CSV 链接）。
