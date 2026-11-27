# BackdropEffectMemory.Repro（中文说明）

[English](README.md) | 简体中文

这是一个完全独立、零外部业务依赖的最小复现与性能诊断工程，用于排查 **Windows 平台下 Avalonia 12.2.0 `Visual.BackdropEffect`**（`ImmutableBlurEffect`）叠加在 60fps 动态背景上时出现的**非托管内存 / 核显共享内存大幅波动**问题，同时提供与 `TKCode.Arc`（`GlassBackdropMode.Brush` vs `GlassBackdropMode.Native`）的严格对照实验。

> 关联 Issue：[TKCode.Arc #188](https://github.com/AIDotNet/TKCode.Arc/issues/188)

---

## 1. 全部 7 组测试用例设计与变量控制

每组用例都在**独立的 Release 进程**中运行（相同 720×640 窗口尺寸、相同位置、自动采样期间窗口 `Topmost=True` 防止遮挡降频、默认关闭界面 HUD 以消除测量自身引发的重绘干扰），每次只改变一个核心变量：

| 编号 | 用例名称 | 动态背景（560×560，60fps） | 前景覆盖层（238×34） | 模糊与缓存机制 | 设计目的 / 隔离的变量 |
| --- | --- | --- | --- | --- | --- |
| **01** | `Control: Lottie Only (No Blur)` | Skottie Lottie + `OpacityMask` | 普通半透明 `Border`（无模糊） | 无 | **空白对照组**：单独测量 60fps Lottie + `OpacityMask` 自身的 CPU / GPU / 内存基线，排除动画背景本身的干扰。 |
| **02** | `TKCode.Arc Brush (Lottie, IsLive=True)` | Skottie Lottie + `OpacityMask` | `TKCode.Arc` `GlassSegmented` | `VisualBrush` + `BlurEffect`（每帧重绘拷贝） | **旧版 Brush 路径**：作为对照组测量 `TKCode.Arc` 传统 `VisualBrush` 毛玻璃管线的 CPU / GPU / 内存表现。 |
| **03** | `TKCode.Arc Native (Lottie, Volatile)` | Skottie Lottie + `OpacityMask` | `TKCode.Arc` `GlassSegmented` | `Visual.BackdropEffect` + `VolatileBackdropEffectCache` | **Arc Native（`IsLive=True`）**：测量 `TKCode.Arc` 使用 Avalonia 12.2 原生 `BackdropEffect` + `Volatile` 缓存时的表现。 |
| **04** | `TKCode.Arc Native (Lottie, Retained)` | Skottie Lottie + `OpacityMask` | `TKCode.Arc` `GlassSegmented` | `Visual.BackdropEffect` + 默认 `Retained`（`null`） | **Arc Native（`IsLive=False`）**：对比 `Volatile` 与 Avalonia 默认 `Retained` 缓存策略的差异。 |
| **05** | `Raw Avalonia Border (Lottie, Volatile)` | Skottie Lottie + `OpacityMask` | 纯 Avalonia `<Border BackdropEffect="blur(22)" />` | `Visual.BackdropEffect` + `VolatileBackdropEffectCache` | **零 `TKCode.Arc`（`Volatile`）**：彻底从视觉树移除 `GlassSegmented`，验证内存波动是否来自 Avalonia 12.2 原生实现。 |
| **06** | `Raw Avalonia Border (Lottie, Retained)` | Skottie Lottie + `OpacityMask` | 纯 Avalonia `<Border BackdropEffect="blur(22)" />` | `Visual.BackdropEffect` + 默认 `Retained`（`null`） | **零 `TKCode.Arc`（`Retained`）**：同 #05，改用 Avalonia 默认 `Retained` 缓存。 |
| **07** | `Raw Avalonia Border (Pure Anim, Retained)` | 纯 Avalonia 旋转渐变 `Canvas` | 纯 Avalonia `<Border BackdropEffect="blur(22)" />` | `Visual.BackdropEffect` + 默认 `Retained`（`null`） | **零 `TKCode.Arc` 且零 `Skottie`**：连 Lottie 播放器也彻底移除，验证 100% 纯 Avalonia 60fps 动画背景下的表现。 |

---

## 2. 采集的指标与可信度说明

自动测试模式下，所有指标都在**独立后台线程每秒采集 1 次**（默认预热 `8s` + 采样 `25s`），期间不刷新任何窗口文本、不触发额外重绘：

| 指标 | 采集接口 | 含义与判读方式 |
| --- | --- | --- |
| **GC Managed (MB)** | `GC.GetTotalMemory(false)` + `GC Gen0/1/2` | .NET 托管堆大小。若该值平稳（仅几 MB 常规 GC 周期）而 Private/WorkingSet 大幅波动，则说明波动**完全在非托管侧**。 |
| **Private Commit (MB)** | Win32 `K32GetProcessMemoryInfo` → `PrivateUsage` | 进程私有提交内存。**不受 Windows 工作集自动裁剪（WorkingSet Trim）影响**，是最硬核的内存指标。 |
| **Working Set (MB)** | Win32 `K32GetProcessMemoryInfo` → `WorkingSetSize` | 进程常驻物理内存（与任务管理器「内存」列对应）。 |
| **GPU Shared (MB)** | Windows PDH `\GPU Process Memory(pid_*)\Shared Usage` | 单进程占用的 GPU 共享系统内存（在 Intel Iris Xe 等核显 + ANGLE/D3D11 环境下直接反映离屏纹理/缓冲占用）。 |
| **GPU 3D (%)** | Windows PDH `\GPU Engine(pid_*engtype_3D)\Utilization Percentage` | 单进程 GPU 3D 引擎占用率（与任务管理器 `GPU 0 - 3D` 列同源）。 |
| **CPU (%)** | `Process.TotalProcessorTime` | 折算全核心后的进程 CPU 占用率。 |

> **为什么不用 BenchmarkDotNet？** BenchmarkDotNet 面向同步托管微基准测试，其 `MemoryDiagnoser` 只能统计托管 GC 分配，无法驱动真实 60fps Win32 + ANGLE（D3D11）桌面合成循环，也看不到非托管/核显共享内存。因此本工程直接采用 Windows 内核与 PDH 权威计数器。

---

## 3. 快速运行

### 方式 A：一键运行 7 组自动化采集并生成 Markdown 报告（推荐）

```powershell
cd repros/BackdropEffectMemory
.\scripts\run-benchmark.ps1
```

脚本会自动完成：
1. Release 构建 `BackdropEffectMemory.Repro`（`net10.0`，`win-x64`）。
2. 依次运行上述 7 组独立进程（采样窗口自动置顶，采集结束后自动关闭）。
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

运行完 `.\scripts\run-benchmark.ps1` 后，请直接查看同目录下的 [`BENCHMARK_REPORT.md`](BENCHMARK_REPORT.md)（包含当前机器的完整软硬件信息、7 组资源占用对比表、自动生成的数据结论与逐秒 CSV 链接）。
