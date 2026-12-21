<#
.SYNOPSIS
    Reads the Aging Health Blogger Atom summary feed, finds posts published
    (or updated) within the lookback window, and submits them to Bing's
    JSON URL Submission API while respecting live daily/monthly quotas.
#>

param(
    [string]$SiteUrl = "https://www.aginghealth.website",
    [int]$HoursBack = 24,
    [switch]$IncludeUpdated,
    [switch]$Force,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

# --- 1. Load Bing API key from Process or User environment variable ---
$apiKey = if ($env:BING_WEBMASTER_API_KEY) {
    $env:BING_WEBMASTER_API_KEY
}
else {
    [Environment]::GetEnvironmentVariable("BING_WEBMASTER_API_KEY", "User")
}
if ($apiKey) { $apiKey = $apiKey.Trim() }

if (-not $DryRun -and [string]::IsNullOrWhiteSpace($apiKey)) {
    Write-Host "Missing API key. Set User environment variable 'BING_WEBMASTER_API_KEY' and restart VS Code." -ForegroundColor Red
    exit 1
}

# --- 2. Load local submission history to prevent duplicate pings ---
$historyFile = Join-Path $PSScriptRoot ".pinged-urls.json"
$pingedHistory = @{}
if (Test-Path -LiteralPath $historyFile) {
    try {
        $raw = Get-Content -LiteralPath $historyFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($raw) {
            foreach ($prop in $raw.PSObject.Properties) {
                $pingedHistory[$prop.Name] = $prop.Value
            }
        }
    }
    catch {
        Write-Warning "Could not parse $historyFile; starting with an empty history."
        $pingedHistory = @{}
    }
}

# --- 3. Fetch and parse the lightweight Blogger summary Atom feed ---
$cleanSiteUrl = $SiteUrl.TrimEnd("/")
$bingSiteUrl = "$cleanSiteUrl/"
$feedUrl = "$cleanSiteUrl/feeds/posts/summary?alt=atom&redirect=false&start-index=1&max-results=25"
Write-Host "Checking Blogger feed: $feedUrl" -ForegroundColor Cyan

try {
    $response = Invoke-WebRequest -Uri $feedUrl -UseBasicParsing -TimeoutSec 15
    [xml]$xml = $response.Content
}
catch {
    Write-Host "Failed to fetch Blogger feed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

$ns = New-Object System.Xml.XmlNamespaceManager($xml.NameTable)
$ns.AddNamespace("atom", "http://www.w3.org/2005/Atom")

$cutoff = (Get-Date).ToUniversalTime().AddHours(-$HoursBack)
$urlsToSubmit = New-Object System.Collections.Generic.List[string]

$entries = $xml.SelectNodes("//atom:entry", $ns)
foreach ($entry in $entries) {
    $pubNode = $entry.SelectSingleNode("atom:published", $ns)
    $updNode = $entry.SelectSingleNode("atom:updated", $ns)
    if (-not $pubNode -or -not $updNode) { continue }

    $pubDate = ([DateTimeOffset]::Parse($pubNode.InnerText)).UtcDateTime
    $updDate = ([DateTimeOffset]::Parse($updNode.InnerText)).UtcDateTime

    $isRecent = ($pubDate -ge $cutoff) -or ($IncludeUpdated -and ($updDate -ge $cutoff))
    if (-not $isRecent) { continue }

    $linkNode = $entry.SelectSingleNode("atom:link[@rel='alternate' and @type='text/html']", $ns)
    if (-not $linkNode) { continue }

    $postUrl = $linkNode.GetAttribute("href")
    if ([string]::IsNullOrWhiteSpace($postUrl)) { continue }

    if (-not $Force -and $pingedHistory.ContainsKey($postUrl)) {
        $shouldReping = $false
        if ($IncludeUpdated) {
            try {
                $lastPingDate = ([DateTimeOffset]::Parse([string]$pingedHistory[$postUrl])).UtcDateTime
                $shouldReping = ($updDate -gt $lastPingDate)
            }
            catch {
                $shouldReping = $false
            }
        }
        if (-not $shouldReping) {
            Write-Host "  [Skipped - already pinged] $postUrl" -ForegroundColor DarkGray
            continue
        }
    }

    if (-not $urlsToSubmit.Contains($postUrl)) {
        $urlsToSubmit.Add($postUrl)
    }
}

if ($urlsToSubmit.Count -eq 0) {
    Write-Host "No new posts found in the last $HoursBack hours. Nothing to submit." -ForegroundColor Yellow
    exit 0
}

Write-Host "Found $($urlsToSubmit.Count) URL(s) ready for Bing URL Submission:" -ForegroundColor Green
$urlsToSubmit | ForEach-Object { Write-Host "  + $_" -ForegroundColor White }

if ($DryRun) {
    Write-Host "[DryRun] Skipping Bing API calls and history update." -ForegroundColor Magenta
    exit 0
}

# --- 4. Check live Bing quota and submit batch via JSON REST API ---
$encodedSite = [uri]::EscapeDataString($bingSiteUrl)
$encodedKey = [uri]::EscapeDataString($apiKey)

try {
    $quotaUri = "https://ssl.bing.com/webmaster/api.svc/json/GetUrlSubmissionQuota?siteUrl=$encodedSite&apikey=$encodedKey"
    $quotaResp = Invoke-RestMethod -Method Get -Uri $quotaUri -TimeoutSec 20
    if (-not $quotaResp -or $null -eq $quotaResp.d) {
        throw "Unexpected quota response format from Bing."
    }

    $dailyQuota = [int]$quotaResp.d.DailyQuota
    $monthlyQuota = [int]$quotaResp.d.MonthlyQuota
    $available = [Math]::Min($dailyQuota, $monthlyQuota)

    Write-Host "Bing quota available: Daily=$dailyQuota | Monthly=$monthlyQuota" -ForegroundColor Cyan
    if ($available -le 0) {
        Write-Host "Bing URL submission quota is exhausted (0 remaining). Skipping submission." -ForegroundColor Yellow
        exit 0
    }

    $batchToSubmit = @($urlsToSubmit | Select-Object -First $available)
    if ($batchToSubmit.Count -lt $urlsToSubmit.Count) {
        $deferred = $urlsToSubmit.Count - $batchToSubmit.Count
        Write-Host "Capping batch to $available URL(s) due to quota ($deferred deferred for next run)." -ForegroundColor Yellow
    }

    $submitUri = "https://ssl.bing.com/webmaster/api.svc/json/SubmitUrlBatch?apikey=$encodedKey"
    $payload = @{
        siteUrl = $bingSiteUrl
        urlList = @($batchToSubmit)
    } | ConvertTo-Json -Depth 3 -Compress
    $payloadBytes = [System.Text.Encoding]::UTF8.GetBytes($payload)

    Invoke-RestMethod -Method Post -Uri $submitUri `
        -ContentType "application/json; charset=utf-8" `
        -Body $payloadBytes -TimeoutSec 20 | Out-Null

    Write-Host "Bing URL Submission succeeded for $($batchToSubmit.Count) URL(s)." -ForegroundColor Green

    # --- 5. Record only the URLs actually submitted ---
    $nowIso = (Get-Date).ToUniversalTime().ToString("o")
    foreach ($u in $batchToSubmit) {
        $pingedHistory[$u] = $nowIso
    }
    $pingedHistory | ConvertTo-Json -Depth 2 | Set-Content -LiteralPath $historyFile -Encoding UTF8
}
catch {
    $errDetail = $_.Exception.Message
    if ($_.Exception.Response) {
        try {
            $reader = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())
            $bodyText = $reader.ReadToEnd()
            $reader.Close()
            if (-not [string]::IsNullOrWhiteSpace($bodyText)) {
                $errDetail = "$errDetail | Response: $bodyText"
            }
        }
        catch { }
    }
    Write-Host "Bing submission failed: $errDetail" -ForegroundColor Red
    exit 1
}