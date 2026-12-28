@'
param(
  [Parameter(Mandatory = $true)][string]$InputPath,
  [string]$OutputPath
)

if (-not (Test-Path -Path $InputPath)) {
  Write-Error "File not found: $InputPath"
  exit 1
}
if (-not $OutputPath) {
  $OutputPath = [System.IO.Path]::ChangeExtension($InputPath, ".deduped.json")
}

function Normalize-Term([string]$s) {
  if ([string]::IsNullOrWhiteSpace($s)) { return "" }
  $k = [System.Net.WebUtility]::HtmlDecode($s).ToLowerInvariant()
  $k = $k -replace '[^a-z0-9]+', '-'
  return $k.Trim('-')
}

$raw = Get-Content -Path $InputPath -Raw -Encoding UTF8 | ConvertFrom-Json
$feed = $raw.feed
if ($null -eq $feed) {
  Write-Error "Expected a 'feed' property on $InputPath"
  exit 1
}

$seen = @{}
$removed = @()

function Process-Entry($item, $keyHint) {
  $term = if ($item.PSObject.Properties.Name -contains "term") { $item.term } else { $keyHint }
  $key = Normalize-Term $term
  if (-not $key) { return $item }

  $defText = ""
  foreach ($p in @("definition", "description", "text", "summary")) {
    if ($item.PSObject.Properties.Name -contains $p -and $item.$p) {
      $defText = [string]$item.$p
      break
    }
  }

  if (-not $script:seen.ContainsKey($key)) {
    $script:seen[$key] = $defText.Length
    return $item
  }

  $script:removed += $term
  if ($defText.Length -gt ($script:seen[$key] + 40)) {
    $script:seen[$key] = $defText.Length
    return $item
  }
  return $null
}

if ($feed -is [System.Collections.IEnumerable] -and -not ($feed -is [string]) -and -not ($feed -is [PSCustomObject])) {
  $kept = @()
  foreach ($entry in $feed) {
    $res = Process-Entry $entry ""
    if ($null -ne $res) { $kept += $res }
  }
  $raw.feed = @($kept)
} else {
  $ordered = [ordered]@{}
  foreach ($prop in $feed.PSObject.Properties.Name) {
    $res = Process-Entry $feed.$prop $prop
    if ($null -ne $res) { $ordered[$prop] = $res }
  }
  $raw.feed = [PSCustomObject]$ordered
}

$raw | ConvertTo-Json -Depth 15 | Set-Content -Path $OutputPath -Encoding UTF8
Write-Host "Unique terms seen: $($seen.Count) | Removed duplicates: $($removed.Count)"
if ($removed.Count -gt 0) { Write-Host "Removed: $($removed -join ', ')" }
'@ | Set-Content -Path ".\scripts\dedupe-glossary-feed.ps1" -Encoding UTF8

pwsh.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\dedupe-glossary-feed.ps1 -InputPath ".\Gemini-post-editor-main-main\Gemini-post-editor-main\glossary-data.json"
