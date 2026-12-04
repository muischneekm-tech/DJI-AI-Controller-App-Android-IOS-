#!/usr/bin/env pwsh
# Laedt die Android-Bauwerkzeuge herunter:
#   - Temurin JDK 17 (AGP 8.x laeuft stabil auf 17)
#   - Gradle 8.11.1
#
# Beides wird nach C:\Users\S.5895\tools\ entpackt. Die Dateien werden
# nur entpackt, nichts aus dem Archiv wird ausgefuehrt.
#
# Aufruf: pwsh tools/install-android-toolchain.ps1

$ErrorActionPreference = 'Stop'

$tools = 'C:\Users\S.5895\tools'
New-Item -ItemType Directory -Force -Path $tools | Out-Null

# --- JDK 17 -----------------------------------------------------------------
$jdkDir = Join-Path $tools 'jdk-17'
if (-not (Test-Path (Join-Path $jdkDir 'bin\java.exe'))) {
    $zip = Join-Path $tools 'jdk17.zip'
    if (-not (Test-Path $zip)) {
        Write-Output 'Lade Temurin JDK 17 ...'
        $url = 'https://api.adoptium.net/v3/binary/latest/17/ga/windows/x64/jdk/hotspot/normal/eclipse'
        Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 1800
    }
    Write-Output 'Entpacke JDK 17 ...'
    $tmp = Join-Path $tools 'jdk17-tmp'
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    $inner = Get-ChildItem $tmp -Directory | Select-Object -First 1
    if (Test-Path $jdkDir) { Remove-Item $jdkDir -Recurse -Force }
    Move-Item $inner.FullName $jdkDir
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
}
Write-Output "JDK 17: $jdkDir"

# --- Gradle -----------------------------------------------------------------
$gradleHome = Join-Path $tools 'gradle-8.11.1'
if (-not (Test-Path (Join-Path $gradleHome 'bin\gradle.bat'))) {
    $zip = Join-Path $tools 'gradle-8.11.1-bin.zip'
    if (-not (Test-Path $zip)) {
        Write-Output 'Lade Gradle 8.11.1 ...'
        Invoke-WebRequest -Uri 'https://services.gradle.org/distributions/gradle-8.11.1-bin.zip' -OutFile $zip -UseBasicParsing -TimeoutSec 1800
    }
    Write-Output 'Entpacke Gradle ...'
    Expand-Archive -Path $zip -DestinationPath $tools -Force
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
}
Write-Output "Gradle: $gradleHome"
Write-Output 'Fertig.'
