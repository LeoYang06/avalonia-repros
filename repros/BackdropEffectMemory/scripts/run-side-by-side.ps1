param(
    [ValidateSet("Release", "Debug")]
    [string]$Configuration = "Release",
    [ValidateSet("raw-none", "raw-native", "arc-brush", "arc-native")]
    [string]$LeftMode = "arc-brush",
    [ValidateSet("raw-none", "raw-native", "arc-brush", "arc-native")]
    [string]$RightMode = "raw-native",
    [ValidateSet("lottie", "avalonia")]
    [string]$Backdrop = "lottie",
    [ValidateSet("dark", "light")]
    [string]$Theme = "dark",
    [switch]$Live,
    [switch]$NoBuild,
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$projectPath = Join-Path $repoRoot "BackdropEffectMemory.Repro.csproj"

if (-not $NoBuild) {
    Get-Process -Name "BackdropEffectMemory.Repro" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Write-Host "[1/2] Building BackdropEffectMemory.Repro ($Configuration)..." -ForegroundColor Cyan
    dotnet build $projectPath -c $Configuration -v minimal
    if ($LASTEXITCODE -ne 0) {
        throw "Build failed with exit code $LASTEXITCODE"
    }
}

$exePath = Join-Path $repoRoot "bin\$Configuration\net10.0\win-x64\BackdropEffectMemory.Repro.exe"
if (-not (Test-Path $exePath)) {
    throw "Executable not found at: $exePath"
}

$liveStr = if ($Live) { "true" } else { "false" }

Write-Host "[2/2] Launching side-by-side comparison processes..." -ForegroundColor Green
$leftProc = Start-Process -FilePath $exePath -ArgumentList @("--mode", $LeftMode, "--backdrop", $Backdrop, "--theme", $Theme, "--live", $liveStr, "--x", "80", "--y", "120") -PassThru
$rightProc = Start-Process -FilePath $exePath -ArgumentList @("--mode", $RightMode, "--backdrop", $Backdrop, "--theme", $Theme, "--live", $liveStr, "--x", "830", "--y", "120") -PassThru

Write-Host "  [LEFT ] Mode=$LeftMode  PID=$($leftProc.Id)" -ForegroundColor Cyan
Write-Host "  [RIGHT] Mode=$RightMode PID=$($rightProc.Id)" -ForegroundColor Magenta
Write-Host "Open Task Manager -> Details / Processes and compare CPU, GPU 3D, and Memory by PID." -ForegroundColor Yellow

if (-not $NoPause) {
    Write-Host ""
    Read-Host "Press Enter to exit this launcher (the two windows will stay open)"
}
