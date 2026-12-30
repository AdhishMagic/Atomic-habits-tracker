param([Parameter(Mandatory)][string]$Directory, [switch]$Publish)
$ErrorActionPreference = 'Stop'
$tag = 'v1.6.0-cloudflare'
$files = @('AtomicHabit-Android-Cloudflare-v1.6.apk','AtomicHabit-Windows-Cloudflare-Setup-x64.exe','AtomicHabit-Windows-Cloudflare-x64.exe','SHA256SUMS.txt')
$credential = "protocol=https`nhost=github.com`n`n" | git credential fill 2>$null
$values = @{}
foreach ($line in $credential) { $pair = $line -split '=',2; if ($pair.Count -eq 2) { $values[$pair[0]] = $pair[1] } }
if (!$values.password) { throw 'GitHub credential unavailable.' }
$headers = @{ Authorization = "Bearer $($values.password)"; 'User-Agent' = 'AtomicHabit-Release'; Accept = 'application/vnd.github+json' }
$api = 'https://api.github.com/repos/AdhishMagic/Atomic-habits-tracker'
$release = @(Invoke-RestMethod -Uri "$api/releases?per_page=100" -Headers $headers | Where-Object tag_name -eq $tag) | Select-Object -First 1
if (!$release) {
  $body = @{tag_name=$tag; target_commitish='main'; name='Atomic Habit 1.6 Cloudflare'; draft=$true; body='Cloudflare connected Android and Windows apps. Windows builds are unsigned.'} | ConvertTo-Json
  $release = Invoke-RestMethod -Method Post -Uri "$api/releases" -Headers $headers -ContentType 'application/json' -Body $body
}
foreach ($file in $files) {
  $path = Join-Path $Directory $file
  if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing release file: $file" }
  if ($release.assets.name -contains $file) { Write-Output "Already uploaded: $file"; continue }
  $upload = ($release.upload_url -split '\{')[0] + '?name=' + [uri]::EscapeDataString($file)
  Invoke-RestMethod -Method Post -Uri $upload -Headers $headers -ContentType 'application/octet-stream' -InFile $path | Out-Null
  Write-Output "Uploaded: $file"
}
if ($Publish -and $release.draft) {
  Invoke-RestMethod -Method Patch -Uri "$api/releases/$($release.id)" -Headers $headers -ContentType 'application/json' -Body '{"draft":false}' | Out-Null
  Write-Output 'Published release.'
}
Remove-Variable credential,values,headers -ErrorAction SilentlyContinue
