param(
    [ValidateSet("Release", "Debug")]
    [string]$Configuration = "Release",
    [ValidateSet("dark", "light")]
    [string]$Theme = "dark",
    [int]$WarmupSeconds = 8,
    [int]$SampleSeconds = 25,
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
    if (-not (Test-Path $exePath)) {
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
            Name     = "Control: Lottie Only (No Blur)"
            Backdrop = "lottie"
            Overlay  = "Plain Border (No BackdropEffect)"
            Cache    = "N/A"
            Purpose  = "Baseline cost of 60fps Skottie Lottie + OpacityMask without any blur effect"
            Mode     = "raw-none"
            Live     = "false"
            File     = "01_control_lottie_no_blur.csv"
        },
        @{
            Id       = "02"
            Name     = "TKCode.Arc Brush (Lottie, IsLive=True)"
            Backdrop = "lottie"
            Overlay  = "TKCode.Arc GlassSegmented (Brush + Source)"
            Cache    = "VisualBrush + BlurEffect"
            Purpose  = "Legacy TKCode.Arc VisualBrush pipeline (redraws blurred copy every frame)"
            Mode     = "arc-brush"
            Live     = "true"
            File     = "02_arc_brush_lottie.csv"
        },
        @{
            Id       = "03"
            Name     = "TKCode.Arc Native (Lottie, Volatile)"
            Backdrop = "lottie"
            Overlay  = "TKCode.Arc GlassSegmented (Native)"
            Cache    = "VolatileBackdropEffectCache"
            Purpose  = "TKCode.Arc Native mode with IsLive=True (uses Volatile cache)"
            Mode     = "arc-native"
            Live     = "true"
            File     = "03_arc_native_lottie_volatile.csv"
        },
        @{
            Id       = "04"
            Name     = "TKCode.Arc Native (Lottie, Retained)"
            Backdrop = "lottie"
            Overlay  = "TKCode.Arc GlassSegmented (Native)"
            Cache    = "Default Retained (null)"
            Purpose  = "TKCode.Arc Native mode with IsLive=False (uses Avalonia default Retained cache)"
            Mode     = "arc-native"
            Live     = "false"
            File     = "04_arc_native_lottie_retained.csv"
        },
        @{
            Id       = "05"
            Name     = "Raw Avalonia Border (Lottie, Volatile)"
            Backdrop = "lottie"
            Overlay  = "Raw <Border BackdropEffect='blur(22)' />"
            Cache    = "VolatileBackdropEffectCache"
            Purpose  = "Zero TKCode.Arc: isolates Avalonia 12.2 BackdropEffect + Volatile over Lottie"
            Mode     = "raw-native"
            Live     = "true"
            File     = "05_raw_border_lottie_volatile.csv"
        },
        @{
            Id       = "06"
            Name     = "Raw Avalonia Border (Lottie, Retained)"
            Backdrop = "lottie"
            Overlay  = "Raw <Border BackdropEffect='blur(22)' />"
            Cache    = "Default Retained (null)"
            Purpose  = "Zero TKCode.Arc: isolates Avalonia 12.2 BackdropEffect + Retained over Lottie"
            Mode     = "raw-native"
            Live     = "false"
            File     = "06_raw_border_lottie_retained.csv"
        },
        @{
            Id       = "07"
            Name     = "Raw Avalonia Border (Pure Anim, Retained)"
            Backdrop = "avalonia"
            Overlay  = "Raw <Border BackdropEffect='blur(22)' />"
            Cache    = "Default Retained (null)"
            Purpose  = "Zero TKCode.Arc AND zero Skottie: pure Avalonia 60fps gradient animation"
            Mode     = "raw-native"
            Live     = "false"
            File     = "07_raw_border_pure_anim_retained.csv"
        }
    )

    $summaryRows = @()
    $dpiScaleDetected = "unknown"

    for ($idx = 0; $idx -lt $cases.Count; $idx++) {
        $c = $cases[$idx]
        $csvPath = Join-Path $resultsDir $c.File
        if (-not $ReportOnly) {
            if (Test-Path $csvPath) { Remove-Item $csvPath -Force }

            Write-Host ("[{0}/{1}] Running: {2} (warmup {3}s + sample {4}s)..." -f ($idx + 1), $cases.Count, $c.Name, $WarmupSeconds, $SampleSeconds) -ForegroundColor Yellow

            $proc = Start-Process -FilePath $exePath -ArgumentList @(
                "--mode", $c.Mode,
                "--backdrop", $c.Backdrop,
                "--theme", $Theme,
                "--live", $c.Live,
                "--x", "120",
                "--y", "120",
                "--warmup-seconds", "$WarmupSeconds",
                "--sample-seconds", "$SampleSeconds",
                "--output", $csvPath
            ) -PassThru -Wait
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

        $gpuSharedStats = Get-Stats $gpuSharedVals
        $gpu3dStats = Get-Stats $gpu3dVals
        $cpuStats = Get-Stats $cpuVals

        $row = [PSCustomObject]@{
            Id             = $c.Id
            Case           = $c.Name
            Backdrop       = $c.Backdrop
            Overlay        = $c.Overlay
            Cache          = $c.Cache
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
            GpuSharedDelta = if ($gpuSharedStats) { $gpuSharedStats.Delta } else { $null }
            Gpu3DValue     = if ($gpu3dStats) { $gpu3dStats.Median } else { $null }
        }
        $summaryRows += $row

        Write-Host ("       -> GC: {0} MB | Private: {1} MB | GPU Shared: {2} MB | GPU 3D: {3} | CPU: {4}" -f $row.GcManaged, $row.PrivateCommit, $row.GpuShared, $row.Gpu3DMedian, $row.CpuMedian) -ForegroundColor Gray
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
    [void]$md.AppendLine("## 2. Test Case Matrix")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("| # | Case | Backdrop | Foreground Overlay | Cache Mode | What It Isolates |")
    [void]$md.AppendLine("| --- | --- | --- | --- | --- | --- |")
    foreach ($r in $summaryRows) {
        [void]$md.AppendLine("| $($r.Id) | $($r.Case) | ${bt}$($r.Backdrop)${bt} | $($r.Overlay) | $($r.Cache) | $($r.Purpose) |")
    }
    [void]$md.AppendLine("")
    [void]$md.AppendLine("## 3. Measured Resource Usage (Memory in MB, ${bt}min~max (d=max-min)${bt})")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("| # | Case | GC Managed (${bt}GC.GetTotalMemory${bt}) | Private Commit (${bt}PrivateUsage${bt}) | Working Set (${bt}WorkingSetSize${bt}) | GPU Shared (${bt}PDH Shared Usage${bt}) | GPU 3D (Median) | CPU (Median) | GC Gen0/1/2 | Raw CSV |")
    [void]$md.AppendLine("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")

    foreach ($r in $summaryRows) {
        [void]$md.AppendLine("| $($r.Id) | $($r.Case) | $($r.GcManaged) | **$($r.PrivateCommit)** | $($r.WorkingSet) | **$($r.GpuShared)** | $($r.Gpu3DMedian) | $($r.CpuMedian) | $($r.GcGen012) | [CSV](results/$($r.CsvFile)) |")
    }

    # Dynamically compute factual observations from this run's actual numbers
    $maxGcDelta = ($summaryRows | Measure-Object -Property GcDelta -Maximum).Maximum
    $brushRow = $summaryRows | Where-Object { $_.Id -eq "02" } | Select-Object -First 1
    $arcNativeVol = $summaryRows | Where-Object { $_.Id -eq "03" } | Select-Object -First 1
    $rawVol = $summaryRows | Where-Object { $_.Id -eq "05" } | Select-Object -First 1
    $rawRet = $summaryRows | Where-Object { $_.Id -eq "06" } | Select-Object -First 1
    $pureAnim = $summaryRows | Where-Object { $_.Id -eq "07" } | Select-Object -First 1

    [void]$md.AppendLine("")
    [void]$md.AppendLine("## 4. Automated Summary of This Run")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("- **Managed Heap Stability**: Across all 7 cases, ${bt}GC.GetTotalMemory(false)${bt} peak-to-peak delta never exceeded **$([Math]::Round($maxGcDelta, 1)) MB**, confirming that large memory swings are unmanaged rather than .NET managed heap leaks.")
    if ($brushRow -and $arcNativeVol) {
        [void]$md.AppendLine("- **TKCode.Arc Brush vs Native (Lottie)**: Brush Private Commit delta = **$([Math]::Round($brushRow.PrivDelta, 1)) MB** (GPU 3D median **$($brushRow.Gpu3DMedian)**); Native Volatile Private Commit delta = **$([Math]::Round($arcNativeVol.PrivDelta, 1)) MB** (GPU 3D median **$($arcNativeVol.Gpu3DMedian)**).")
    }
    if ($rawVol -and $rawRet) {
        [void]$md.AppendLine("- **Zero TKCode.Arc (Raw Avalonia Border over Lottie)**: Volatile Private Commit delta = **$([Math]::Round($rawVol.PrivDelta, 1)) MB** (GPU Shared delta **$(if ($null -ne $rawVol.GpuSharedDelta) { [Math]::Round($rawVol.GpuSharedDelta, 1).ToString() + ' MB' } else { 'N/A' })**); Retained Private Commit delta = **$([Math]::Round($rawRet.PrivDelta, 1)) MB** (GPU Shared delta **$(if ($null -ne $rawRet.GpuSharedDelta) { [Math]::Round($rawRet.GpuSharedDelta, 1).ToString() + ' MB' } else { 'N/A' })**).")
    }
    if ($pureAnim) {
        [void]$md.AppendLine("- **Zero TKCode.Arc & Zero Skottie (Pure Avalonia Animation)**: Private Commit delta = **$([Math]::Round($pureAnim.PrivDelta, 1)) MB**, GPU Shared delta = **$(if ($null -ne $pureAnim.GpuSharedDelta) { [Math]::Round($pureAnim.GpuSharedDelta, 1).ToString() + ' MB' } else { 'N/A' })**, GPU 3D median = **$($pureAnim.Gpu3DMedian)**.")
    }

    [System.IO.File]::WriteAllText($reportPath, $md.ToString(), [System.Text.UTF8Encoding]::new($false))

    # Synchronously flush full formatted table to console BEFORE Read-Host
    Write-Host "`n============================== BENCHMARK SUMMARY ==============================" -ForegroundColor Green
    $tableText = ($summaryRows | Select-Object Id, Case, GcManaged, PrivateCommit, WorkingSet, GpuShared, Gpu3DMedian, CpuMedian | Format-Table -AutoSize | Out-String -Width 260)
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
