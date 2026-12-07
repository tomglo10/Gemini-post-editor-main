Set-Location -LiteralPath "C:\Users\tomgl\OneDrive\Documents\Gemini-post-editor-main\Gemini-post-editor-main-main"
New-Item -ItemType Directory -Path ".\scripts" -Force | Out-Null

@'
[CmdletBinding()]
param(
    [string]$PostsDir   = ".\posts",
    [string]$RootDir    = "",
    [string]$ScriptsDir = "",
    [string]$LogDir     = ".\logs",
    [string]$BaseUrl    = "https://www.aginghealth.website",
    [switch]$Recurse,
    [switch]$CheckLinks,
    [switch]$WhatIf
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($ScriptsDir)) { $ScriptsDir = $PSScriptRoot }
if ([string]::IsNullOrWhiteSpace($RootDir))    { $RootDir = Split-Path -Parent $PSScriptRoot }

function Resolve-PipelineScript {
    param([string]$FileName)
    foreach ($dir in @($RootDir, $ScriptsDir)) {
        if (-not [string]::IsNullOrWhiteSpace($dir)) {
            $candidate = Join-Path $dir $FileName
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
        }
    }
    return $null
}

function Clear-ManagedBlocks {
    param([string]$Html)

    $out = $Html

    # 1. Strip all AUTO-GENERATED-SCHEMA comment blocks
    $out = [regex]::Replace($out, '(?is)<!--\s*AUTO-GENERATED-SCHEMA-START\s*-->.*?<!--\s*AUTO-GENERATED-SCHEMA-END\s*-->', '')

    # 2. Keep only the first createScholarlyArticleSchema script block if repeated
    $scriptPat = '(?is)<script\b[^>]*>.*?createScholarlyArticleSchema.*?</script>'
    $scriptMatches = [regex]::Matches($out, $scriptPat)
    if ($scriptMatches.Count -gt 1) {
        $firstEnd = $scriptMatches[0].Index + $scriptMatches[0].Length
        $out = $out.Substring(0, $firstEnd) + [regex]::Replace($out.Substring($firstEnd), $scriptPat, '')
    }

    # 3. Collapse repeated managed sections down to the first copy
    $patterns = @(
        '(?is)<div[^>]*class="[^"]*\bah-author-bar\b[^"]*"[^>]*>.*?</div>',
        '(?is)<section[^>]*\bid="takeaways"[^>]*>.*?</section>',
        '(?is)<section[^>]*class="[^"]*\bah-article-glossary\b[^"]*"[^>]*>.*?</section>',
        '(?is)<section[^>]*class="[^"]*\bah-faq-section\b[^"]*"[^>]*>.*?</section>',
        '(?is)<aside[^>]*\bid="sources"[^>]*>.*?</aside>'
    )

    foreach ($pat in $patterns) {
        $blockMatches = [regex]::Matches($out, $pat)
        if ($blockMatches.Count -gt 1) {
            $firstEnd = $blockMatches[0].Index + $blockMatches[0].Length
            $out = $out.Substring(0, $firstEnd) + [regex]::Replace($out.Substring($firstEnd), $pat, '')
        }
    }

    return $out.Trim()
}

function Format-PostHtml {
    param(
        [string]$Html
    )

    $out = Clear-ManagedBlocks -Html $Html

    $out = [regex]::Replace($out, '(?i)(Written|By)\s+by\s+Tommy\s+T\.\s+Douglas', 'By Tommy T. Douglas')
    if ($out -match 'Tommy\s+T\.\s+Douglas' -and ($out -notmatch '(?i)Independent Amateur Researcher')) {
        $out = [regex]::Replace($out, '(Tommy\s+T\.\s+Douglas)', '$1 - Independent Amateur Researcher &amp; Health Advocate (Not a Clinician)')
    }

    if (($out -match 'class="[^"]*\bah-article-glossary\b') -and ($out -notmatch 'https://www\.aginghealth\.website/p/glossary_36\.html')) {
        $hubNote = '<p>Browse more plain-language definitions on the <a href="https://www.aginghealth.website/p/glossary_36.html">Aging Health Medical Glossary</a>.</p>'
        $out = [regex]::Replace($out, '(?i)(</section>\s*(?=<!--\s*Auto-Compilable FAQ|<section[^>]*class="[^"]*\bah-faq-section\b|<h2))', "$hubNote`n`$1", 1)
    }

    return $out.Trim()
}

