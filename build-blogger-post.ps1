<#
.SYNOPSIS
  Audits, compiles, validates JSON-LD, and copies a Blogger-ready HTML payload
  for Aging Health (aginghealth.website).

.EXAMPLE
  .\build-blogger-post.ps1 -HtmlFilePath .\posts\leg-pain-walking.html -PostSlug leg-pain-walking -Fix
#>

param (
    [Parameter(Mandatory = $false, Position = 0)]
    [AllowEmptyString()]
    [string]$HtmlFilePath = "",

    [Parameter(Mandatory = $false, Position = 1)]
    [AllowEmptyString()]
    [string]$PostSlug = "",

    [Parameter(Mandatory = $false, Position = 2)]
    [string]$TopicName = "",

    [Parameter(Mandatory = $false)]
    [switch]$CheckLinks,

    [Parameter(Mandatory = $false)]
    [switch]$Fix
)

$ErrorActionPreference = "Stop"
# ==============================================================================
# OPTIONAL AUTO-FIX (-Fix) BEFORE SLUG/URL DERIVATION & AUDIT
# ==============================================================================
# ==============================================================================
# STEP 0: RESOLVE draftPicker MENU SELECTIONS ("", "__PICK__", OR FILE PATH)
# ==============================================================================
if ($HtmlFilePath -eq "__PICK__") {
    $postsDir = Join-Path $PSScriptRoot "posts"
    $searchRoot = if (Test-Path -LiteralPath $postsDir) { $postsDir } else { $PSScriptRoot }

    $candidates = @(
        Get-ChildItem -Path $searchRoot -Recurse -Filter "*.html" -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notmatch 'preview|template|index|glossary-data|-compiled|-blogger|\.built\.|\.schema\.' } |
        Sort-Object LastWriteTime -Descending
    )

    if ($candidates.Count -eq 0) {
        Write-Host "`nERROR: No .html draft files found in $searchRoot`n" -ForegroundColor Red
        exit 1
    }

    $selected = $candidates |
    Select-Object @{Name = "Draft File"; Expression = { $_.Name } },
    @{Name = "Last Modified"; Expression = { $_.LastWriteTime.ToString("yyyy-MM-dd HH:mm") } },
    FullName |
    Out-GridView -Title "Select a Draft HTML File to Build for Blogger" -OutputMode Single

    if (-not $selected) {
        Write-Host "`nBuild cancelled.`n" -ForegroundColor Yellow
        exit 0
    }

    $HtmlFilePath = $selected.FullName
}
elseif ([string]::IsNullOrWhiteSpace($HtmlFilePath)) {
    $postsDir = Join-Path $PSScriptRoot "posts"
    $searchRoot = if (Test-Path -LiteralPath $postsDir) { $postsDir } else { $PSScriptRoot }

    $latestDraft = Get-ChildItem -Path $searchRoot -Recurse -Filter "*.html" -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -notmatch 'preview|template|index|glossary-data|-compiled|-blogger|\.built\.|\.schema\.' } |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

    if (-not $latestDraft) {
        Write-Host "`nERROR: No .html draft files found in $searchRoot`n" -ForegroundColor Red
        exit 1
    }

    $HtmlFilePath = $latestDraft.FullName
}
elseif (-not (Test-Path -LiteralPath $HtmlFilePath)) {
    $candidatePath = Join-Path $PSScriptRoot $HtmlFilePath
    if (Test-Path -LiteralPath $candidatePath) {
        $HtmlFilePath = $candidatePath
    }
}

# ==============================================================================
# PRE-FLIGHT FILE, EXTENSION & SLUG GUARDS
# ==============================================================================
if ([string]::IsNullOrWhiteSpace($HtmlFilePath) -or -not (Test-Path -LiteralPath $HtmlFilePath -PathType Leaf)) {
    Write-Host "`nError: File not found at '$HtmlFilePath'`n" -ForegroundColor Red
    exit 1
}

$fileExt = [System.IO.Path]::GetExtension($HtmlFilePath).ToLowerInvariant()
$fileName = [System.IO.Path]::GetFileName($HtmlFilePath).ToLowerInvariant()

if ($fileExt -notin @('.html', '.htm')) {
    Write-Host "`nABORTED: Expected an .html or .htm file, got '$fileExt' ($fileName).`n" -ForegroundColor Red
    exit 1
}

if ($fileName -like "*ah-preview*" -or $fileName -like "*-blogger-ready.html") {
    Write-Host "`nSkipped: '$fileName' is a generated preview or output file, not a source draft.`n" -ForegroundColor Yellow
    exit 0
}

if ([string]::IsNullOrWhiteSpace($PostSlug)) {
    $PostSlug = [System.IO.Path]::GetFileNameWithoutExtension($HtmlFilePath)
}

Write-Host "`nTarget Draft: $HtmlFilePath" -ForegroundColor DarkGray
$html = Get-Content -LiteralPath $HtmlFilePath -Raw -Encoding UTF8

