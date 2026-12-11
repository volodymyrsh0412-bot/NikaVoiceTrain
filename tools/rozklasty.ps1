param([string]$New, [string]$Golosy, [switch]$Move)
# Puts the files of one fetched voice into golosy\<voice> (uk, ru, en), so the next voice does not erase it.
$ErrorActionPreference = 'Continue'
if (-not (Test-Path -LiteralPath $New)) { exit 0 }
New-Item -ItemType Directory -Force -Path $Golosy | Out-Null
$v = ''
$d = Get-ChildItem -LiteralPath $New -Recurse -Filter 'done.json' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($d) { try { $v = (Get-Content -LiteralPath $d.FullName -Raw | ConvertFrom-Json).voice } catch { $v = '' } }
if (-not $v) {
    $o = Get-ChildItem -LiteralPath $New -Recurse -Filter 'nika-*.onnx' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($o) { $v = $o.BaseName.Substring(5) }
}
$stan = Get-ChildItem -LiteralPath $New -Recurse -Filter 'STAN.txt' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($stan) { Copy-Item -LiteralPath $stan.FullName -Destination (Join-Path $Golosy 'STAN.txt') -Force }
$files = @(Get-ChildItem -LiteralPath $New -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'STAN.txt' })
if ($files.Count -gt 0) {
    $t = if ($v) { Join-Path $Golosy $v } else { Join-Path $Golosy 'inshe' }
    New-Item -ItemType Directory -Force -Path $t | Out-Null
    foreach ($f in $files) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $t $f.Name) -Force }
    Write-Output ('Voice ' + $v + ': ' + $files.Count + ' files -> ' + $t)
}
if ($Move) { Remove-Item -LiteralPath $New -Recurse -Force -ErrorAction SilentlyContinue }
