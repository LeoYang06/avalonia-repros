param(
    [ValidateSet("Release", "Debug")]
    [string]$Configuration = "Release",
    [ValidateSet("dark", "light")]
    [string]$Theme = "dark",
    [int]$WarmupSeconds = 8,
    [int]$SampleSeconds = 25,
    [string[]]$CaseIds,
    [switch]$NoBuild,
    [switch]$ReportOnly,
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"

try {
    $repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
    $projectPath = Join-Path $repoRoot "BackdropEffectMemory.Repro.csproj"
    $resultsDir = Join-Path $repoRoot "results"
    $reportPath = Join-Path $repoRoot "BENCHMARK_REPORT.md"

    New-Item -ItemType Directory -Path $resultsDir -Force | Out-Null

    if (-not $NoBuild -and -not $ReportOnly) {
        Get-Process -Name "BackdropEffectMemory.Repro" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Write-Host "[Build] Building BackdropEffectMemory.Repro ($Configuration)..." -ForegroundColor Cyan
        dotnet build $projectPath -c $Configuration -v minimal
        if ($LASTEXITCODE -ne 0) {
            throw "Build failed with exit code $LASTEXITCODE"
        }
    }

    $exePath = Join-Path $repoRoot "bin\$Configuration\net10.0\win-x64\BackdropEffectMemory.Repro.exe"
    if (-not $ReportOnly -and -not (Test-Path $exePath)) {
        throw "Executable not found at: $exePath"
    }

    function Get-Stats([double[]]$values) {
        if (-not $values -or $values.Count -eq 0) {
            return $null
        }
        $sorted = $values | Sort-Object
        $count = $sorted.Count
        $min = $sorted[0]
        $max = $sorted[$count - 1]
        $median = if ($count % 2 -eq 1) {
            $sorted[[int][Math]::Floor($count / 2)]
        } else {
            ($sorted[($count / 2) - 1] + $sorted[$count / 2]) / 2.0
        }
        $mean = ($sorted | Measure-Object -Average).Average
        $variance = ($sorted | ForEach-Object { [Math]::Pow($_ - $mean, 2) } | Measure-Object -Average).Average
        $stdDev = [Math]::Sqrt($variance)
        return [PSCustomObject]@{
            Min    = $min
            Median = $median
            Mean   = $mean
            Max    = $max
            Delta  = $max - $min
            StdDev = $stdDev
        }
    }

    $cases = @(
        @{
            Id       = "01"
            Name     = "Control: Lottie (No Mask, No Blur)"
            Backdrop = "lottie"
            Mask     = "false"
            Overlay  = "Plain Border (No Blur)"
            Cache    = "N/A"
            Purpose  = "Isolates bare 60fps Skottie Lottie without OpacityMask or blur"
            Mode     = "raw-none"
            Live     = "false"
            File     = "01_control_lottie_no_mask.csv"
        },
        @{
            Id       = "02"
            Name     = "Control: Lottie (+Mask, No Blur)"
            Backdrop = "lottie"
            Mask     = "true"
            Overlay  = "Plain Border (No Blur)"
            Cache    = "N/A"
            Purpose  = "Isolates whether RadialGradientBrush OpacityMask triggers unmanaged swings"
            Mode     = "raw-none"
            Live     = "false"
            File     = "02_control_lottie_with_mask.csv"
        },
        @{
            Id       = "03"
            Name     = "Arc Brush (Lottie, IsLive=True)"
            Backdrop = "lottie"
            Mask     = "true"
            Overlay  = "TKCode.Arc GlassSegmented (Brush)"
            Cache    = "VisualBrush + BlurEffect"
            Purpose  = "Legacy TKCode.Arc VisualBrush pipeline baseline"
            Mode     = "arc-brush"
            Live     = "true"
            File     = "03_arc_brush_lottie.csv"
        },
        @{
            Id       = "04"
            Name     = "Arc Native (Lottie, Volatile)"
            Backdrop = "lottie"
            Mask     = "true"
            Overlay  = "TKCode.Arc GlassSegmented (Native)"
            Cache    = "VolatileBackdropEffectCache"
            Purpose  = "TKCode.Arc Native mode with IsLive=True (Volatile cache) over Lottie"
            Mode     = "arc-native"
            Live     = "true"
            File     = "04_arc_native_lottie_volatile.csv"
        },
        @{
            Id       = "05"
            Name     = "Arc Native (Lottie, Retained)"
            Backdrop = "lottie"
            Mask     = "true"
            Overlay  = "TKCode.Arc GlassSegmented (Native)"
            Cache    = "Default Retained (null)"
            Purpose  = "TKCode.Arc Native mode with IsLive=False (Retained cache) over Lottie"
            Mode     = "arc-native"
            Live     = "false"
            File     = "05_arc_native_lottie_retained.csv"
        },
        @{
            Id       = "06"
            Name     = "Raw Border (Lottie, Volatile)"
            Backdrop = "lottie"
            Mask     = "true"
            Overlay  = "Raw <Border BackdropEffect='blur(22)' />"
            Cache    = "VolatileBackdropEffectCache"
            Purpose  = "Zero TKCode.Arc: isolates Avalonia 12.2 BackdropEffect over Lottie"
            Mode     = "raw-native"
            Live     = "true"
            File     = "06_raw_border_lottie_volatile.csv"
        },
        @{
            Id       = "07"
            Name     = "Arc Native (Pure Anim, Volatile)"
            Backdrop = "avalonia"
            Mask     = "true"
            Overlay  = "TKCode.Arc GlassSegmented (Native)"
            Cache    = "VolatileBackdropEffectCache"
            Purpose  = "Zero Skottie/Lottie: tests GlassSegmented Native over pure Avalonia animation"
            Mode     = "arc-native"
            Live     = "true"
            File     = "07_arc_native_pure_anim_volatile.csv"
        },
        @{
            Id        = "08"
            Name      = "Raw Border (Pure Anim, Retained)"
            Backdrop  = "avalonia"
            Mask      = "true"
            Overlay   = "Raw <Border BackdropEffect='blur(22)' />"
            Cache     = "Default Retained (null)"
            SkiaCache = "Default (~28MB)"
            SkiaMb    = $null
            Purpose   = "Zero TKCode.Arc AND zero Skottie: pure Avalonia animation + BackdropEffect"
            Mode      = "raw-native"
            Live      = "false"
            File      = "08_raw_border_pure_anim_retained.csv"
        },
        @{
            Id        = "09"
            Name      = "Proof: Arc Brush (Lottie, Cache=128MB)"
            Backdrop  = "lottie"
            Mask      = "true"
            Overlay   = "TKCode.Arc GlassSegmented (Brush)"
            Cache     = "VisualBrush + BlurEffect"
            SkiaCache = "128 MB"
            SkiaMb    = 128
            Purpose   = "Lifts default ~28MB Skia cache cap on #03 to reveal Brush's true GPU cache footprint"
            Mode      = "arc-brush"
            Live      = "true"
            File      = "09_proof_arc_brush_lottie_cache128.csv"
        },
        @{
            Id        = "10"
            Name      = "Proof: Arc Native (Lottie, Cache=16MB)"
            Backdrop  = "lottie"
            Mask      = "true"
            Overlay   = "TKCode.Arc GlassSegmented (Native)"
            Cache     = "VolatileBackdropEffectCache"
            SkiaCache = "16 MB"
            SkiaMb    = 16
            Purpose   = "Forces per-frame Skia cache eviction on Case 04 to match Case 03's eviction behavior"
            Mode      = "arc-native"
            Live      = "true"
            File      = "10_proof_arc_native_lottie_cache16.csv"
        },
        @{
            Id        = "11"
            Name      = "Proof: Arc Native (Lottie, Cache=128MB)"
            Backdrop  = "lottie"
            Mask      = "true"
            Overlay   = "TKCode.Arc GlassSegmented (Native)"
            Cache     = "VolatileBackdropEffectCache"
            SkiaCache = "128 MB"
            SkiaMb    = 128
            Purpose   = "Apples-to-apples 128MB cap comparison against Case 09 (Arc Brush @ 128MB)"
            Mode      = "arc-native"
            Live      = "true"
            File      = "11_proof_arc_native_lottie_cache128.csv"
        }
    )

    $summaryRows = @()
    $dpiScaleDetected = "unknown"

    for ($idx = 0; $idx -lt $cases.Count; $idx++) {
        $c = $cases[$idx]
        $csvPath = Join-Path $resultsDir $c.File

        $shouldRun = (-not $ReportOnly) -and (-not $CaseIds -or $CaseIds.Count -eq 0 -or ($CaseIds -contains $c.Id))
        if ($shouldRun) {
            if (Test-Path $csvPath) { Remove-Item $csvPath -Force }

            Write-Host ("[{0}/{1}] Running: {2} (warmup {3}s + sample {4}s)..." -f ($idx + 1), $cases.Count, $c.Name, $WarmupSeconds, $SampleSeconds) -ForegroundColor Yellow

            $argList = @(
                "--mode", $c.Mode,
                "--backdrop", $c.Backdrop,
                "--mask", $c.Mask,
                "--theme", $Theme,
                "--live", $c.Live,
                "--x", "120",
                "--y", "120",
                "--warmup-seconds", "$WarmupSeconds",
                "--sample-seconds", "$SampleSeconds",
                "--output", $csvPath
            )
            if ($c.ContainsKey("SkiaMb") -and $null -ne $c.SkiaMb) {
                $argList += @("--skia-cache-mb", "$($c.SkiaMb)")
            }

            $proc = Start-Process -FilePath $exePath -ArgumentList $argList -PassThru -Wait
        }

        if (-not (Test-Path $csvPath)) {
            throw "Expected CSV output not found: $csvPath. Please keep the window open until sampling finishes."
        }

        $lines = Get-Content $csvPath
        $meta = $lines[0]
        $data = $lines | Select-Object -Skip 1 | ConvertFrom-Csv

        $dpiMatch = [regex]::Match($meta, "dpiScale=([0-9.]+)")
        if ($dpiMatch.Success) { $dpiScaleDetected = $dpiMatch.Groups[1].Value }

        $genMatch = [regex]::Match($meta, "gen0=(\d+),gen1=(\d+),gen2=(\d+)")
        $gcGen = if ($genMatch.Success) { "$($genMatch.Groups[1].Value)/$($genMatch.Groups[2].Value)/$($genMatch.Groups[3].Value)" } else { "-" }

        $gcStats = Get-Stats ($data | ForEach-Object { [double]$_.GcManagedMB })
        $wsStats = Get-Stats ($data | ForEach-Object { [double]$_.WorkingSetMB })
        $privStats = Get-Stats ($data | ForEach-Object { [double]$_.PrivateCommitMB })

        $gpuSharedVals = @($data | Where-Object { $_.GpuSharedMB -ne "" } | ForEach-Object { [double]$_.GpuSharedMB })
        $gpu3dVals = @($data | Where-Object { $_.Gpu3DPercent -ne "" } | ForEach-Object { [double]$_.Gpu3DPercent })
        $cpuVals = @($data | Where-Object { $_.CpuPercent -ne "" } | ForEach-Object { [double]$_.CpuPercent })
        $skiaUsedVals = @($data | Where-Object { $_.PSObject.Properties["SkiaCacheUsedMB"] -and $_.SkiaCacheUsedMB -ne "" } | ForEach-Object { [double]$_.SkiaCacheUsedMB })
        $skiaLimitVals = @($data | Where-Object { $_.PSObject.Properties["SkiaCacheLimitMB"] -and $_.SkiaCacheLimitMB -ne "" } | ForEach-Object { [double]$_.SkiaCacheLimitMB })

        $gpuSharedStats = Get-Stats $gpuSharedVals
        $gpu3dStats = Get-Stats $gpu3dVals
        $cpuStats = Get-Stats $cpuVals
        $skiaUsedStats = Get-Stats $skiaUsedVals
        $skiaLimitStats = Get-Stats $skiaLimitVals
        $skiaCacheCapLabel = if ($c.ContainsKey("SkiaCache") -and $c.SkiaCache) { $c.SkiaCache } else { "Default (~28MB)" }
        $skiaCacheCell = if ($skiaUsedStats -and $skiaLimitStats) {
            "{0:0.0} / {1:0.0} MB" -f $skiaUsedStats.Median, $skiaLimitStats.Max
        } else {
            "N/A"
        }

        $row = [PSCustomObject]@{
            Id             = $c.Id
            Case           = $c.Name
            Backdrop       = $c.Backdrop
            Mask           = if ($c.Mask -eq "true") { "ON" } else { "OFF" }
            Overlay        = $c.Overlay
            Cache          = $c.Cache
            SkiaCacheCap   = $skiaCacheCapLabel
            SkiaCache      = $skiaCacheCell
            Purpose        = $c.Purpose
            CsvFile        = $c.File
            GcManaged      = ("{0:0.0}~{1:0.0} (d{2:0.0})" -f $gcStats.Min, $gcStats.Max, $gcStats.Delta)
            PrivateCommit  = ("{0:0.0}~{1:0.0} (d{2:0.0})" -f $privStats.Min, $privStats.Max, $privStats.Delta)
            WorkingSet     = ("{0:0.0}~{1:0.0} (d{2:0.0})" -f $wsStats.Min, $wsStats.Max, $wsStats.Delta)
            GpuShared      = if ($gpuSharedStats) { "{0:0.0}~{1:0.0} (d{2:0.0})" -f $gpuSharedStats.Min, $gpuSharedStats.Max, $gpuSharedStats.Delta } else { "N/A" }
            Gpu3DMedian    = if ($gpu3dStats) { ("{0:0.0}" -f $gpu3dStats.Median) + "%" } else { "N/A" }
            CpuMedian      = if ($cpuStats) { ("{0:0.0}" -f $cpuStats.Median) + "%" } else { "N/A" }
            GcGen012       = $gcGen
            GcDelta        = $gcStats.Delta
            PrivDelta      = $privStats.Delta
            PrivMax        = $privStats.Max
            GpuSharedMax   = if ($gpuSharedStats) { $gpuSharedStats.Max } else { $null }
            GpuSharedDelta = if ($gpuSharedStats) { $gpuSharedStats.Delta } else { $null }
            SkiaUsedMedian = if ($skiaUsedStats) { $skiaUsedStats.Median } else { $null }
        }
        $summaryRows += $row

        Write-Host ("       -> GC: {0} MB | Private: {1} MB | GPU Shared: {2} MB | Skia Cache: {3} | GPU 3D: {4} | CPU: {5}" -f $row.GcManaged, $row.PrivateCommit, $row.GpuShared, $row.SkiaCache, $row.Gpu3DMedian, $row.CpuMedian) -ForegroundColor Gray
    }

    # Gather hardware & OS environment fingerprint
    $osInfo = Get-CimInstance Win32_OperatingSystem
    $cpuInfo = Get-CimInstance Win32_Processor | Select-Object -First 1
    $gpus = Get-CimInstance Win32_VideoController | ForEach-Object { "$($_.Name) (Driver $($_.DriverVersion))" }
    $dotnetVersion = (dotnet --version)
    $timestampUtc = (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd HH:mm:ss 'UTC'")

    # Build Markdown report
    $bt = [char]96
    $md = New-Object System.Text.StringBuilder
    [void]$md.AppendLine("# Avalonia 12.2 Windows ${bt}Visual.BackdropEffect${bt} Benchmark Report")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("Generated: ${bt}$timestampUtc${bt}")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("## 1. Environment")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("| Item | Value |")
    [void]$md.AppendLine("| --- | --- |")
    [void]$md.AppendLine("| OS | $($osInfo.Caption) ($($osInfo.Version)) |")
    [void]$md.AppendLine("| CPU | $($cpuInfo.Name) |")
    [void]$md.AppendLine("| GPU(s) | $($gpus -join '; ') |")
    [void]$md.AppendLine("| Display Scaling (DPI) | ${dpiScaleDetected}x |")
    [void]$md.AppendLine("| .NET SDK / TFM | $dotnetVersion / ${bt}net10.0${bt} (${bt}win-x64${bt}, ${bt}$Configuration${bt}) |")
    [void]$md.AppendLine("| Avalonia | ${bt}12.2.0${bt} |")
    [void]$md.AppendLine("| TKCode.Arc | ${bt}1.3.2-preview.3${bt} |")
    [void]$md.AppendLine("| Sampling Protocol | Isolated single process per case, ${bt}${WarmupSeconds}s${bt} warmup + ${bt}${SampleSeconds}s${bt} 1Hz background sampling (Topmost=True, HUD disabled) |")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("## 2. Test Case Matrix (11 Cases: 8 Orthogonal + 3 Skia Cache Threshold Proofs)")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("| # | Case | Backdrop | OpacityMask | Foreground Overlay | Cache Mode | Skia GPU Cache Cap | What It Isolates |")
    [void]$md.AppendLine("| --- | --- | --- | --- | --- | --- | --- | --- |")
    foreach ($r in $summaryRows) {
        [void]$md.AppendLine("| $($r.Id) | $($r.Case) | $($r.Backdrop) | $($r.Mask) | $($r.Overlay) | $($r.Cache) | $($r.SkiaCacheCap) | $($r.Purpose) |")
    }
    [void]$md.AppendLine("")
    [void]$md.AppendLine("## 3. Measured Resource Usage (Memory in MB, ${bt}min~max (d=max-min)${bt})")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("| # | Case | GC Managed (GC.GetTotalMemory) | Private Commit (PrivateUsage) | Working Set (WorkingSetSize) | GPU Shared (PDH Shared Usage) | Skia Cache (Used / Limit) | GPU 3D (Median) | CPU (Median) | GC Gen0/1/2 | Raw CSV |")
    [void]$md.AppendLine("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")

    foreach ($r in $summaryRows) {
        [void]$md.AppendLine("| $($r.Id) | $($r.Case) | $($r.GcManaged) | **$($r.PrivateCommit)** | $($r.WorkingSet) | **$($r.GpuShared)** | $($r.SkiaCache) | $($r.Gpu3DMedian) | $($r.CpuMedian) | $($r.GcGen012) | [CSV](results/$($r.CsvFile)) |")
    }

    # Dynamically compute factual observations from this run's actual numbers
    $maxGcDelta = ($summaryRows | Measure-Object -Property GcDelta -Maximum).Maximum
    $r01 = $summaryRows | Where-Object { $_.Id -eq "01" } | Select-Object -First 1
    $r02 = $summaryRows | Where-Object { $_.Id -eq "02" } | Select-Object -First 1
    $r03 = $summaryRows | Where-Object { $_.Id -eq "03" } | Select-Object -First 1
    $r04 = $summaryRows | Where-Object { $_.Id -eq "04" } | Select-Object -First 1
    $r06 = $summaryRows | Where-Object { $_.Id -eq "06" } | Select-Object -First 1
    $r07 = $summaryRows | Where-Object { $_.Id -eq "07" } | Select-Object -First 1
    $r08 = $summaryRows | Where-Object { $_.Id -eq "08" } | Select-Object -First 1
    $r09 = $summaryRows | Where-Object { $_.Id -eq "09" } | Select-Object -First 1
    $r10 = $summaryRows | Where-Object { $_.Id -eq "10" } | Select-Object -First 1
    $r11 = $summaryRows | Where-Object { $_.Id -eq "11" } | Select-Object -First 1

    [void]$md.AppendLine("")
    [void]$md.AppendLine("## 4. Automated Summary of This Run")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("- **Managed Heap Stability**: Across all 11 cases, ${bt}GC.GetTotalMemory(false)${bt} peak-to-peak delta never exceeded **$([Math]::Round($maxGcDelta, 1)) MB**, confirming that large memory swings are unmanaged rather than .NET managed heap leaks.")
    if ($r01 -and $r02) {
        [void]$md.AppendLine("- **Skottie vs OpacityMask Isolation (No Blur)**: Bare Lottie without OpacityMask (Case 01) Private Commit = **$($r01.PrivateCommit) MB** (Skia Cache **$($r01.SkiaCache)**); Lottie with OpacityMask (Case 02) Private Commit = **$($r02.PrivateCommit) MB**.")
    }
    if ($r03 -and $r04 -and $r06) {
        [void]$md.AppendLine("- **Lottie + Glass Comparison (Default ~28MB Skia Cap)**: Arc Brush (Case 03) Private = **$($r03.PrivateCommit) MB**, GPU Shared = **$($r03.GpuShared) MB**, GPU 3D = **$($r03.Gpu3DMedian)**; Arc Native Volatile (Case 04) Private = **$($r04.PrivateCommit) MB**, GPU Shared = **$($r04.GpuShared) MB**, GPU 3D = **$($r04.Gpu3DMedian)**; Raw Avalonia Border Volatile (Case 06) Private = **$($r06.PrivateCommit) MB**, GPU 3D = **$($r06.Gpu3DMedian)**.")
    }
    if ($r07 -and $r08) {
        [void]$md.AppendLine("- **Zero-Lottie Cross Check (Pure Avalonia Animation)**: Arc Native (Case 07) Private Commit = **$($r07.PrivateCommit) MB** (GPU 3D **$($r07.Gpu3DMedian)**); Raw Avalonia Border (Case 08) Private Commit = **$($r08.PrivateCommit) MB** (GPU 3D **$($r08.Gpu3DMedian)**).")
    }
    if ($r03 -and $r04 -and $r09 -and $r10 -and $r11) {
        [void]$md.AppendLine("- **Skia ${bt}GrResourceCache${bt} Threshold Self-Proof (Case 03 vs 09, Case 04 vs 10, Case 09 vs 11)**:")
        [void]$md.AppendLine("  - Lifting the default ~28 MB cap on **Arc Brush** (Case 03 -> Case 09, ${bt}--skia-cache-mb 128${bt}) raises Skia Cache from **$($r03.SkiaCache)** to **$($r09.SkiaCache)**, Private Commit from **$($r03.PrivateCommit) MB** to **$($r09.PrivateCommit) MB**, and GPU Shared from **$($r03.GpuShared) MB** to **$($r09.GpuShared) MB**.")
        [void]$md.AppendLine("  - Under the **same 128 MB cap**, **Arc Native** (Case 11) uses Skia Cache **$($r11.SkiaCache)**, Private Commit **$($r11.PrivateCommit) MB**, GPU Shared **$($r11.GpuShared) MB**, and GPU 3D **$($r11.Gpu3DMedian)** vs **Arc Brush** (Case 09) Skia Cache **$($r09.SkiaCache)**, Private Commit **$($r09.PrivateCommit) MB**, GPU Shared **$($r09.GpuShared) MB**, and GPU 3D **$($r09.Gpu3DMedian)**.")
        [void]$md.AppendLine("  - Lowering the cap on **Arc Native** (Case 04 -> Case 10, ${bt}--skia-cache-mb 16${bt}) forces per-frame Skia eviction (**$($r04.SkiaCache)** -> **$($r10.SkiaCache)**), dropping Private Commit from **$($r04.PrivateCommit) MB** to **$($r10.PrivateCommit) MB** and GPU Shared from **$($r04.GpuShared) MB** to **$($r10.GpuShared) MB**.")
    }

    [System.IO.File]::WriteAllText($reportPath, $md.ToString(), [System.Text.UTF8Encoding]::new($false))

    # Synchronously flush full formatted table to console BEFORE Read-Host
    Write-Host "`n============================== BENCHMARK SUMMARY ==============================" -ForegroundColor Green
    $tableText = ($summaryRows | Select-Object Id, Case, GcManaged, PrivateCommit, GpuShared, SkiaCache, Gpu3DMedian, CpuMedian | Format-Table -AutoSize | Out-String -Width 280)
    Write-Host $tableText
    Write-Host "Markdown report written to: $reportPath" -ForegroundColor Cyan
    Write-Host "Raw CSV files written to:   $resultsDir" -ForegroundColor Cyan

    if (-not $NoPause) {
        Write-Host ""
        Read-Host "Press Enter to exit"
    }
}
catch {
    Write-Host "`n[ERROR] $($_.Exception.Message)" -ForegroundColor Red
    if (-not $NoPause) {
        Write-Host ""
        Read-Host "An error occurred. Press Enter to exit"
    }
    throw
}
