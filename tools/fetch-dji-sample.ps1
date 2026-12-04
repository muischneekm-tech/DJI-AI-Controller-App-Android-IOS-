#!/usr/bin/env pwsh
# Laedt einzelne Dateien aus DJIs offiziellem Android-Sample herunter.
#
# Zweck: die Dateien dienen als Referenz fuer die exakte API-Nutzung
# (DJICodecManager, VideoFeedView, ...). Sie werden nur gelesen, nie
# ausgefuehrt.
#
# Aufruf:
#   pwsh tools/fetch-dji-sample.ps1 <zielordner>

param(
    [Parameter(Mandatory = $true)][string]$OutDir
)

$ErrorActionPreference = 'Continue'

$base = 'https://raw.githubusercontent.com/dji-sdk/Mobile-SDK-Android/master/'
$files = @(
    'Sample Code/app/build.gradle',
    'Sample Code/build.gradle',
    'Sample Code/gradle.properties',
    'Sample Code/app/src/main/AndroidManifest.xml',
    'Sample Code/app/src/main/java/com/dji/sdk/sample/internal/utils/VideoFeedView.java',
    'Sample Code/app/src/main/java/com/dji/sdk/sample/internal/controller/DJISampleApplication.java',
    'Sample Code/app/src/main/java/com/dji/sdk/sample/internal/view/BaseFpvView.java',
    'Sample Code/app/src/main/java/com/dji/sdk/sample/demo/flightcontroller/VirtualStickView.java',
    'Sample Code/app/src/main/java/com/dji/sdk/sample/demo/camera/SetGetISOView.java',
    'Sample Code/app/src/main/java/com/dji/sdk/sample/demo/gimbal/MoveGimbalWithSpeedView.java'
)

if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Force -Path $OutDir | Out-Null }

foreach ($f in $files) {
    $url = $base + ($f -replace ' ', '%20')
    $target = Join-Path $OutDir ($f -replace '[\\/]', '__')
    try {
        Invoke-WebRequest -Uri $url -OutFile $target -UseBasicParsing -TimeoutSec 60
        "OK   $f"
    } catch {
        "FEHLER $f : $($_.Exception.Message)"
    }
}
