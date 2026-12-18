param(
    [string]$FilePath = ".\glossary-data-hidden.html"
)

if (-not (Test-Path $FilePath)) {
    Write-Error "File not found: $FilePath"
    exit 1
}

$html = Get-Content -Path $FilePath -Raw -Encoding UTF8
$pattern = '(?s)<div\b[^>]*class="[^"]*\bglossary-entry\b[^"]*"[^>]*>'
$matches = [regex]::Matches($html, $pattern)

if ($matches.Count -eq 0) {
    Write-Warning "No .glossary-entry elements found in $FilePath."
    exit 1
}

$issues = [System.Collections.Generic.List[PSCustomObject]]::new()

foreach ($m in $matches) {
    $tag = $m.Value
    $lineNumber = ($html.Substring(0, $m.Index) -split "`n").Count

    $termMatch = [regex]::Match($tag, 'data-term="([^"]*)"')
    $defMatch  = [regex]::Match($tag, 'data-definition="([^"]*)"')
    $catMatch  = [regex]::Match($tag, 'data-category="([^"]*)"')

    $term = if ($termMatch.Success -and $termMatch.Groups[1].Value.Trim()) {
        $termMatch.Groups[1].Value.Trim()
    } else {
        "(missing data-term)"
    }

    $missing = @()
    if (-not $termMatch.Success -or -not $termMatch.Groups[1].Value.Trim()) {
        $missing += "data-term"
    }
    if (-not $defMatch.Success -or -not $defMatch.Groups[1].Value.Trim()) {
        $missing += "data-definition"
    }
    if (-not $catMatch.Success -or -not $catMatch.Groups[1].Value.Trim()) {
        $missing += "data-category"
    }

    if ($missing.Count -gt 0) {
        $issues.Add([PSCustomObject]@{
            Line    = $lineNumber
            Term    = $term
            Missing = ($missing -join ", ")
        })
    }
}

Write-Host "Scanned $($matches.Count) glossary entries." -ForegroundColor Cyan

if ($issues.Count -eq 0) {
    Write-Host "All entries have valid data-term, data-definition, and data-category attributes." -ForegroundColor Green
    exit 0
} else {
    Write-Host "Found $($issues.Count) entries with missing or empty attributes:" -ForegroundColor Yellow
    $issues | Format-Table -AutoSize
    exit 1
}
