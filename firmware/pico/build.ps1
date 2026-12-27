# Builds the firmware. Usage: .\build.ps1 [-Clean] [-Flash]
#   -Clean  starts from an empty build folder
#   -Flash  copies the result to a Pico in BOOTSEL mode (the RPI-RP2 drive)
param([switch]$Clean, [switch]$Flash)

# Native tools write status to stderr, so check $LASTEXITCODE instead of stopping on it.
$ErrorActionPreference = 'Continue'
$tools = Join-Path $env:USERPROFILE 'pico'
$env:PATH = "$tools\ninja;$tools\arm-gcc\bin;$env:PATH"
$build = Join-Path $PSScriptRoot 'build'

if ($Clean -and (Test-Path $build)) { Remove-Item -Recurse -Force $build }
if (-not (Test-Path (Join-Path $build 'build.ninja'))) {
    cmake -S $PSScriptRoot -B $build -G Ninja -DCMAKE_BUILD_TYPE=Release
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
ninja -C $build
if ($LASTEXITCODE) { exit $LASTEXITCODE }

if ($Flash) {
    $drive = Get-Volume | Where-Object FileSystemLabel -in 'RPI-RP2', 'RP2350' | Select-Object -First 1
    if (-not $drive) {
        Write-Error 'No Pico in BOOTSEL mode. Hold BOOTSEL while plugging it in, or run: python tools\dj_tool.py bootsel'
        exit 1
    }
    Copy-Item (Join-Path $build 'dj_pico.uf2') "$($drive.DriveLetter):\"
    Write-Host "Flashed to $($drive.DriveLetter):"
}
