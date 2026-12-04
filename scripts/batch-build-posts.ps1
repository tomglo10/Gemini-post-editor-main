[CmdletBinding()]
param(
    [string]$PostsDir = ".\posts",
    [string]$RootDir = "",
    [string]$ScriptsDir = "",
    [string]$LogDir = ".\logs",
    [string]$BaseUrl = "https://www.aginghealth.website",
    [switch]$Recurse,
    [switch]$CheckLinks
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($ScriptsDir)) {
    $ScriptsDir = $PSScriptRoot
}
if ([string]::IsNullOrWhiteSpace($RootDir)) {
    $RootDir = Split-Path -Parent $PSScriptRoot
}

function Resolve-PipelineScript {
    param([string]$FileName)
    $candidates = @(
        (Join-Path $RootDir $FileName),
        (Join-Path $ScriptsDir $FileName)
    )
    foreach ($candidate in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return $candidate
        }
    }
    return $null
}

function Test-ScriptSupportsSwitch {
    param(
        [string]$ScriptPath,
        [string]$SwitchName
    )
    if ([string]::IsNullOrWhiteSpace($ScriptPath) -or -not (Test-Path -LiteralPath $ScriptPath -PathType Leaf)) {
        return $false
    }
    $raw = Get-Content -LiteralPath $ScriptPath -Raw -Encoding UTF8
    return ($raw -match "(?im)\[\s*switch\s*\]\s*\`$$SwitchName\b")
}

function Invoke-FallbackLinkCheck {
    param([string]$HtmlPath)

    if (-not (Test-Path -LiteralPath $HtmlPath -PathType Leaf)) {
        return @("Built HTML file not found for link check: $HtmlPath")
    }

    $html = Get-Content -LiteralPath $HtmlPath -Raw -Encoding UTF8
    $urlMatches = [regex]::Matches($html, 'https?://[^\s"''<>()]+')
    $urls = @($urlMatches | ForEach-Object { $_.Value.TrimEnd('.,;:') } | Sort-Object -Unique)

    $linkErrors = New-Object System.Collections.Generic.List[string]
    foreach ($url in $urls) {
        try {
            $resp = Invoke-WebRequest -Uri $url -Method Head -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
            if ($resp.StatusCode -ge 400) {
                $linkErrors.Add("Broken link ($($resp.StatusCode)): $url")
            }
        }
        catch {
            try {
                $resp = Invoke-WebRequest -Uri $url -Method Get -TimeoutSec 12 -UseBasicParsing -ErrorAction Stop
                if ($resp.StatusCode -ge 400) {
                    $linkErrors.Add("Broken link ($($resp.StatusCode)): $url")
                }
            }
            catch {
                $linkErrors.Add("Unreachable link ($url): $($_.Exception.Message)")
            }
        }
    }

    return @($linkErrors)
}

