# avalonia-repros

A collection of minimal, self-contained **Avalonia UI** issue reproductions (`repros/`) and diagnostic A/B comparisons (`benchmarks/`).

Each subproject is completely independent (own `.csproj`, explicit NuGet package versions, bilingual README, and scripts) so maintainers can clone this repository, `cd` directly into any single case, and reproduce it without cross-project dependency conflicts.

## Index

| Directory | Type | Target / Avalonia | Docs & Report | Summary | Related Issues |
| --- | --- | --- | --- | --- | --- |
| [`repros/BackdropEffectMemory`](repros/BackdropEffectMemory) | `Repro` | `net10.0` / Avalonia `12.2.0` | [EN](repros/BackdropEffectMemory/README.md) · [中文](repros/BackdropEffectMemory/README.zh-CN.md) · [Report](repros/BackdropEffectMemory/BENCHMARK_REPORT.md) | Windows `Visual.BackdropEffect` unmanaged & GPU shared memory fluctuations over 60fps animated backdrops (`FboSkiaSurface` / ANGLE D3D11), plus `TKCode.Arc` `Brush` vs `Native` comparison | [TKCode.Arc #188](https://github.com/AIDotNet/TKCode.Arc/issues/188) |

## Repository Conventions

- **`repros/<Topic>/`** (`<Topic>.Repro.csproj`): Minimal reproductions for upstream Avalonia or ecosystem library issues.
- **`benchmarks/<Topic>/`** (`<Topic>.Bench.csproj`): Standalone A/B performance and memory comparisons.
- **No root `Directory.Packages.props`**: Each case pins its own Avalonia / dependency versions independently so historical repros remain reproducible across Avalonia releases.
