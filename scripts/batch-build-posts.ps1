[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$PostsDir = ".\posts",

    [Parameter(Mandatory = $false)]
    [string]$ScriptsDir = ".\scripts",

    [Parameter(Mandatory = $false)]
    [string]$LogDir = ".\logs",

    [Parameter(Mandatory = $false)]
    [switch]$Recurse,

    [Parameter(Mandatory = $false)]
    [switch]$StopOnError
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Resolve key script paths
$buildScript = Join-Path $ScriptsDir "build-blogger-post.ps1"
$jsonLdScript = Join-Path $ScriptsDir "validate-jsonld.ps1"
$bloggerScript = Join-Path $ScriptsDir "validate-blogger-xml.ps1"

if (-not (Test-Path -LiteralPath $PostsDir -PathType Container)) {
    Write-Error "Posts directory not found: $PostsDir"
    exit 1
}

if (-not (Test-Path -LiteralPath $buildScript -PathType Leaf)) {
    Write-Error "Build script not found: $buildScript"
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
if ($Recurse) {
    $gciParams["Recurse"] = $true
}

$files = @(Get-ChildItem @gciParams | Sort-Object FullName)

if ($files.Count -eq 0) {
    Write-Host "No .html or .htm post files found in '$PostsDir'." -ForegroundColor Yellow
    exit 0
}

$totalCount = $files.Count
$passedCount = 0
$failedCount = 0
$failedReport = New-Object System.Collections.Generic.List[string]

Write-Host "Starting batch build across $totalCount post file(s) in '$PostsDir'..." -ForegroundColor Cyan

foreach ($file in $files) {
    $filePath = $file.FullName
    $fileName = $file.Name
    $fileErrors = New-Object System.Collections.Generic.List[string]

    Write-Host "`n--- Processing: $fileName ---" -ForegroundColor White

    # 1. Run build-blogger-post.ps1
    try {
        $buildOutput = & pwsh -NoProfile -ExecutionPolicy Bypass -File $buildScript -InputFile $filePath 2>&1
        if ($LASTEXITCODE -ne 0) {
            $joined = ($buildOutput | ForEach-Object { $_.ToString() }) -join " | "
            $fileErrors.Add("build-blogger-post.ps1 exited with code $LASTEXITCODE ($joined)")
        }
    }
    catch {
        $fileErrors.Add("build-blogger-post.ps1 exception: $($_.Exception.Message)")
    }

    # 2. Run JSON-LD validation if present
    if ((Test-Path -LiteralPath $jsonLdScript -PathType Leaf) -and ($fileErrors.Count -eq 0)) {
        try {
            $jsonOutput = & pwsh -NoProfile -ExecutionPolicy Bypass -File $jsonLdScript -InputFile $filePath 2>&1
            if ($LASTEXITCODE -ne 0) {
                $joined = ($jsonOutput | ForEach-Object { $_.ToString() }) -join " | "
                $fileErrors.Add("validate-jsonld.ps1 exited with code $LASTEXITCODE ($joined)")
            }
        }
        catch {
            $fileErrors.Add("validate-jsonld.ps1 exception: $($_.Exception.Message)")
        }
    }

    # 3. Run Blogger XML / markup validation if present
    if ((Test-Path -LiteralPath $bloggerScript -PathType Leaf) -and ($fileErrors.Count -eq 0)) {
        try {
            $xmlOutput = & pwsh -NoProfile -ExecutionPolicy Bypass -File $bloggerScript -InputFile $filePath 2>&1
            if ($LASTEXITCODE -ne 0) {
                $joined = ($xmlOutput | ForEach-Object { $_.ToString() }) -join " | "
                $fileErrors.Add("validate-blogger-xml.ps1 exited with code $LASTEXITCODE ($joined)")
            }
        }
        catch {
            $fileErrors.Add("validate-blogger-xml.ps1 exception: $($_.Exception.Message)")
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
            $entry = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] FILE: $filePath | ERROR: $err"
            $failedReport.Add($entry)
        }

        if ($StopOnError) {
            Write-Warning "Stopping early because -StopOnError was specified."
            break
        }
    }
}

if ($failedReport.Count -gt 0) {
    $failedReport | Out-File -FilePath $errorLogPath -Encoding UTF8
}

$summaryLines = @(
    "Batch Build Summary ($timestamp)",
    "Posts Directory : $PostsDir",
    "Total Scanned   : $totalCount",
    "Passed          : $passedCount",
    "Failed          : $failedCount",
    "Error Log       : $(if ($failedReport.Count -gt 0) { $errorLogPath } else { 'None (0 errors)' })"
)

$summaryLines | Out-File -FilePath $summaryLogPath -Encoding UTF8
Write-Host "`n==========================================" -ForegroundColor Cyan
$summaryLines | ForEach-Object { Write-Host $_ }
Write-Host "==========================================" -ForegroundColor Cyan

if ($failedCount -gt 0) {
    exit 1
}
exit 0