$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$env:GOOS='windows'
$env:GOARCH='amd64'
$env:CGO_ENABLED='0'
$Deliver = Join-Path $Root 'deliver'
New-Item -ItemType Directory -Force $Deliver | Out-Null
Push-Location (Join-Path $Root 'windows')
try {
  go build -buildvcs=false -trimpath -ldflags="-H windowsgui -s -w" -o (Join-Path $Deliver 'AtomicHabit-Windows-custom-x64.exe') .
  if ($LASTEXITCODE -ne 0) { throw "Desktop build failed." }
} finally { Pop-Location }
Copy-Item (Join-Path $Deliver 'AtomicHabit-Windows-custom-x64.exe') (Join-Path $Root 'setup/AtomicHabit.exe') -Force
Push-Location (Join-Path $Root 'setup')
try {
  go build -buildvcs=false -trimpath -ldflags="-H windowsgui -s -w" -o (Join-Path $Deliver 'AtomicHabit-Windows-custom-Setup-x64.exe') .
  if ($LASTEXITCODE -ne 0) { throw "Installer build failed." }
} finally { Pop-Location }
Write-Host "Built desktop app and installer in $Deliver (unsigned personal builds)."