if ($Fix) {
    $backupDir = Join-Path $PSScriptRoot "backups"
    if (-not (Test-Path -LiteralPath $backupDir -PathType Container)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $draftLeaf = [System.IO.Path]::GetFileName($HtmlFilePath)
    $backupPath = Join-Path $backupDir "$draftLeaf.$timestamp.bak"
    Copy-Item -LiteralPath $HtmlFilePath -Destination $backupPath -Force
}
if ($Fix) {
    $backupDir = Join-Path $PSScriptRoot "backups"
    if (-not (Test-Path -LiteralPath $backupDir -PathType Container)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $draftLeaf = [System.IO.Path]::GetFileName($HtmlFilePath)
    $backupPath = Join-Path $backupDir "$draftLeaf.$timestamp.bak"
}

if ($Fix) {
    $backupDir = Join-Path $PSScriptRoot "backups"
    if (-not (Test-Path -LiteralPath $backupDir -PathType Container)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }

    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $draftLeaf = [System.IO.Path]::GetFileName($HtmlFilePath)
    $backupPath = Join-Path $backupDir "$draftLeaf.$timestamp.bak"

    $fixedHtml = $html
    $fixedHtml = [regex]::Replace($fixedHtml, '<meta\b(?![^>]*\bitemprop\s*=)[^>]*>', '', 'IgnoreCase')
    $fixedHtml = $fixedHtml -replace '<!--more-->', ''
    $fixedHtml = [regex]::Replace($fixedHtml, '<h1(\b[^>]*)>', '<h2$1>', 'IgnoreCase')
    $fixedHtml = [regex]::Replace($fixedHtml, '</h1>', '</h2>', 'IgnoreCase')
    $fixedHtml = [regex]::Replace($fixedHtml, '<(h2|h3|p|span)\b[^>]*>\s*</\1>', '', 'IgnoreCase')
    $fixedHtml = [regex]::Replace($fixedHtml, '&(?!(?:amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)', '&amp;')
    $fixedHtml = [regex]::Replace(
        $fixedHtml,
        '<a\b([^>]*target="_blank"[^>]*)(?<!rel="noopener noreferrer")>',
        '<a$1 rel="noopener noreferrer">',
        'IgnoreCase'
    )

# Hoisted before first call so Invoke-GlossaryAnchorCheck is always defined
function Invoke-GlossaryAnchorCheck {
    param (
        [Parameter(Mandatory = $true)]
        [string]$Html,
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [switch]$AutoRepair
    )

    $glossaryMatch = [regex]::Match(
        $Html,
        '<section\b[^>]*class="[^"]*\bah-article-glossary\b[^"]*"[^>]*>.*?</section>',
        [System.Text.RegularExpressions.RegexOptions]::Singleline -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    )

    if (-not $glossaryMatch.Success) {
        Write-Warning "[WARNING] ${FilePath}:1: Missing <section class=\"ah-article-glossary\"> block for #term- anchor verification."
        return $Html
    }

    $glossaryBlock = $glossaryMatch.Value

    # Collect defined glossary entries (normalized ID + source line number)
    $definedEntries = @()
    $seenIds = @{}
    foreach ($m in [regex]::Matches($glossaryBlock, '\bid="(term-[^"]+)"', 'IgnoreCase')) {
        $rawId = $m.Groups[1].Value
        $normId = ($rawId.ToLowerInvariant() -replace '_', '-')
        if (-not $seenIds.ContainsKey($normId)) {
            $seenIds[$normId] = $true
            $absIndex = $glossaryMatch.Index + $m.Index
            $defLine = ($Html.Substring(0, $absIndex) -split "`n").Count
            $definedEntries += [PSCustomObject]@{
                RawId        = $rawId
                NormalizedId = $normId
                Line         = $defLine
            }
        }
    }

    $definedIds = @($definedEntries | ForEach-Object { $_.NormalizedId })
    $updatedHtml = $Html
    $referencedIds = @{}

    # Forward check: verify every href="#term-..." in the post
    $hrefMatches = [regex]::Matches($updatedHtml, 'href="#(term-[^"]+)"', 'IgnoreCase')

    foreach ($hm in $hrefMatches) {
        $rawHrefId = $hm.Groups[1].Value
        $normalizedId = ($rawHrefId.ToLowerInvariant() -replace '_', '-')

        if ($definedIds -contains $normalizedId) {
            if ($rawHrefId -cne $normalizedId -and $AutoRepair) {
                $updatedHtml = $updatedHtml.Replace("href=`"#$rawHrefId`"", "href=`"#$normalizedId`"")
                Write-Host "[AUTO-FIX] Normalized glossary anchor #$rawHrefId -> #$normalizedId" -ForegroundColor Cyan
            }
            $referencedIds[$normalizedId] = $true
            continue
        }

        $candidate = $definedIds | Where-Object {
            ($_ -replace '-', '') -eq ($normalizedId -replace '-', '') -or
            ($_ -like "$normalizedId*") -or
            ($normalizedId -like "$_*" -and $_.Length -ge 8)
        } | Select-Object -First 1

        if ($candidate -and $AutoRepair) {
            $updatedHtml = $updatedHtml.Replace("href=`"#$rawHrefId`"", "href=`"#$candidate`"")
            $referencedIds[$candidate] = $true
            Write-Host "[AUTO-FIX] Remapped glossary anchor #$rawHrefId -> #$candidate" -ForegroundColor Cyan
        }
        else {
            $prefix = $updatedHtml.Substring(0, $hm.Index)
            $lineNum = ($prefix -split "`n").Count
            Write-Warning "[WARNING] ${FilePath}:${lineNum}: Unmatched glossary anchor '#$rawHrefId' (not found in glossary IDs: $($definedIds -join ', '))."
        }
    }

    # Reverse check: flag defined glossary terms with no in-text #term- link
    foreach ($entry in $definedEntries) {
        if (-not $referencedIds.ContainsKey($entry.NormalizedId)) {
            Write-Warning "[WARNING] ${FilePath}:$($entry.Line): Unused glossary term '#$($entry.NormalizedId)' has no matching in-text href=\"#...\" link."
        }
    }

    return $updatedHtml
}

    $fixedHtml = Invoke-GlossaryAnchorCheck -Html $fixedHtml -FilePath $HtmlFilePath -AutoRepair

    if ($fixedHtml -ne $html) {
        [System.IO.File]::WriteAllText($HtmlFilePath, $fixedHtml, [System.Text.UTF8Encoding]::new($false))
        Write-Host "[AUTO-FIX] Applied cleanup rules to $HtmlFilePath (backup saved at $backupPath)." -ForegroundColor Cyan
        $html = $fixedHtml
    }
    else {
        Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
        Write-Host "[AUTO-FIX] No auto-fixable issues found." -ForegroundColor Green
    }
}

# ==============================================================================
# HELPER FUNCTIONS
# ==============================================================================
function ConvertTo-PlainText {
    param (
        [Parameter(Mandatory = $true)]
        [string]$RawText
    )

    $noTags = [regex]::Replace($RawText, '<[^>]+>', '')
    $decoded = [System.Net.WebUtility]::HtmlDecode($noTags)
    return ([regex]::Replace($decoded, '\s+', ' ')).Trim()
}

function Convert-JsLiteralToJson {
    param (
        [Parameter(Mandatory = $true)]
        [string]$JsText
    )

    $keyAndQuotePattern = '"(?:\\.|[^"\\])*"|''(?:\\.|[^''\\])*''|([a-zA-Z_$][\w$]*)\s*:'
    $normalized = [regex]::Replace($JsText, $keyAndQuotePattern, {
            param($m)
            if ($m.Groups[1].Success) {
                return "`"$($m.Groups[1].Value)`":"
            }
            if ($m.Value.StartsWith("'")) {
                $inner = $m.Value.Substring(1, $m.Value.Length - 2)
                $inner = $inner -replace "\\'", "'"
                $inner = $inner -replace '(?<!\\)"', '\"'
                return "`"$inner`""
            }
            return $m.Value
        })

    $trailingCommaPattern = '"(?:\\.|[^"\\])*"|(,\s*(?=[\]\}]))'
    $normalized = [regex]::Replace($normalized, $trailingCommaPattern, {
            param($m)
            if ($m.Groups[1].Success) { return "" }
            return $m.Value
        })

    return $normalized
}

function Get-ScholarlyCitationCalls {
    param (
        [Parameter(Mandatory = $true)]
        [string]$HtmlContent
    )

    $results = @()
    $scriptMatches = [regex]::Matches($HtmlContent, '(?is)<script\b(?![^>]*type\s*=\s*[''"]application/ld\+json[''"])[^>]*>(.*?)</script>')

    foreach ($sm in $scriptMatches) {
        $scriptBody = $sm.Groups[1].Value
        $hasGuard = $scriptBody -match 'typeof\s+createScholarlyArticleSchema\s*===\s*[''"]function[''"]'

        $searchPos = 0
        while ($true) {
            $fnIndex = $scriptBody.IndexOf("createScholarlyArticleSchema", $searchPos, [System.StringComparison]::Ordinal)
            if ($fnIndex -lt 0) { break }

            $prefix = $scriptBody.Substring([Math]::Max(0, $fnIndex - 15), [Math]::Min(15, $fnIndex))
            if ($prefix -match 'function\s+$') {
                $searchPos = $fnIndex + 28
                continue
            }

            $openParen = $scriptBody.IndexOf("(", $fnIndex + 28)
            if ($openParen -lt 0) { break }

            $depth = 1
            $i = $openParen + 1
            $inSingle = $false
            $inDouble = $false
            $escaped = $false

            while ($i -lt $scriptBody.Length -and $depth -gt 0) {
                $ch = $scriptBody[$i]
                if ($escaped) {
                    $escaped = $false
                }
                elseif ($ch -eq '\') {
                    $escaped = $true
                }
                elseif ($inSingle) {
                    if ($ch -eq "'") { $inSingle = $false }
                }
                elseif ($inDouble) {
                    if ($ch -eq '"') { $inDouble = $false }
                }
                else {
                    if ($ch -eq "'") { $inSingle = $true }
                    elseif ($ch -eq '"') { $inDouble = $true }
                    elseif ($ch -eq '(') { $depth++ }
                    elseif ($ch -eq ')') { $depth-- }
                }
                $i++
            }

            if ($depth -eq 0) {
                $innerArg = $scriptBody.Substring($openParen + 1, ($i - 1) - ($openParen + 1)).Trim()
                $results += [PSCustomObject]@{
                    RawArgument    = $innerArg
                    HasTypeofGuard = $hasGuard
                    Unclosed       = $false
                }
                $searchPos = $i
            }
            else {
                $results += [PSCustomObject]@{
                    RawArgument    = $null
                    HasTypeofGuard = $hasGuard
                    Unclosed       = $true
                }
                break
            }
        }
    }

    return $results
}


# ==============================================================================
# OPTIONAL AUTO-FIX (-Fix) BEFORE SLUG/URL DERIVATION & AUDIT
# ==============================================================================
if ($Fix) {
    $backupPath = "$HtmlFilePath.bak"
    Copy-Item -LiteralPath $HtmlFilePath -Destination $backupPath -Force

    $fixedHtml = $html
    $fixedHtml = [regex]::Replace($fixedHtml, '<meta\b(?![^>]*\bitemprop\s*=)[^>]*>', '', 'IgnoreCase')
    $fixedHtml = $fixedHtml -replace '<!--more-->', ''
    $fixedHtml = [regex]::Replace($fixedHtml, '<h1(\b[^>]*)>', '<h2$1>', 'IgnoreCase')
    $fixedHtml = [regex]::Replace($fixedHtml, '</h1>', '</h2>', 'IgnoreCase')
    $fixedHtml = [regex]::Replace($fixedHtml, '<(h2|h3|p|span)\b[^>]*>\s*</\1>', '', 'IgnoreCase')
    $fixedHtml = [regex]::Replace($fixedHtml, '&(?!(?:amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)', '&amp;')
    $fixedHtml = [regex]::Replace(
        $fixedHtml,
        '<a\b([^>]*target="_blank"[^>]*)(?<!rel="noopener noreferrer")>',
        '<a$1 rel="noopener noreferrer">',
        'IgnoreCase'
    )
    $fixedHtml = Invoke-GlossaryAnchorCheck -Html $fixedHtml -FilePath $HtmlFilePath -AutoRepair

    if ($fixedHtml -ne $html) {
        [System.IO.File]::WriteAllText($HtmlFilePath, $fixedHtml, [System.Text.UTF8Encoding]::new($false))
        Write-Host "[AUTO-FIX] Applied cleanup rules to $HtmlFilePath (backup saved at $backupPath)." -ForegroundColor Cyan
        $html = $fixedHtml
    }
    else {
        Write-Host "[AUTO-FIX] No auto-fixable issues found." -ForegroundColor Green
    }
}

$cleanSlug = $PostSlug -replace '\.html$', ''
if ($cleanSlug -notmatch '^\d{4}/\d{2}/') {
    $dateMatch = [regex]::Match($html, '20\d{2}[-/](0[1-9]|1[0-2])')
    if ($dateMatch.Success) {
        $ym = $dateMatch.Value -replace '-', '/'
        $cleanSlug = "$ym/$cleanSlug"
    }
}
$baseUrl = "https://www.aginghealth.website/$cleanSlug.html"

if ([string]::IsNullOrWhiteSpace($TopicName)) {
    $textInfo = (Get-Culture).TextInfo
    $leafSlug = ($cleanSlug -split '/')[-1]
    $TopicName = $textInfo.ToTitleCase(($leafSlug -replace '-', ' '))
}
# ==============================================================================
# OPTIONAL AUTO-FIX (-Fix) BEFORE SLUG/URL DERIVATION & AUDIT
# ==============================================================================
if ($Fix) {
    $backupDir = Join-Path $PSScriptRoot "backups"
    if (-not (Test-Path -LiteralPath $backupDir -PathType Container)) {
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    }

    # Prune .bak snapshots older than 30 days
    $retentionCutoff = (Get-Date).AddDays(-30)
    $expiredBackups = @(
        Get-ChildItem -LiteralPath $backupDir -Filter "*.bak" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt $retentionCutoff }
    )
    if ($expiredBackups.Count -gt 0) {
        $expiredBackups | Remove-Item -Force -ErrorAction SilentlyContinue
        Write-Host "[AUTO-FIX] Pruned $($expiredBackups.Count) expired backup(s) older than 30 days from $backupDir." -ForegroundColor DarkGray
    }

    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $draftLeaf = [System.IO.Path]::GetFileName($HtmlFilePath)
    $backupPath = Join-Path $backupDir "$draftLeaf.$timestamp.bak"
    Copy-Item -LiteralPath $HtmlFilePath -Destination $backupPath -Force

    $fixedHtml = $html
    $fixedHtml = [regex]::Replace($fixedHtml, '<meta\b(?![^>]*\bitemprop\s*=)[^>]*>', '', 'IgnoreCase')
    $fixedHtml = $fixedHtml -replace '<!--more-->', ''
    $fixedHtml = [regex]::Replace($fixedHtml, '<h1(\b[^>]*)>', '<h2$1>', 'IgnoreCase')
    $fixedHtml = [regex]::Replace($fixedHtml, '</h1>', '</h2>', 'IgnoreCase')
    $fixedHtml = [regex]::Replace($fixedHtml, '<(h2|h3|p|span)\b[^>]*>\s*</\1>', '', 'IgnoreCase')
    $fixedHtml = [regex]::Replace($fixedHtml, '&(?!(?:amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)', '&amp;')
    $fixedHtml = [regex]::Replace(
        $fixedHtml,
        '<a\b([^>]*target="_blank"[^>]*)(?<!rel="noopener noreferrer")>',
        '<a$1 rel="noopener noreferrer">',
        'IgnoreCase'
    )
    $fixedHtml = Invoke-GlossaryAnchorCheck -Html $fixedHtml -FilePath $HtmlFilePath -AutoRepair

    if ($fixedHtml -ne $html) {
        [System.IO.File]::WriteAllText($HtmlFilePath, $fixedHtml, [System.Text.UTF8Encoding]::new($false))
        Write-Host "[AUTO-FIX] Applied cleanup rules to $HtmlFilePath (backup saved at $backupPath)." -ForegroundColor Cyan
        $html = $fixedHtml
    }
    else {
        Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
        Write-Host "[AUTO-FIX] No auto-fixable issues found." -ForegroundColor Green
    }
}
# ==============================================================================
# STEP 1: EXTRACT INNER BODY CONTENT & STRIP LOCAL PREVIEW UI
# ==============================================================================
$bodyMatch = [regex]::Match(
    $html,
    '<body[^>]*>([\s\S]*?)</body>',
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)

$postContent = if ($bodyMatch.Success) { $bodyMatch.Groups[1].Value.Trim() } else { $html.Trim() }

$postContent = [regex]::Replace(
    $postContent,
    '<!-- PREVIEW-UI-START -->[\s\S]*?<!-- PREVIEW-UI-END -->\s*',
    ''
)

$postContent = [regex]::Replace(
    $postContent,
    '<!-- AUTO-GENERATED-SCHEMA-START -->[\s\S]*?<!-- AUTO-GENERATED-SCHEMA-END -->\s*',
    ''
)

# ==============================================================================
# STEP 2: SEO, ACCESSIBILITY (CLS/ALT), HEADING, CITATION & E-E-A-T AUDIT
# ==============================================================================
Write-Host "Running AgingHealth Pre-Publish Content & SEO Audit..." -ForegroundColor Cyan
Write-Host ("-" * 65) -ForegroundColor DarkGray

$auditErrors = 0
$auditWarnings = 0

$imgMatches = [regex]::Matches($postContent, '<img\b[^>]*>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
if ($imgMatches.Count -eq 0) {
    Write-Host "  [WARN] No <img> tags found in post body." -ForegroundColor Yellow
    $auditWarnings++
}
else {
    $imgIndex = 0
    foreach ($img in $imgMatches) {
        $imgIndex++
        $tag = $img.Value
        $altMatch = [regex]::Match($tag, '\balt\s*=\s*["'']([^"'']*)["'']', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

        if (-not $altMatch.Success -or [string]::IsNullOrWhiteSpace($altMatch.Groups[1].Value)) {
            Write-Host "  [FAIL] Image #$imgIndex is missing a descriptive 'alt' attribute." -ForegroundColor Red
            $auditErrors++
        }

        if ($tag -notmatch '\bwidth\s*=' -or $tag -notmatch '\bheight\s*=') {
            Write-Host "  [WARN] Image #$imgIndex is missing explicit 'width' and 'height' attributes (helps prevent CLS)." -ForegroundColor Yellow
            $auditWarnings++
        }
    }
    if ($auditErrors -eq 0) {
        Write-Host "  [OK] Audited $($imgMatches.Count) image(s) for alt text." -ForegroundColor Green
    }
}

$h1Matches = [regex]::Matches($postContent, '<h1\b[^>]*>([\s\S]*?)</h1>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
$h2Matches = [regex]::Matches($postContent, '<h2\b[^>]*>([\s\S]*?)</h2>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

if ($h1Matches.Count -gt 1) {
    Write-Host "  [FAIL] Found $($h1Matches.Count) <h1> tags in post body (Blogger already outputs post title as H1; use <h2> for sections)." -ForegroundColor Red
    $auditErrors++
}
elseif ($h1Matches.Count -eq 1) {
    Write-Host "  [WARN] Found an <h1> tag inside post body (verify you don't paste a duplicate title into Blogger)." -ForegroundColor Yellow
    $auditWarnings++
}

if ($h2Matches.Count -eq 0) {
    Write-Host "  [WARN] No <h2> section headings found (recommended for AEO/LLM chunking and Table of Contents)." -ForegroundColor Yellow
    $auditWarnings++
}
else {
    Write-Host "  [OK] Found $($h2Matches.Count) <h2> section headings." -ForegroundColor Green
}

$headingTags = [regex]::Matches($postContent, '<h([1-6])\b', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
$prevLevel = 1
foreach ($ht in $headingTags) {
    $currLevel = [int]$ht.Groups[1].Value
    if (($currLevel - $prevLevel) -gt 1) {
        Write-Host "  [WARN] Heading hierarchy skip detected: <h$prevLevel> followed by <h$currLevel>." -ForegroundColor Yellow
        $auditWarnings++
    }
    $prevLevel = $currLevel
}

$linkMatches = [regex]::Matches($postContent, '<a\b[^>]*href\s*=\s*["'']([^"'']+)["''][^>]*>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
$medicalDomains = '(nih\.gov|pubmed\.ncbi\.nlm\.nih\.gov|cdc\.gov|who\.int|fda\.gov|mayoclinic\.org|clevelandclinic\.org|hopkinsmedicine\.org|health\.harvard\.edu|doi\.org|\.gov|\.edu)'
$citationCount = 0
$hasGlossaryHubLink = $false

foreach ($lnk in $linkMatches) {
    $href = $lnk.Groups[1].Value.Trim()
    if ($href -match $medicalDomains) {
        $citationCount++
    }
    if ($href -match 'aginghealth\.website/p/glossary_36.html' -or $href -match '^#term-') {
        $hasGlossaryHubLink = $true
    }
}

if ($citationCount -eq 0) {
    Write-Host "  [WARN] No authoritative medical/clinical citations (.gov, .edu, PubMed, DOI) detected in links." -ForegroundColor Yellow
    $auditWarnings++
}
else {
    Write-Host "  [OK] Verified $citationCount authoritative medical/clinical citation link(s)." -ForegroundColor Green
}

if (-not $hasGlossaryHubLink) {
    Write-Host "  [WARN] No internal link to 'glossary_36.html' or '#term-' anchors found." -ForegroundColor Yellow
    $auditWarnings++
}
else {
    Write-Host "  [OK] Verified internal glossary link(s)." -ForegroundColor Green
}

$localTermLinks = [regex]::Matches($postContent, 'href\s*=\s*["'']#(term-[^"'']+)["'']', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
foreach ($tl in $localTermLinks) {
    $targetId = $tl.Groups[1].Value
    if ($postContent -notmatch ("id\s*=\s*['""]" + [regex]::Escape($targetId) + "['""]")) {
        Write-Host "  [FAIL] Broken internal anchor: href='#$targetId' has no matching id='$targetId' in the post." -ForegroundColor Red
        $auditErrors++
    }
}

$citationCalls = Get-ScholarlyCitationCalls -HtmlContent $postContent
if ($citationCalls.Count -eq 0) {
    Write-Host "  [WARN] No createScholarlyArticleSchema() citation block found in post body." -ForegroundColor Yellow
    $auditWarnings++
}
else {
    $callNum = 0
    $verifiedStudies = 0
    $citationErrorsBefore = $auditErrors

    foreach ($call in $citationCalls) {
        $callNum++

        if ($call.Unclosed) {
            Write-Host "  [FAIL] Citation call #${callNum}: Unclosed parenthesis in createScholarlyArticleSchema(...)." -ForegroundColor Red
            $auditErrors++
            continue
        }

        if (-not $call.HasTypeofGuard) {
            Write-Host "  [WARN] Citation call #${callNum}: Missing 'if (typeof createScholarlyArticleSchema === ''function'')' guard." -ForegroundColor Yellow
            $auditWarnings++
        }

        if ($call.RawArgument -match '\$\{\d+:[^}]+\}') {
            Write-Host "  [FAIL] Citation call #${callNum}: Unreplaced VS Code snippet tabstop found." -ForegroundColor Red
            $auditErrors++
        }

        try {
            $jsonReady = Convert-JsLiteralToJson -JsText $call.RawArgument
            $parsedArg = $jsonReady | ConvertFrom-Json -ErrorAction Stop
        }
        catch {
            $errMsg = $_.Exception.Message
            Write-Host "  [FAIL] Citation call #${callNum}: Could not parse JS object/array argument - $errMsg" -ForegroundColor Red
            $auditErrors++
            continue
        }

        $studies = @($parsedArg)
        if ($studies.Count -eq 0) {
            Write-Host "  [FAIL] Citation call #${callNum}: Citation array is empty." -ForegroundColor Red
            $auditErrors++
            continue
        }

        for ($idx = 0; $idx -lt $studies.Count; $idx++) {
            $study = $studies[$idx]
            $label = "Citation call #${callNum}, study #$($idx + 1)"

            $title = "$($study.title)".Trim()
            if ([string]::IsNullOrWhiteSpace($title) -or $title -eq "Full Study Title") {
                Write-Host "  [FAIL] ${label}: Missing or unreplaced placeholder 'title'." -ForegroundColor Red
                $auditErrors++
            }

            $authors = @($study.authors) | Where-Object { -not [string]::IsNullOrWhiteSpace("$_") }
            if ($authors.Count -eq 0) {
                Write-Host "  [WARN] ${label}: 'authors' array is empty." -ForegroundColor Yellow
                $auditWarnings++
            }
            elseif ($authors -contains "First Author" -or $authors -contains "Second Author") {
                Write-Host "  [FAIL] ${label}: Unreplaced placeholder author name." -ForegroundColor Red
                $auditErrors++
            }

            $yearStr = "$($study.year)".Trim()
            if ($yearStr -notmatch '^(19|20)\d{2}$') {
                Write-Host "  [FAIL] ${label}: Invalid or missing 4-digit 'year' ('$yearStr')." -ForegroundColor Red
                $auditErrors++
            }

            $journal = "$($study.journal)".Trim()
            if ([string]::IsNullOrWhiteSpace($journal)) {
                Write-Host "  [WARN] ${label}: Missing 'journal' name." -ForegroundColor Yellow
                $auditWarnings++
            }
            elseif ($journal -eq "Journal Name") {
                Write-Host "  [FAIL] ${label}: Unreplaced placeholder journal ('Journal Name')." -ForegroundColor Red
                $auditErrors++
            }

            $pmid = "$($study.pmid)".Trim()
            $pmcid = "$($study.pmcid)".Trim()
            $doi = "$($study.doi)".Trim()

            if ([string]::IsNullOrWhiteSpace($pmid) -and [string]::IsNullOrWhiteSpace($pmcid) -and [string]::IsNullOrWhiteSpace($doi)) {
                Write-Host "  [WARN] ${label}: No pmid, pmcid, or doi provided (schema will lack url and sameAs links)." -ForegroundColor Yellow
                $auditWarnings++
            }
            if (-not [string]::IsNullOrWhiteSpace($pmid) -and $pmid -notmatch '^\d+$') {
                Write-Host "  [FAIL] ${label}: Invalid PMID '$pmid' (expected digits only)." -ForegroundColor Red
                $auditErrors++
            }
            if (-not [string]::IsNullOrWhiteSpace($pmcid) -and $pmcid -notmatch '^(?i)(PMC)?\d+$') {
                Write-Host "  [FAIL] ${label}: Invalid PMCID '$pmcid' (expected digits or PMC + digits)." -ForegroundColor Red
                $auditErrors++
            }
            if (-not [string]::IsNullOrWhiteSpace($doi) -and $doi -notmatch '^(?i)(https?://(dx\.)?doi\.org/)?10\.\d{4,9}/\S+$') {
                Write-Host "  [FAIL] ${label}: Invalid DOI '$doi'." -ForegroundColor Red
                $auditErrors++
            }

            $verifiedStudies++
        }
    }

    if ($auditErrors -eq $citationErrorsBefore) {
        Write-Host "  [OK] Audited $verifiedStudies ScholarlyArticle citation(s) in createScholarlyArticleSchema()." -ForegroundColor Green
    }
}

$placeholderPattern = '(?i)(\[(?:VERIFY|TODO|TBD|INSERT|FIXME)[^\]]*\]|\{\{[^}]+\}\}|\$\{\d+:[^}]+\})'
$templateBoilerplatePattern = '(?i)\b(yourblogdomain\.com|yourdomain\.com|yoursite\.com|Your Blog Name|Your Site Name|Health Contributor|Author Name|Insert Title Here)\b'
$bodyMetaPattern = '(?i)<meta\b(?![^>]*\bitemprop\s*=)[^>]*>'
$hrefAttrPattern = '(?i)\bhref\s*=\s*(["''])([^"'']*)\1'
$imgSrcAttrPattern = '(?i)<img\b[^>]*?\b(src\s*=\s*(["''])([^"'']*)\2)'
$badUrlValuePattern = '(?i)^(todo|tbd|url|link|image-?url|img-?url|placeholder|insert|fixme|verify|https?://(www\.)?(example\.com|via\.placeholder\.com|placehold\.co)\b)'

$bodyLines = $postContent -split "\r?\n"
$placeholderHits = 0

for ($lineIdx = 0; $lineIdx -lt $bodyLines.Count; $lineIdx++) {
    $lineText = $bodyLines[$lineIdx]
    $lineNum = $lineIdx + 1

    foreach ($pm in [regex]::Matches($lineText, $placeholderPattern)) {
        Write-Host "  [FAIL] Placeholder found (body line $lineNum): $($pm.Value)" -ForegroundColor Red
        $auditErrors++
        $placeholderHits++
    }

    foreach ($bm in [regex]::Matches($lineText, $templateBoilerplatePattern)) {
        Write-Host "  [FAIL] Template boilerplate found (body line $lineNum): $($bm.Value)" -ForegroundColor Red
        $auditErrors++
        $placeholderHits++
    }

    foreach ($mm in [regex]::Matches($lineText, $bodyMetaPattern)) {
        Write-Host "  [FAIL] Invalid <meta> tag in post body (body line $lineNum): $($mm.Value)" -ForegroundColor Red
        $auditErrors++
        $placeholderHits++
    }

    foreach ($hm in [regex]::Matches($lineText, $hrefAttrPattern)) {
        $hrefVal = $hm.Groups[2].Value.Trim()
        if ($hrefVal -match $placeholderPattern -or $hrefVal -match $templateBoilerplatePattern) { continue }
        if ([string]::IsNullOrWhiteSpace($hrefVal) -or $hrefVal -eq '#' -or $hrefVal -match $badUrlValuePattern) {
            Write-Host "  [FAIL] Empty or placeholder href (body line $lineNum): $($hm.Value)" -ForegroundColor Red
            $auditErrors++
            $placeholderHits++
        }
    }

    foreach ($im in [regex]::Matches($lineText, $imgSrcAttrPattern)) {
        $srcAttr = $im.Groups[1].Value
        $srcVal = $im.Groups[3].Value.Trim()
        if ($srcVal -match $placeholderPattern -or $srcVal -match $templateBoilerplatePattern) { continue }
        if ([string]::IsNullOrWhiteSpace($srcVal) -or $srcVal -eq '#' -or $srcVal -match $badUrlValuePattern) {
            Write-Host "  [FAIL] Empty or placeholder img src (body line $lineNum): $srcAttr" -ForegroundColor Red
            $auditErrors++
            $placeholderHits++
        }
    }
}

if ($placeholderHits -eq 0) {
    Write-Host "  [OK] No placeholders, template boilerplate, invalid meta tags, or bad href/img src values detected." -ForegroundColor Green
}

if ($CheckLinks) {
    Write-Host "  [INFO] Checking live external links (this may take a few seconds)..." -ForegroundColor Cyan
    $externalUrls = @(
        $linkMatches |
        ForEach-Object { $_.Groups[1].Value.Trim() } |
        Where-Object { $_ -match '^https?://' -and $_ -notmatch 'aginghealth\.website' } |
        Sort-Object -Unique
    )

    $headers = @{ "User-Agent" = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36" }
    $deadLinks = 0

    foreach ($url in $externalUrls) {
        try {
            $resp = Invoke-WebRequest -Uri $url -Method Head -Headers $headers -TimeoutSec 12 -UseBasicParsing -ErrorAction Stop
            $finalUrl = if ($resp.BaseResponse.ResponseUri) { $resp.BaseResponse.ResponseUri.AbsoluteUri } else { $url }
            if ($finalUrl.TrimEnd('/') -ne $url.TrimEnd('/')) {
                Write-Host "  [WARN] Link moved: $url -> $finalUrl" -ForegroundColor Yellow
                $auditWarnings++
            }
        }
        catch {
            $statusCode = $null
            if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
                $statusCode = [int]$_.Exception.Response.StatusCode
            }

            if ($statusCode -in @(403, 405, 501)) {
                try {
                    $resp = Invoke-WebRequest -Uri $url -Method Get -Headers $headers -TimeoutSec 12 -UseBasicParsing -ErrorAction Stop
                    $finalUrl = if ($resp.BaseResponse.ResponseUri) { $resp.BaseResponse.ResponseUri.AbsoluteUri } else { $url }
                    if ($finalUrl.TrimEnd('/') -ne $url.TrimEnd('/')) {
                        Write-Host "  [WARN] Link moved: $url -> $finalUrl" -ForegroundColor Yellow
                        $auditWarnings++
                    }
                    continue
                }
                catch {
                    if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
                        $statusCode = [int]$_.Exception.Response.StatusCode
                    }
                }
            }

            if ($statusCode -in @(404, 410)) {
                Write-Host "  [FAIL] Broken link ($statusCode): $url" -ForegroundColor Red
                $auditErrors++
                $deadLinks++
            }
            elseif ($statusCode -in @(403, 429)) {
                Write-Host "  [WARN] Bot-blocked ($statusCode) - verify manually in browser: $url" -ForegroundColor Yellow
                $auditWarnings++
            }
            else {
                $errDetail = if ($statusCode) { "HTTP $statusCode" } else { $_.Exception.Message }
                Write-Host "  [WARN] Could not verify ($errDetail): $url" -ForegroundColor Yellow
                $auditWarnings++
            }
        }
    }

    if ($deadLinks -eq 0) {
        Write-Host "  [OK] Checked $($externalUrls.Count) external link(s); no 404/410 dead links found." -ForegroundColor Green
    }
}

if ($auditErrors -gt 0) {
    Write-Host "`nABORTED: Fix the $auditErrors critical [FAIL] issue(s) above before compiling for Blogger.`n" -ForegroundColor Red
    exit 1
}

# ==============================================================================
# STEP 3: GENERATE GRAPH-LINKED FAQPage & DefinedTermSet JSON-LD + DUPLICATE CHECK
# ==============================================================================
$generatedBlocks = @()
$schemaConflicts = 0

$manualSchemaTypes = @()
$existingLdMatches = [regex]::Matches(
    $postContent,
    '(?is)<script\b[^>]*type\s*=\s*[''"]application/ld\+json[''"][^>]*>([\s\S]*?)</script>'
)

foreach ($em in $existingLdMatches) {
    $rawBlock = $em.Groups[1].Value.Trim()
    if ([string]::IsNullOrWhiteSpace($rawBlock)) { continue }
    try {
        $parsedBlock = $rawBlock | ConvertFrom-Json -ErrorAction Stop
        $nodes = if ($parsedBlock.'@graph') { @($parsedBlock.'@graph') } else { @($parsedBlock) }
        foreach ($node in $nodes) {
            if ($node.'@type') {
                $manualSchemaTypes += @($node.'@type')
            }
        }
    }
    catch {}
}

$manualFaqCount = ($manualSchemaTypes | Where-Object { $_ -eq 'FAQPage' }).Count
$manualGlossaryCount = ($manualSchemaTypes | Where-Object { $_ -eq 'DefinedTermSet' }).Count

if ($manualFaqCount -gt 1) {
    Write-Host "  [FAIL] Found $manualFaqCount manual FAQPage JSON-LD blocks in post body (only 1 is allowed per page)." -ForegroundColor Red
    $schemaConflicts++
}
if ($manualGlossaryCount -gt 1) {
    Write-Host "  [FAIL] Found $manualGlossaryCount manual DefinedTermSet JSON-LD blocks in post body." -ForegroundColor Red
    $schemaConflicts++
}

$faqSectionMatch = [regex]::Match(
    $postContent,
    '<section[^>]*class=["''][^"'']*ah-faq-section[^"'']*["''][^>]*>([\s\S]*?)</section>',
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)

if ($faqSectionMatch.Success) {
    $faqHtml = $faqSectionMatch.Groups[1].Value
    $detailsRegex = [regex]::new(
        '<details[^>]*>[\s\S]*?<summary[^>]*>([\s\S]*?)</summary>([\s\S]*?)</details>',
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    )

    $questionsList = @()
    foreach ($m in $detailsRegex.Matches($faqHtml)) {
        $qText = ConvertTo-PlainText -RawText $m.Groups[1].Value
        $aText = ConvertTo-PlainText -RawText $m.Groups[2].Value
        if ($qText -and $aText) {
            $questionsList += [ordered]@{
                "@type"          = "Question"
                "name"           = $qText
                "acceptedAnswer" = [ordered]@{
                    "@type" = "Answer"
                    "text"  = $aText
                }
            }
        }
    }

    if ($questionsList.Count -gt 0) {
        if ($manualFaqCount -gt 0) {
            Write-Host "  [FAIL] Duplicate FAQPage schema: a manual FAQPage JSON-LD block already exists alongside .ah-faq-section." -ForegroundColor Red
            $schemaConflicts++
        }
        else {
            $faqSchema = [ordered]@{
                "@context"   = "https://schema.org"
                "@type"      = "FAQPage"
                "@id"        = "$baseUrl#faq"
                "url"        = $baseUrl
                "inLanguage" = "en-US"
                "isPartOf"   = [ordered]@{ "@id" = $baseUrl }
                "about"      = [ordered]@{ "@id" = "$baseUrl#article" }
                "author"     = [ordered]@{ "@id" = "https://www.aginghealth.website/#author" }
                "publisher"  = [ordered]@{ "@id" = "https://www.aginghealth.website/#organization" }
                "mainEntity" = $questionsList
            }
            $compactFaq = $faqSchema | ConvertTo-Json -Depth 6 -Compress
            $generatedBlocks += "<script type=`"application/ld+json`">$compactFaq</script>"
            Write-Host "  [OK] Built graph-linked FAQPage schema ($($questionsList.Count) questions)." -ForegroundColor Green
        }
    }
}

$glossarySectionMatch = [regex]::Match(
    $postContent,
    '<section[^>]*class=["''][^"'']*ah-article-glossary[^"'']*["''][^>]*>([\s\S]*?)</section>',
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)

if ($glossarySectionMatch.Success) {
    $glossaryHtml = $glossarySectionMatch.Groups[1].Value
    $termRegex = [regex]::new(
        '<div[^>]*id=["''](term-[^"'']+)["''][^>]*>[\s\S]*?<dt[^>]*>([\s\S]*?)</dt>[\s\S]*?<dd[^>]*>([\s\S]*?)</dd>[\s\S]*?</div>',
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    )

    $termsList = @()
    $glossaryId = "$baseUrl#glossary"

    foreach ($m in $termRegex.Matches($glossaryHtml)) {
        $anchorId = $m.Groups[1].Value.Trim()
        $termName = ConvertTo-PlainText -RawText $m.Groups[2].Value
        $termDesc = ConvertTo-PlainText -RawText $m.Groups[3].Value

        if ($termName -and $termDesc) {
            $termsList += [ordered]@{
                "@type"            = "DefinedTerm"
                "@id"              = "$baseUrl#$anchorId"
                "name"             = $termName
                "description"      = $termDesc
                "inDefinedTermSet" = [ordered]@{ "@id" = $glossaryId }
            }
        }
    }

    if ($termsList.Count -gt 0) {
        if ($manualGlossaryCount -gt 0) {
            Write-Host "  [FAIL] Duplicate DefinedTermSet schema: a manual DefinedTermSet JSON-LD block already exists alongside .ah-article-glossary." -ForegroundColor Red
            $schemaConflicts++
        }
        else {
            $glossarySchema = [ordered]@{
                "@context"         = "https://schema.org"
                "@type"            = "DefinedTermSet"
                "@id"              = $glossaryId
                "url"              = $glossaryId
                "name"             = "$TopicName Medical Glossary"
                "description"      = "Plain-language definitions of key medical and clinical terms referenced in $TopicName."
                "inLanguage"       = "en-US"
                "mainEntityOfPage" = [ordered]@{ "@id" = $baseUrl }
                "subjectOf"        = [ordered]@{ "@id" = "$baseUrl#article" }
                "isPartOf"         = [ordered]@{
                    "@type" = "DefinedTermSet"
                    "@id"   = "https://www.aginghealth.website/p/glossary_36.html#glossary-hub"
                    "name"  = "Aging Health Medical & Senior Wellness Glossary"
                    "url"   = "https://www.aginghealth.website/p/glossary_36.html"
                }
                "hasDefinedTerm"   = $termsList
            }
            $compactGlossary = $glossarySchema | ConvertTo-Json -Depth 6 -Compress
            $generatedBlocks += "<script type=`"application/ld+json`">$compactGlossary</script>"
            Write-Host "  [OK] Built graph-linked DefinedTermSet schema ($($termsList.Count) terms)." -ForegroundColor Green
        }
    }
}

if ($schemaConflicts -gt 0) {
    Write-Host "`nABORTED: Resolve the $schemaConflicts duplicate JSON-LD schema conflict(s) above before compiling for Blogger.`n" -ForegroundColor Red
    exit 1
}

# ==============================================================================
# STEP 4: HARDEN EXISTING MANUAL JSON-LD BLOCKS
# ==============================================================================
$scriptRegex = [regex]::new(
    '<script[^>]*type=["'']application/ld\+json["''][^>]*>([\s\S]*?)</script>',
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)

$manualJsonError = $null
$postContent = $scriptRegex.Replace($postContent, {
        param($match)
        if ($script:manualJsonError) { return $match.Value }
        $rawJson = $match.Groups[1].Value.Trim()
        if ($rawJson -match 'Can''t find substitution|\[post\.|<!--|-->') {
            $script:manualJsonError = "Unresolved Blogger substitution tag or HTML comment inside JSON-LD."
            return $match.Value
        }
        try {
            $parsed = $rawJson | ConvertFrom-Json -ErrorAction Stop
            $minified = $parsed | ConvertTo-Json -Depth 10 -Compress
            return "<script type=`"application/ld+json`">$minified</script>"
        }
        catch {
            $script:manualJsonError = "Invalid JSON-LD syntax in manual script block: $($_.Exception.Message)"
            return $match.Value
        }
    })

if ($manualJsonError) {
    Write-Host "  [FAIL] $manualJsonError" -ForegroundColor Red
    exit 1
}

# ==============================================================================
# STEP 5: CALL generate-post-schemas.ps1, VALIDATE & COPY TO CLIPBOARD
# ==============================================================================
$scriptRoot = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$schemaScript = Join-Path $scriptRoot "generate-post-schemas.ps1"
$validateScript = Join-Path $scriptRoot "validate-jsonld.ps1"

$draftDir = Split-Path -Parent $HtmlFilePath
$postBaseName = [System.IO.Path]::GetFileNameWithoutExtension($HtmlFilePath)
$schemaOutPath = Join-Path $draftDir "$postBaseName.schema.html"
$builtHtmlPath = Join-Path $draftDir "$postBaseName.built.html"

if (Test-Path -LiteralPath $schemaScript -PathType Leaf) {
    & powershell.exe -ExecutionPolicy Bypass -File $schemaScript `
        -HtmlFile $HtmlFilePath `
        -PostUrl $baseUrl `
        -Keywords @($TopicName, "Healthy Aging", "Senior Health") `
        -OutFile $schemaOutPath

    if ($LASTEXITCODE -ne 0) {
        throw "generate-post-schemas.ps1 failed with exit code $LASTEXITCODE"
    }

    $unifiedSchemaBlock = Get-Content -LiteralPath $schemaOutPath -Raw -Encoding UTF8
    $postWithoutOldSchema = [regex]::Replace(
        $postContent,
        '(?is)<script\b[^>]*type\s*=\s*[''"]application/ld\+json[''"][^>]*>[\s\S]*?</script>\s*',
        ''
    ).Trim()

    $extraBlocks = if ($generatedBlocks.Count -gt 0) { "`n" + ($generatedBlocks -join "`n") } else { "" }
    $finalBloggerHtml = "$postWithoutOldSchema`n`n<!-- AUTO-GENERATED-SCHEMA-START -->`n$unifiedSchemaBlock$extraBlocks`n<!-- AUTO-GENERATED-SCHEMA-END -->"
}
else {
    if ($generatedBlocks.Count -gt 0) {
        $schemaWrapper = "<!-- AUTO-GENERATED-SCHEMA-START -->`n" + ($generatedBlocks -join "`n") + "`n<!-- AUTO-GENERATED-SCHEMA-END -->"
        $finalBloggerHtml = "$postContent`n`n$schemaWrapper"
    }
    else {
        $finalBloggerHtml = $postContent
    }
}

[System.IO.File]::WriteAllText($builtHtmlPath, $finalBloggerHtml, [System.Text.UTF8Encoding]::new($false))
$copied = $false
for ($i = 1; $i -le 5; $i++) {
    try {
        $finalBloggerHtml | Set-Clipboard -ErrorAction Stop
        $copied = $true
        break
    } catch {
        Start-Sleep -Milliseconds 150
    }
}

if ($copied) {
    Write-Host "  [OK] Copied final Blogger HTML to clipboard." -ForegroundColor Green
} else {
    Write-Warning "Could not copy to clipboard (locked by another app). Open the generated output file directly."
}

if (Test-Path -LiteralPath $validateScript -PathType Leaf) {
    & powershell.exe -ExecutionPolicy Bypass -File $validateScript -InputFile $builtHtmlPath -ExpectedUrl $baseUrl
    if ($LASTEXITCODE -ne 0) {
        throw "validate-jsonld.ps1 failed on $builtHtmlPath"
    }
}

Write-Host ("-" * 65) -ForegroundColor DarkGray
Write-Host "READY FOR BLOGGER ($auditWarnings warning(s)): Built '$builtHtmlPath' and copied to clipboard!" -ForegroundColor Green
Write-Host "Open Blogger -> Post -> HTML View -> Select All (Ctrl+A) -> Paste (Ctrl+V)." -ForegroundColor Cyan

