<#
.SYNOPSIS
  Batch-tests Google Search Console "Redirect error" URLs as Googlebot Smartphone.
.EXAMPLE
  .\test-gsc-redirects.ps1 -InputFile ".\Table.csv"
  .\test-gsc-redirects.ps1 -InputFile ".\urls.txt" -CheckCanonical
#>

param(
    [Parameter(Mandatory = $false)]
    [string]$InputFile = ".\Table.csv",

    [Parameter(Mandatory = $false)]
    [string]$OutputCsv = ".\gsc-redirect-audit.csv",

    [Parameter(Mandatory = $false)]
    [int]$MaxRedirs = 6,

    [Parameter(Mandatory = $false)]
    [int]$DelayMs = 250,

    [switch]$CheckCanonical
)

if (-not (Test-Path $InputFile)) {
    Write-Host "ERROR: Input file not found: $InputFile" -ForegroundColor Red
    exit 1
}

# Load URLs from either a GSC CSV export (Table.csv) or a plain-text list
$urls = @()
if ($InputFile -match '\.csv$') {
    $rows = Import-Csv -Path $InputFile
    $urlColumn = ($rows | Get-Member -MemberType NoteProperty | Select-Object -First 1).Name
    if ($rows[0].PSObject.Properties.Name -contains "URL") { $urlColumn = "URL" }
    $urls = $rows | ForEach-Object { $_.$urlColumn.Trim() } | Where-Object { $_ -match '^https?://' }
}
else {
    $urls = Get-Content -Path $InputFile | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^https?://' }
}

if ($urls.Count -eq 0) {
    Write-Host "No valid http/https URLs found in $InputFile." -ForegroundColor Yellow
    exit 0
}

$googlebotUA = "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)"
$results = [System.Collections.Generic.List[object]]::new()

Write-Host "Testing $($urls.Count) URL(s) as Googlebot Smartphone..." -ForegroundColor Cyan
Write-Host ("-" * 70)

$i = 0
foreach ($url in $urls) {
    $i++
    $raw = & curl.exe -s -I -L --max-redirs $MaxRedirs --connect-timeout 10 -A $googlebotUA $url 2>&1
    $exitCode = $LASTEXITCODE

    $codes = @()
    $locations = @()

    foreach ($line in $raw) {
        $text = "$line".Trim()
        if ($text -match '^HTTP/\S+\s+(\d{3})') {
            $codes += [int]$Matches[1]
        }
        elseif ($text -match '^location:\s*(.+)$') {
            $locations += $Matches[1].Trim()
        }
    }

    $hopCount = $locations.Count
    $finalCode = if ($codes.Count -gt 0) { $codes[-1] } else { 0 }
    $finalUrl = if ($locations.Count -gt 0) { $locations[-1] } else { $url }
    $chain = ($codes -join " -> ")

    # Classify verdict
    $verdict = ""
    $color = "White"

    if ($exitCode -eq 47 -or $hopCount -ge $MaxRedirs) {
        $verdict = "FAIL - REDIRECT LOOP"
        $color = "Red"
    }
    elseif ($exitCode -ne 0 -or $finalCode -eq 0) {
        $verdict = "FAIL - CURL ERROR ($exitCode)"
        $color = "Red"
    }
    elseif ($finalCode -ge 400) {
        $verdict = "FAIL - HTTP $finalCode"
        $color = "Red"
    }
    elseif ($hopCount -eq 0 -and $finalCode -eq 200) {
        $verdict = "OK - DIRECT 200"
        $color = "Green"
    }
    elseif ($hopCount -eq 1 -and $finalCode -eq 200 -and ($finalUrl -eq "$url?m=1" -or $finalUrl -eq "$url&m=1")) {
        $verdict = "OK - BLOGGER ?m=1 FALSE ALARM"
        $color = "Green"
    }
    elseif ($hopCount -eq 1 -and $finalCode -eq 200) {
        $verdict = "WARN - REDIRECTS TO DIFFERENT URL"
        $color = "Yellow"
    }
    elseif ($hopCount -gt 1 -and $finalCode -eq 200) {
        $verdict = "WARN - EXTRA HOPS ($hopCount)"
        $color = "Yellow"
    }
    else {
        $verdict = "WARN - CHECK MANUALLY ($chain)"
        $color = "Yellow"
    }

    # Optional canonical check on the final destination
    $canonicalStatus = "Skipped"
    if ($CheckCanonical -and $finalCode -eq 200) {
        $html = & curl.exe -s --connect-timeout 10 -A $googlebotUA $finalUrl
        if ($html -match "<link[^>]+rel=[`"']canonical[`"'][^>]+href=[`"']([^`"']+)[`"']" -or
            $html -match "<link[^>]+href=[`"']([^`"']+)[`"'][^>]+rel=[`"']canonical[`"']") {
            $canonUrl = $Matches[1].Trim()
            if ($canonUrl -eq ($url -replace '\?m=1$', '')) {
                $canonicalStatus = "OK ($canonUrl)"
            }
            else {
                $canonicalStatus = "MISMATCH ($canonUrl)"
                if ($verdict -like "OK*") { $verdict = "WARN - CANONICAL MISMATCH"; $color = "Yellow" }
            }
        }
        else {
            $canonicalStatus = "MISSING"
            if ($verdict -like "OK*") { $verdict = "WARN - MISSING CANONICAL"; $color = "Yellow" }
        }
    }

    Write-Host ("[{0}/{1}] {2} | {3}" -f $i, $urls.Count, $verdict, $url) -ForegroundColor $color
    if ($verdict -notlike "OK*") {
        Write-Host ("       Chain: {0} | Final: {1}" -f $chain, $finalUrl) -ForegroundColor DarkGray
    }

    $results.Add([PSCustomObject]@{
            SourceUrl      = $url
            Verdict        = $verdict
            StatusChain    = $chain
            HopCount       = $hopCount
            FinalCode      = $finalCode
            FinalUrl       = $finalUrl
            CanonicalCheck = $canonicalStatus
        })

    if ($DelayMs -gt 0 -and $i -lt $urls.Count) {
        Start-Sleep -Milliseconds $DelayMs
    }
}

$results | Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8

# Print summary
$okCount = ($results | Where-Object { $_.Verdict -like "OK*" }).Count
$warnCount = ($results | Where-Object { $_.Verdict -like "WARN*" }).Count
$failCount = ($results | Where-Object { $_.Verdict -like "FAIL*" }).Count

Write-Host ("-" * 70)
Write-Host "Audit Complete: $okCount OK | $warnCount WARN | $failCount FAIL" -ForegroundColor Cyan
Write-Host "Full report saved to: $OutputCsv" -ForegroundColor Cyan
