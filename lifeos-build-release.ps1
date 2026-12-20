# LifeOS release APK build - Gemini key googleai.key file theke nebe, porday dekhabe na.
# Project root-e (D:\FLUTTER\PARSONAL\lifeos-main) rekhe chalao:
#   powershell -ExecutionPolicy Bypass -File .\lifeos-build-release.ps1

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

# 1) Eta LifeOS project kina jachai (pubspec.yaml ache kina)
if (-not (Test-Path ".\pubspec.yaml")) {
    Write-Host "pubspec.yaml pawa jayni. Script-ta lifeos-main folder-e rekhe chalao." -ForegroundColor Red
    exit 1
}

# 2) Key file ache kina jachai (key pora hobe, kintu dekhano hobe na)
if (-not (Test-Path ".\googleai.key")) {
    Write-Host "googleai.key file pawa jayni. Key file-ta project root-e rakho." -ForegroundColor Red
    exit 1
}

# 3) Disk-e jayga jachai - age D: drive bhore giye build themechilo
$drive = (Get-Item $PSScriptRoot).PSDrive
$freeGB = [math]::Round($drive.Free / 1GB, 2)
Write-Host "$($drive.Name): drive-e khali jayga: $freeGB GB"
if ($freeGB -lt 4) {
    Write-Host "Jayga kom (4 GB-er niche). Age kichu jayga khali kore abar chalao, nahole build majhkhane theme jete pare." -ForegroundColor Yellow
    exit 1
}

# 4) Key file theke pore variable-e rakha (porday dekhano hoy na)
$key = (Get-Content ".\googleai.key" -Raw).Trim()
if ([string]::IsNullOrWhiteSpace($key)) {
    Write-Host "googleai.key file khali." -ForegroundColor Red
    exit 1
}

# 5) Release build
Write-Host "Build shuru hocche, koyek minute lagte pare..."
flutter build apk --release --dart-define=LIFEOS_GEMINI_KEY=$key
$code = $LASTEXITCODE
$key = $null

# 6) Folafol jachai
$apk = ".\build\app\outputs\flutter-apk\app-release.apk"
if ($code -eq 0 -and (Test-Path $apk)) {
    $sizeMB = [math]::Round((Get-Item $apk).Length / 1MB, 1)
    Write-Host ""
    Write-Host "Build sofol. APK: $apk ($sizeMB MB)" -ForegroundColor Green
    Write-Host "Mone rekho: purono key ZIP-e chole giyechilo, tai notun key baniye puronota batil kore dio."
    explorer.exe (Resolve-Path ".\build\app\outputs\flutter-apk")
} else {
    Write-Host ""
    Write-Host "Build sofol hoyni (exit code $code). Uporer lal error-er sesh ongsho-ta copy kore pathao, dekhe thik kore debo." -ForegroundColor Red
    exit $code
}