function Get-ExpectedPostUrl {
    param(
        [string]$SourcePath,
        [string]$BuiltPath,
        [string]$BaseName,
        [string]$SiteBaseUrl
    )

    $cleanBase = $SiteBaseUrl.TrimEnd("/")
    $contentParts = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $BuiltPath -PathType Leaf) {
        $contentParts.Add((Get-Content -LiteralPath $BuiltPath -Raw -Encoding UTF8))
    }
    if (Test-Path -LiteralPath $SourcePath -PathType Leaf) {
        $contentParts.Add((Get-Content -LiteralPath $SourcePath -Raw -Encoding UTF8))
    }
    $combined = $contentParts -join "`n"

    $canonicalMatch = [regex]::Match($combined, '<link[^>]+rel=["'']canonical["''][^>]+href=["'']([^"''#?]+)["'']', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if ($canonicalMatch.Success) {
        return $canonicalMatch.Groups[1].Value.Trim()
    }

    $jsonUrlMatch = [regex]::Match($combined, '"url"\s*:\s*"(https?://[^"#?]+\.html)"', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if ($jsonUrlMatch.Success) {
        return $jsonUrlMatch.Groups[1].Value.Trim()
    }

    $slug = $BaseName
    $year = $null
    $month = $null

    $fileDateMatch = [regex]::Match($BaseName, '^(?<year>\d{4})[-_](?<month>\d{2})(?:[-_]\d{2})?[-_](?<slug>.+)$')
    if ($fileDateMatch.Success) {
        $year = $fileDateMatch.Groups["year"].Value
        $month = $fileDateMatch.Groups["month"].Value
        $slug = $fileDateMatch.Groups["slug"].Value
    }
    else {
        $isoDateMatch = [regex]::Match($combined, '"date(?:Published|Modified)"\s*:\s*"(?<year>\d{4})-(?<month>\d{2})-\d{2}')
        if ($isoDateMatch.Success) {
            $year = $isoDateMatch.Groups["year"].Value
            $month = $isoDateMatch.Groups["month"].Value
        }
    }

    if ($year -and $month) {
        return "$cleanBase/$year/$month/$slug.html"
    }

    return "$cleanBase/$slug.html"
}

$buildScript = Resolve-PipelineScript -FileName "build-blogger-post.ps1"
$jsonLdScript = Resolve-PipelineScript -FileName "validate-jsonld.ps1"
$standaloneLinkScript = Resolve-PipelineScript -FileName "check-links.ps1"
$buildSupportsLinks = Test-ScriptSupportsSwitch -ScriptPath $buildScript -SwitchName "CheckLinks"

if (-not $buildScript) {
    Write-Error "Build script not found in '$RootDir' or '$ScriptsDir': build-blogger-post.ps1"
    exit 1
}

if (-not (Test-Path -LiteralPath $PostsDir -PathType Container)) {
    Write-Error "Posts directory not found: $PostsDir"
    exit 1
}

New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
$timestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
$errorLogPath = Join-Path $LogDir "batch-errors-$timestamp.log"
$summaryLogPath = Join-Path $LogDir "batch-summary-$timestamp.txt"

$gciParams = @{
    LiteralPath = $PostsDir
    File        = $true
    Include     = @("*.html", "*.htm")
}
if ($Recurse) { $gciParams["Recurse"] = $true }

$files = @(Get-ChildItem @gciParams | Where-Object { $_.Name -notlike "*.built.html" } | Sort-Object FullName)

if ($files.Count -eq 0) {
    Write-Host "No source .html or .htm post files found in '$PostsDir'." -ForegroundColor Yellow
    exit 0
}

$passedCount = 0
$failedCount = 0
$failedReport = New-Object System.Collections.Generic.List[string]

Write-Host "Using build script : $buildScript" -ForegroundColor DarkGray
if ($jsonLdScript) {
    Write-Host "Using JSON-LD check: $jsonLdScript" -ForegroundColor DarkGray
}
Write-Host "Check links mode   : $(if ($CheckLinks) { 'Enabled' } else { 'Disabled' })" -ForegroundColor DarkGray
Write-Host "Processing $($files.Count) post(s) in '$PostsDir'..." -ForegroundColor Cyan

foreach ($file in $files) {
    $filePath = $file.FullName
    $fileName = $file.Name
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($fileName)
    $builtFile = Join-Path $file.DirectoryName "$baseName.built.html"
    $fileErrors = New-Object System.Collections.Generic.List[string]

    Write-Host "`n--- $fileName ---" -ForegroundColor White

    $buildArgs = @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", $buildScript,
        "-HtmlFilePath", $filePath
    )
    if ($CheckLinks -and $buildSupportsLinks) {
        $buildArgs += "-CheckLinks"
    }

    $buildOut = & powershell.exe @buildArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        $fileErrors.Add("build-blogger-post.ps1 failed (exit $LASTEXITCODE): $(($buildOut | Out-String).Trim())")
    }

    if ($CheckLinks -and (-not $buildSupportsLinks) -and ($fileErrors.Count -eq 0)) {
        if ($standaloneLinkScript) {
            $linkOut = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $standaloneLinkScript -HtmlFilePath $builtFile 2>&1
            if ($LASTEXITCODE -ne 0) {
                $fileErrors.Add("check-links.ps1 failed (exit $LASTEXITCODE): $(($linkOut | Out-String).Trim())")
            }
        }
        else {
            $fallbackIssues = Invoke-FallbackLinkCheck -HtmlPath $builtFile
            foreach ($issue in $fallbackIssues) {
                $fileErrors.Add($issue)
            }
        }
    }

    if (($fileErrors.Count -eq 0) -and $jsonLdScript -and (Test-Path -LiteralPath $builtFile -PathType Leaf)) {
        $expectedUrl = Get-ExpectedPostUrl -SourcePath $filePath -BuiltPath $builtFile -BaseName $baseName -SiteBaseUrl $BaseUrl
        Write-Host "Expected URL       : $expectedUrl" -ForegroundColor DarkGray
        $jsonOut = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $jsonLdScript -InputFile $builtFile -ExpectedUrl $expectedUrl 2>&1
        if ($LASTEXITCODE -ne 0) {
            $fileErrors.Add("validate-jsonld.ps1 failed (exit $LASTEXITCODE): $(($jsonOut | Out-String).Trim())")
        }
    }

    if ($fileErrors.Count -eq 0) {
        $passedCount++
        Write-Host "[PASS] $fileName" -ForegroundColor Green
    }
    else {
        $failedCount++
        Write-Host "[FAIL] $fileName" -ForegroundColor Red
        foreach ($err in $fileErrors) {
            Write-Host "       $err" -ForegroundColor DarkRed
            $failedReport.Add("[$timestamp] $filePath | $err")
        }
    }
}

if ($failedReport.Count -gt 0) {
    $failedReport | Out-File -FilePath $errorLogPath -Encoding UTF8
}

$summary = @(
    "Batch Run : $timestamp",
    "Total     : $($files.Count)",
    "Passed    : $passedCount",
    "Failed    : $failedCount",
    "CheckLinks: $(if ($CheckLinks) { 'Yes' } else { 'No' })",
    "Errors    : $(if ($failedReport.Count -gt 0) { $errorLogPath } else { 'None' })"
)
$summary | Out-File -FilePath $summaryLogPath -Encoding UTF8
Write-Host "`n==========================================" -ForegroundColor Cyan
$summary | ForEach-Object { Write-Host $_ }
Write-Host "==========================================" -ForegroundColor Cyan

if ($failedCount -gt 0) { exit 1 }
exit 0