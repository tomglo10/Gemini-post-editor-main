param(
    [Parameter(Mandatory = $true)]
    [string]$InputFile,

    [Parameter(Mandatory = $false)]
    [string]$ExpectedUrl = ""
)

if (-not (Test-Path -LiteralPath $InputFile)) {
    Write-Host "FAIL: File not found: $InputFile" -ForegroundColor Red
    exit 1
}

$raw = Get-Content -LiteralPath $InputFile -Raw -Encoding UTF8
$scriptMatches = [regex]::Matches($raw, '(?is)<script[^>]*type=["'']application/ld\+json["''][^>]*>(.*?)</script>')
if ($scriptMatches.Count -eq 0) {
    Write-Host "FAIL: No JSON-LD script block found in $InputFile." -ForegroundColor Red
    exit 1
}

$idx = 0
foreach ($m in $scriptMatches) {
    $idx++
    $jsonText = $m.Groups[1].Value.Trim()
    if ($jsonText -match 'Can''t find substitution|\[post\.|<!--|-->') {
        Write-Host "FAIL: Block #$idx contains an unresolved Blogger tag or HTML comment." -ForegroundColor Red
        exit 1
    }
    try {
        $null = $jsonText | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        Write-Host "FAIL: Block #$idx invalid JSON - $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
    if ($ExpectedUrl -and ($jsonText -notmatch [regex]::Escape($ExpectedUrl))) {
        Write-Host "FAIL: Block #$idx missing expected canonical URL $ExpectedUrl" -ForegroundColor Red
        exit 1
    }
}

Write-Host "PASS: Validated $($scriptMatches.Count) JSON-LD block(s) in $InputFile." -ForegroundColor Green
exit 0