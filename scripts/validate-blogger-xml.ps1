param(
    [Parameter(Mandatory = $true)]
    [string]$Path
)

if (-not (Test-Path -LiteralPath $Path)) {
    Write-Error "File not found: $Path"
    exit 1
}

$resolvedPath = (Resolve-Path -LiteralPath $Path).Path
Write-Host "Validating: $resolvedPath" -ForegroundColor Cyan

$failCount = 0
$warnCount = 0
$regexIgnoreCase = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase

# 1. Strict XML well-formedness check
try {
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Ignore
    $reader = [System.Xml.XmlReader]::Create($resolvedPath, $settings)
    while ($reader.Read()) { }
    $reader.Close()
    Write-Host "[PASS] XML syntax is well-formed." -ForegroundColor Green
} catch {
    if ($reader) { $reader.Close() }
    Write-Host "[FAIL] XML syntax error:" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Yellow
    exit 1
}

$content = Get-Content -LiteralPath $resolvedPath -Raw

# 2. Canonical tag check
$canonicalMatches = [regex]::Matches($content, '<link\b[^>]*\brel\s*=\s*[''"]canonical[''"][^>]*>', $regexIgnoreCase)
if ($canonicalMatches.Count -eq 0) {
    Write-Host "[WARN] No canonical <link> tag found." -ForegroundColor Yellow
    $warnCount++
} elseif ($canonicalMatches.Count -gt 1) {
    Write-Host "[FAIL] Duplicate canonical <link> tags found ($($canonicalMatches.Count) total)." -ForegroundColor Red
    $failCount++
} else {
    Write-Host "[PASS] Single canonical <link> tag found." -ForegroundColor Green
}

# 3. Meta viewport check
$viewportMatch = [regex]::IsMatch($content, '<meta\b[^>]*\bname\s*=\s*[''"]viewport[''"][^>]*>', $regexIgnoreCase)
if (-not $viewportMatch) {
    Write-Host "[FAIL] Missing <meta name='viewport'> tag." -ForegroundColor Red
    $failCount++
} else {
    Write-Host "[PASS] Meta viewport tag found." -ForegroundColor Green
}

# 4. Duplicate Blogger widget IDs check
$widgetMatches = [regex]::Matches($content, '<b:widget\b[^>]*\bid\s*=\s*[''"]([^''"]+)[''"]', $regexIgnoreCase)
$widgetIds = foreach ($m in $widgetMatches) { $m.Groups[1].Value }
$duplicateWidgets = $widgetIds | Group-Object | Where-Object { $_.Count -gt 1 }

if ($duplicateWidgets) {
    foreach ($dup in $duplicateWidgets) {
        Write-Host "[FAIL] Duplicate Blogger widget ID found: '$($dup.Name)' ($($dup.Count) occurrences)." -ForegroundColor Red
        $failCount++
    }
} else {
    Write-Host "[PASS] All $($widgetIds.Count) Blogger widget IDs are unique." -ForegroundColor Green
}

# 5. Blogger-specific sanity checks (per-block matching to avoid false positives)
if ($content -notmatch '<b:skin>') {
    Write-Host "[WARN] No <b:skin> tag found." -ForegroundColor Yellow
    $warnCount++
}

$cdataBlocks = [regex]::Matches($content, '<!\[CDATA\[[\s\S]*?\]\]>')
$cmtInCdata = $false
foreach ($block in $cdataBlocks) {
    if ($block.Value -match 'BLOG_CMT_createIframe') {
        $cmtInCdata = $true
        break
    }
}
if ($cmtInCdata) {
    Write-Host "[WARN] BLOG_CMT_createIframe is inside a CDATA block, which can break <data:post.appRpcRelayPath/>." -ForegroundColor Yellow
    $warnCount++
}

$scriptBlocks = [regex]::Matches($content, '<script\b[^>]*>([\s\S]*?)</script>', $regexIgnoreCase)
$unescapedAmpFound = $false
foreach ($sb in $scriptBlocks) {
    $body = $sb.Groups[1].Value
    if ($body -notmatch '<!\[CDATA\[' -and $body -match '&(?!(amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)') {
        $unescapedAmpFound = $true
        break
    }
}
if ($unescapedAmpFound) {
    Write-Host "[WARN] Possible unescaped '&' inside a <script> block without CDATA." -ForegroundColor Yellow
    $warnCount++
}

# Summary
Write-Host ""
if ($failCount -gt 0) {
    Write-Host "Validation finished with $failCount failure(s) and $warnCount warning(s)." -ForegroundColor Red
    exit 1
} elseif ($warnCount -gt 0) {
    Write-Host "Validation passed with $warnCount warning(s)." -ForegroundColor Yellow
} else {
    Write-Host "Validation passed with 0 errors and 0 warnings." -ForegroundColor Green
}
