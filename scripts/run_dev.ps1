# Local dev run with the build-time API_SECRET (x-api-key) injected.
# Usage:  .\scripts\run_dev.ps1                 (default device)
#         .\scripts\run_dev.ps1 -d emulator-5554
# Secrets live in env/secrets.json (git-ignored). Template: env/secrets.example.json
param(
  [string]$SecretsFile = 'env/secrets.json',
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$FlutterArgs
)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

if (-not (Test-Path $SecretsFile)) {
  Write-Host "Missing $SecretsFile - copy env/secrets.example.json to env/secrets.json and set API_SECRET." -ForegroundColor Red
  exit 1
}

flutter run "--dart-define-from-file=$SecretsFile" @FlutterArgs