function Get-ExpectedPostUrl {
    param(
        [string]$SourcePath,
        [string]$BuiltPath,
        [string]$BaseName,
        [string]$SiteBaseUrl
    )
    $cleanBase = $SiteBaseUrl.TrimEnd("/")
    $combined = ""
    foreach ($p in @($BuiltPath, $SourcePath)) {
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            $combined += "`n" + (Get-Content -LiteralPath $p -Raw -Encoding UTF8)
        }
    }

    $canon = [regex]::Match($combined, '<link[^>]+rel=["'']canonical["''][^>]+href=["'']([^"''#?]+)["'']', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if ($canon.Success) { return $canon.Groups[1].Value.Trim() }

    $articleUrl = [regex]::Match($combined, '"@id"\s*:\s*"(' + [regex]::Escape($cleanBase) + '/[^"#?]+\.html)#article"', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if ($articleUrl.Success) { return $articleUrl.Groups[1].Value.Trim() }

    $slug = $BaseName
    $fileDate = [regex]::Match($BaseName, '^(?<year>\d{4})[-_](?<month>\d{2})(?:[-_]\d{2})?[-_](?<slug>.+)$')
    if ($fileDate.Success) {
        return "$cleanBase/$($fileDate.Groups['year'].Value)/$($fileDate.Groups['month'].Value)/$($fileDate.Groups['slug'].Value).html"
    }

    $isoDate = [regex]::Match($combined, '"date(?:Published|Modified)"\s*:\s*"(?<year>\d{4})-(?<month>\d{2})-\d{2}')
    if ($isoDate.Success) {
        return "$cleanBase/$($isoDate.Groups['year'].Value)/$($isoDate.Groups['month'].Value)/$slug.html"
    }

    return "$cleanBase/$slug.html"
}

$buildScript  = Resolve-PipelineScript -FileName "build-blogger-post.ps1"
$jsonLdScript = Resolve-PipelineScript -FileName "validate-jsonld.ps1"

if (-not $buildScript) {
    Write-Error "Build script not found in '$RootDir' or '$ScriptsDir': build-blogger-post.ps1"
    exit 1
}
if (-not (Test-Path -LiteralPath $PostsDir -PathType Container)) {
    Write-Error "Posts directory not found: $PostsDir"
    exit 1
}

New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
$timestamp      = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
$errorLogPath   = Join-Path $LogDir "normalize-errors-$timestamp.log"
$summaryLogPath = Join-Path $LogDir "normalize-summary-$timestamp.txt"

$gciParams = @{ LiteralPath = $PostsDir; File = $true; Include = @("*.html", "*.htm") }
if ($Recurse) { $gciParams["Recurse"] = $true }

$files = @(Get-ChildItem @gciParams | Where-Object { $_.Name -notlike "*.built.html" } | Sort-Object FullName)
if ($files.Count -eq 0) {
    Write-Host "No source .html or .htm files found in '$PostsDir'." -ForegroundColor Yellow
    exit 0
}

$passed = 0
$failed = 0
$errorLines = New-Object System.Collections.Generic.List[string]

Write-Host "Scanning $($files.Count) post file(s) (WhatIf: $WhatIf)..." -ForegroundColor Cyan

foreach ($file in $files) {
    $filePath  = $file.FullName
    $fileName  = $file.Name
    $baseName  = [System.IO.Path]::GetFileNameWithoutExtension($fileName)
    $builtFile = Join-Path $file.DirectoryName "$baseName.built.html"
    $postErrs  = New-Object System.Collections.Generic.List[string]

    try {
        $rawHtml = Get-Content -LiteralPath $filePath -Raw -Encoding UTF8
        $cleanHtml = Format-PostHtml -Html $rawHtml

        if ($cleanHtml -ne $rawHtml) {
            if (-not $WhatIf) {
                Set-Content -LiteralPath $filePath -Value $cleanHtml -Encoding UTF8
            }
            Write-Host "[UPDATED] $fileName" -ForegroundColor Yellow
        }
        else {
            Write-Host "[CLEAN]   $fileName" -ForegroundColor DarkGray
        }

        if (-not $WhatIf) {
            $buildArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $buildScript, "-HtmlFilePath", $filePath)
            if ($CheckLinks) { $buildArgs += "-CheckLinks" }

            $buildOut = & powershell.exe @buildArgs 2>&1
            if ($LASTEXITCODE -ne 0) {
                $postErrs.Add("build-blogger-post.ps1 exit $LASTEXITCODE : $(($buildOut | Out-String).Trim())")
            }

            if (($postErrs.Count -eq 0) -and $jsonLdScript -and (Test-Path -LiteralPath $builtFile -PathType Leaf)) {
                $expectedUrl = Get-ExpectedPostUrl -SourcePath $filePath -BuiltPath $builtFile -BaseName $baseName -SiteBaseUrl $BaseUrl
                $jsonOut = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $jsonLdScript -InputFile $builtFile -ExpectedUrl $expectedUrl 2>&1
                if ($LASTEXITCODE -ne 0) {
                    $postErrs.Add("validate-jsonld.ps1 exit $LASTEXITCODE : $(($jsonOut | Out-String).Trim())")
                }
            }
        }
    }
    catch {
        $postErrs.Add("Exception: $($_.Exception.Message)")
    }

    if ($postErrs.Count -eq 0) {
        $passed++
        Write-Host "[PASS]    $fileName" -ForegroundColor Green
    }
    else {
        $failed++
        Write-Host "[FAIL]    $fileName" -ForegroundColor Red
        foreach ($e in $postErrs) {
            Write-Host "          $e" -ForegroundColor DarkRed
            $errorLines.Add("[$timestamp] $filePath | $e")
        }
    }
}

if ($errorLines.Count -gt 0) {
    $errorLines | Out-File -FilePath $errorLogPath -Encoding UTF8
}

$summary = @(
    "Run Time : $timestamp",
    "Total    : $($files.Count)",
    "Passed   : $passed",
    "Failed   : $failed",
    "WhatIf   : $WhatIf",
    "Error Log: $(if ($errorLines.Count -gt 0) { $errorLogPath } else { 'None' })"
)
$summary | Out-File -FilePath $summaryLogPath -Encoding UTF8
Write-Host "`n----------------------------------------" -ForegroundColor Cyan
$summary | ForEach-Object { Write-Host $_ }
Write-Host "----------------------------------------" -ForegroundColor Cyan

if ($failed -gt 0) { exit 1 }
exit 0
'@ | Set-Content -LiteralPath ".\scripts\normalize-all-posts.ps1" -Encoding UTF8

$tokens = $null
$errors = $null
[System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path ".\scripts\normalize-all-posts.ps1").Path, [ref]$tokens, [ref]$errors) | Out-Null
"Parser errors: $($errors.Count)"