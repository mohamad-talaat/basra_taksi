# Release build for Google Play with the API_SECRET (x-api-key) injected at build time.
#
#   .\scripts\build_release.ps1                 -> Play App Bundle (.aab)
#   .\scripts\build_release.ps1 -Target apk     -> APK
#
# Equivalent raw command (what this script runs):
#   flutter build appbundle --release --dart-define-from-file=env/secrets.json
#
# Safety: refuses to build when the secret is missing/placeholder, and after the
# build checks that the secret is really embedded in every libapp.so of the
# artifact (an empty-key build would get 401 from every API call).
param(
  [ValidateSet('appbundle', 'apk')][string]$Target = 'appbundle',
  [string]$SecretsFile = 'env/secrets.json',
  [string[]]$FlutterArgs = @()
)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

function Fail([string]$msg) { Write-Host "ERROR: $msg" -ForegroundColor Red; exit 1 }

if (-not (Test-Path $SecretsFile)) {
  Fail "Missing $SecretsFile. Copy env/secrets.example.json to env/secrets.json and set the real API_SECRET."
}
try { $cfg = Get-Content $SecretsFile -Raw | ConvertFrom-Json } catch { Fail "$SecretsFile is not valid JSON." }

$secret = "$($cfg.API_SECRET)".Trim()
if ($secret.Length -lt 16 -or $secret -match 'REPLACE|CHANGE_ME|example|your_') {
  Fail "API_SECRET in $SecretsFile is missing, a placeholder, or shorter than 16 chars."
}
if ($cfg.ENV -and "$($cfg.ENV)" -ne 'prod') { Fail "ENV in $SecretsFile must be 'prod' (or omitted) for a release build." }
if ($cfg.VPS_URL -and "$($cfg.VPS_URL)" -notmatch '^https://') { Fail "VPS_URL in $SecretsFile must be https://." }

Write-Host "Building $Target (release) with API_SECRET from $SecretsFile ..." -ForegroundColor Cyan
flutter build $Target --release "--dart-define-from-file=$SecretsFile" @FlutterArgs
if ($LASTEXITCODE -ne 0) { Fail 'flutter build failed.' }

$artifact = if ($Target -eq 'apk') { 'build/app/outputs/flutter-apk/app-release.apk' } else { 'build/app/outputs/bundle/release/app-release.aab' }
if (-not (Test-Path $artifact)) { Fail "Artifact not found: $artifact" }

Add-Type -AssemblyName System.IO.Compression.FileSystem
$latin1 = [Text.Encoding]::GetEncoding('ISO-8859-1')
$zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path $artifact).Path)
$libs = 0
$missing = @()
try {
  foreach ($e in $zip.Entries) {
    if ($e.FullName -notmatch '(^|/)lib/[^/]+/libapp\.so$') { continue }
    $libs++
    $ms = New-Object IO.MemoryStream
    $s = $e.Open(); $s.CopyTo($ms); $s.Dispose()
    $text = $latin1.GetString($ms.ToArray())
    if ($text.IndexOf($secret, [StringComparison]::Ordinal) -lt 0) { $missing += $e.FullName }
  }
} finally { $zip.Dispose() }

if ($libs -eq 0) { Fail "No libapp.so found inside $artifact - cannot verify the API key is embedded." }
if ($missing.Count -gt 0) { Fail "API_SECRET NOT embedded in: $($missing -join ', '). Do NOT upload this build." }

Write-Host "OK: API_SECRET embedded in $libs libapp.so file(s)." -ForegroundColor Green
Write-Host "Artifact: $((Resolve-Path $artifact).Path)" -ForegroundColor Green
