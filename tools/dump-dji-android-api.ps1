#!/usr/bin/env pwsh
# Dumppt die oeffentliche API des DJI-Android-SDK (Maven-Artefakt
# dji-sdk-provided-4.18.jar) mit javap in Textdateien.
#
# Der Pfad zum JAR wird als Argument uebergeben - das Skript laeuft nie
# aus dem Archiv heraus und fuehrt keinen Code daraus aus. Es wird nur
# gelesen (javap disassembliert, es startet nichts).
#
# Aufruf:
#   pwsh tools/dump-dji-android-api.ps1 <pfad-zum-jar> <ausgabeordner>

param(
    [Parameter(Mandatory = $true)][string]$JarPath,
    [Parameter(Mandatory = $true)][string]$OutDir
)

$ErrorActionPreference = 'Continue'

if (-not (Test-Path $JarPath)) { throw "JAR nicht gefunden: $JarPath" }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Force -Path $OutDir | Out-Null }

$classes = @(
    'dji.sdk.sdkmanager.DJISDKManager',
    'dji.sdk.base.BaseProduct',
    'dji.sdk.products.Aircraft',
    'dji.sdk.camera.Camera',
    'dji.sdk.camera.VideoFeeder',
    'dji.sdk.gimbal.Gimbal',
    'dji.sdk.flightcontroller.FlightController',
    'dji.common.camera.SettingsDefinitions',
    'dji.common.camera.WhiteBalance',
    'dji.common.camera.ResolutionAndFrameRate',
    'dji.common.gimbal.GimbalMode',
    'dji.common.gimbal.RotationMode',
    'dji.common.gimbal.Rotation',
    'dji.common.gimbal.GimbalState',
    'dji.common.gimbal.Attitude',
    'dji.common.flightcontroller.virtualstick.FlightControlData',
    'dji.common.flightcontroller.virtualstick.VerticalControlMode',
    'dji.common.flightcontroller.virtualstick.RollPitchControlMode',
    'dji.common.flightcontroller.virtualstick.YawControlMode',
    'dji.common.flightcontroller.FlightControllerState'
)

foreach ($c in $classes) {
    $safe = $c -replace '\.', '_'
    $out = Join-Path $OutDir "$safe.txt"
    # javap meldet fehlende Klassen auf stderr; die Meldung wird bewusst
    # verworfen, damit der Durchlauf weiterlaeuft.
    (& javap -cp $JarPath -public $c 2>$null) | Set-Content -Path $out -Encoding utf8
    if (-not (Test-Path $out) -or (Get-Item $out).Length -eq 0) {
        "FEHLT: $c"
    }
}
"Fertig: $OutDir"
