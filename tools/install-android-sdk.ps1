# Installiert die Android-SDK-Komponenten fuer den Build.
# Schreibt das komplette sdkmanager-Log nach logs/sdkmanager.log, damit
# Fehler nicht im Nichts verschwinden.
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
$jdk = 'C:\Users\S.5895\tools\jdk\jdk-17'
$env:JAVA_HOME = $jdk
$env:ANDROID_HOME = $sdk
$env:ANDROID_SDK_ROOT = $sdk

$logDir = Join-Path $root 'logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir 'sdkmanager.log'

$sm = Join-Path $sdk 'cmdline-tools\latest\bin\sdkmanager.bat'
if (-not (Test-Path $sm)) { throw "sdkmanager fehlt: $sm" }

$packages = @('platform-tools', 'platforms;android-34', 'build-tools;34.0.0')
Write-Host "=== Installiere: $($packages -join ', ') ==="
& $sm --sdk_root="$sdk" @packages *>&1 | Tee-Object -FilePath $log | Out-Null
Write-Host "sdkmanager exit=$LASTEXITCODE"

Write-Host "=== Installierte Pakete ==="
& $sm --sdk_root="$sdk" --list_installed *>&1 | Tee-Object -FilePath "$log.list" | Out-Null
Get-Content "$log.list" | Where-Object { $_ -match 'platforms;|build-tools;|platform-tools' }

Write-Host "=== Verzeichnispruefung ==="
foreach ($d in @('platform-tools', 'platforms\android-34', 'build-tools\34.0.0')) {
  $p = Join-Path $sdk $d
  Write-Host ("{0,-26} {1}" -f $d, (Test-Path $p))
}
