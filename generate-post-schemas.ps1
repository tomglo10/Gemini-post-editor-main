<#
.SYNOPSIS
  Generates a single unified JSON-LD @graph block for Aging Health (aginghealth.website) posts.
.EXAMPLE
  .\generate-post-schemas.ps1 -PostUrl "https://www.aginghealth.website/2026/11/screen-time-social-media-mental-health.html" -Title "Screen Time, Social Media & Senior Mental Health (2026)"
  .\generate-post-schemas.ps1 -HtmlFile ".\draft.html" -PostUrl "https://www.aginghealth.website/2026/11/screen-time-social-media-mental-health.html" -OutFile ".\schema.jsonld.html"
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$PostUrl,

    [Parameter(Mandatory = $false)]
    [string]$Title = "",

    [Parameter(Mandatory = $false)]
    [string]$Description = "",

    [Parameter(Mandatory = $false)]
    [string]$HtmlFile = "",

    [Parameter(Mandatory = $false)]
    [string]$ImageUrl = "",

    [Parameter(Mandatory = $false)]
    [string[]]$Keywords = @("Healthy Aging", "Senior Health", "Longevity"),

    [Parameter(Mandatory = $false)]
    [string]$DatePublished = "",

    [Parameter(Mandatory = $false)]
    [string]$DateModified = "",

    [Parameter(Mandatory = $false)]
    [string]$OutFile = ""
)

$ErrorActionPreference = "Stop"

$siteRoot = "https://www.aginghealth.website"
$websiteId = "$siteRoot/#website"
$orgId = "$siteRoot/#organization"
$authorId = "$siteRoot/#author"
$logoUrl = "https://blogger.googleusercontent.com/img/a/AVvXsEhhRgXmD9WJGoVS9mZeYrYgjPP51QuDYymcAllb5BsccdGTcGmio9baiCZS0cKizu_7PgEmd0G7bjecbkvbnf5X_Y_0uw_Unjysd-kcEHX-jzTy-VTu3wCI0iOHRvwwJZ2-fAULWMYAql4me4A4kqFol4a_uEELVUWN_-nh2MVrxU8MURH2opHS1ypODkGO=s300"
$authorUrl = "$siteRoot/p/about-researcher.html"

$qAny = '["' + "'" + ']'

function ConvertTo-CanonicalUrl {
    param([string]$RawUrl)
    $clean = ($RawUrl -replace '\?m=\d+$', '').Trim()
    if ($clean -notmatch '^https?://') {
        $clean = "$siteRoot/" + $clean.TrimStart('/')
    }
    $clean = $clean -replace '^http://www\.aginghealth\.website', $siteRoot
    $clean = $clean -replace '^https?://aginghealth\.website', $siteRoot
    return $clean
}

function ConvertTo-SafeIsoDate {
    param(
        [string]$Candidate,
        [string]$Fallback
    )
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $Fallback }
    if ($Candidate -match "Can't find substitution|\[post\.|<!--|-->") { return $Fallback }
    $trimmed = $Candidate.Trim()
    $parsed = [datetimeoffset]::MinValue
    if ([datetimeoffset]::TryParse($trimmed, [ref]$parsed)) {
        return $trimmed
    }
    return $Fallback
}

$canonicalUrl = ConvertTo-CanonicalUrl -RawUrl $PostUrl
$articleId = "$canonicalUrl#article"
$takeawaysId = "$canonicalUrl#takeaways"
$caseStudyId = "$canonicalUrl#case-study"
$sourcesId = "$canonicalUrl#sources"

$htmlContent = ""
if ($HtmlFile -and (Test-Path -LiteralPath $HtmlFile -PathType Leaf)) {
    $htmlContent = Get-Content -LiteralPath $HtmlFile -Raw -Encoding UTF8
}

if (-not $Title -and $htmlContent -match '<h1[^>]*>([\s\S]*?)</h1>') {
    $Title = [System.Net.WebUtility]::HtmlDecode(([regex]::Replace($Matches[1], '<[^>]+>', '') -replace '\s+', ' ')).Trim()
}
if (-not $Title) { $Title = "Aging Health Article" }

if (-not $Description -and ($htmlContent -match ('<meta[^>]+name=' + $qAny + 'description' + $qAny + '[^>]+content=' + $qAny + '([^"'']+)' + $qAny))) {
    $Description = [System.Net.WebUtility]::HtmlDecode($Matches[1].Trim())
}
if (-not $Description) {
    $Description = "Evidence-based healthy aging and medical research guide for older adults and caregivers on Aging Health."
}

if (-not $ImageUrl -and ($htmlContent -match ('<img[^>]+src=' + $qAny + '([^"'']+)' + $qAny))) {
    $ImageUrl = $Matches[1].Trim()
}
if (-not $ImageUrl) {
    $ImageUrl = $logoUrl
}

if (-not $DatePublished -and ($htmlContent -match '"datePublished"\s*:\s*"([^"]+)"')) {
    $DatePublished = $Matches[1].Trim()
}
elseif (-not $DatePublished -and ($htmlContent -match ('<time[^>]+datetime=' + $qAny + '([^"'']+)' + $qAny))) {
    $DatePublished = $Matches[1].Trim()
}

$defaultIso = (Get-Date).ToString("yyyy-MM-ddTHH:mm:sszzz")
$safePublished = ConvertTo-SafeIsoDate -Candidate $DatePublished -Fallback $defaultIso
$safeModified = ConvertTo-SafeIsoDate -Candidate $DateModified -Fallback $safePublished

$takeawayItems = @()
if ($htmlContent -match ('(?s)<div[^>]*id=' + $qAny + 'takeaways' + $qAny + '[^>]*>.*?<ul[^>]*>(.*?)</ul>')) {
    $liMatches = [regex]::Matches($Matches[1], '(?s)<li[^>]*>(.*?)</li>')
    $pos = 0
    foreach ($m in $liMatches) {
        $pos++
        $plain = [regex]::Replace($m.Groups[1].Value, '<[^>]+>', ' ')
        $plain = [System.Net.WebUtility]::HtmlDecode(($plain -replace '\s+', ' ')).Trim()
        if ($plain) {
            $takeawayItems += @{
                "@type"    = "ListItem"
                "position" = $pos
                "name"     = $plain
            }
        }
    }
}

$sourceItems = @()
if ($htmlContent -match ('(?s)<div[^>]*id=' + $qAny + 'sources' + $qAny + '[^>]*>.*?<ol[^>]*>(.*?)</ol>')) {
    $liMatches = [regex]::Matches($Matches[1], '(?s)<li[^>]*>(.*?)</li>')
    $pos = 0
    foreach ($m in $liMatches) {
        $pos++
        $rawLi = $m.Groups[1].Value
        $href = ""
        if ($rawLi -match ('href=' + $qAny + '([^"'']+)' + $qAny)) { $href = $Matches[1].Trim() }
        $plain = [regex]::Replace($rawLi, '<[^>]+>', ' ')
        $plain = [System.Net.WebUtility]::HtmlDecode(($plain -replace '\s+', ' ')).Trim()
        if ($plain) {
            $entry = @{
                "@type"    = "ListItem"
                "position" = $pos
                "name"     = $plain
            }
            if ($href -match '^https?://') { $entry["url"] = $href }
            $sourceItems += $entry
        }
    }
}

$hasCaseStudy = $htmlContent -match ('id=' + $qAny + 'case-study' + $qAny)

$breadcrumbList = @(
    @{ "@type" = "ListItem"; "position" = 1; "name" = "Home"; "item" = "$siteRoot/" }
)
$crumbPos = 2
foreach ($kw in $Keywords) {
    if (-not [string]::IsNullOrWhiteSpace($kw)) {
        $cleanKw = $kw.Trim()
        $encodedKw = [Uri]::EscapeDataString($cleanKw)
        $breadcrumbList += @{
            "@type"    = "ListItem"
            "position" = $crumbPos
            "name"     = $cleanKw
            "item"     = "$siteRoot/search/label/$encodedKw"
        }
        $crumbPos++
    }
}
$breadcrumbList += @{
    "@type"    = "ListItem"
    "position" = $crumbPos
    "name"     = $Title
    "item"     = $canonicalUrl
}

$hasPartList = @()
if ($takeawayItems.Count -gt 0) { $hasPartList += @{ "@id" = $takeawaysId } }
if ($hasCaseStudy) { $hasPartList += @{ "@id" = $caseStudyId } }
if ($sourceItems.Count -gt 0) { $hasPartList += @{ "@id" = $sourcesId } }

$articleNode = [ordered]@{
    "@type"            = @("BlogPosting", "MedicalWebPage")
    "@id"              = $articleId
    "url"              = $canonicalUrl
    "mainEntityOfPage" = @{
        "@type" = "WebPage"
        "@id"   = $canonicalUrl
    }
    "name"             = $Title
    "headline"         = $Title
    "description"      = $Description
    "inLanguage"       = "en-US"
    "datePublished"    = $safePublished
    "dateModified"     = $safeModified
    "author"           = @{ "@id" = $authorId }
    "publisher"        = @{ "@id" = $orgId }
    "image"            = @{
        "@type"  = "ImageObject"
        "url"    = $ImageUrl
        "width"  = 1200
        "height" = 630
    }
    "keywords"         = @($Keywords)
    "medicalAudience"  = @(
        @{ "@type" = "MedicalAudience"; "audienceType" = "Patients" }
        @{ "@type" = "MedicalAudience"; "audienceType" = "Caregivers" }
    )
    "about"            = @(
        @{ "@type" = "MedicalCondition"; "name" = "Healthy Aging" }
        @{ "@type" = "MedicalCondition"; "name" = "Preventive Healthcare" }
    )
    "speakable"        = @{
        "@type"       = "SpeakableSpecification"
        "cssSelector" = @(".post-title", ".key-takeaways", ".bottom-line-box", ".article-conclusion")
    }
}
if ($hasPartList.Count -gt 0) {
    $articleNode["hasPart"] = $hasPartList
}

$graph = @(
    [ordered]@{
        "@type"           = "WebSite"
        "@id"             = $websiteId
        "url"             = "$siteRoot/"
        "name"            = "Aging Health"
        "description"     = "Evidence-based health education for seniors covering longevity, cognitive health, inflammation, nutrition, and disease prevention."
        "inLanguage"      = "en-US"
        "publisher"       = @{ "@id" = $orgId }
        "potentialAction" = @{
            "@type"       = "SearchAction"
            "target"      = @{
                "@type"       = "EntryPoint"
                "urlTemplate" = "$siteRoot/search?q={search_term_string}"
            }
            "query-input" = "required name=search_term_string"
        }
    },
    [ordered]@{
        "@type"  = "Organization"
        "@id"    = $orgId
        "name"   = "Aging Health"
        "url"    = "$siteRoot/"
        "logo"   = @{
            "@type" = "ImageObject"
            "url"   = $logoUrl
        }
        "sameAs" = @(
            "https://www.facebook.com/profile.php?id=61584397654016",
            "https://www.pinterest.com/tdouglas0381/",
            "https://www.linkedin.com/in/tommydouglas/"
        )
    },
    [ordered]@{
        "@type"       = "Person"
        "@id"         = $authorId
        "name"        = "Tommy T. Douglas"
        "url"         = $authorUrl
        "jobTitle"    = "Independent Health Researcher and Publisher"
        "description" = "Independent health researcher and health advocate translating peer-reviewed clinical research into accessible healthy aging education for older adults and caregivers."
        "knowsAbout"  = @("Healthy Aging", "Longevity", "Metabolic Health", "Cognitive Health", "Inflammation", "Senior Nutrition")
        "sameAs"      = @("https://www.linkedin.com/in/tommydouglas/")
        "worksFor"    = @{ "@id" = $orgId }
    },
    $articleNode
)

if ($takeawayItems.Count -gt 0) {
    $graph += [ordered]@{
        "@type"           = "ItemList"
        "@id"             = $takeawaysId
        "name"            = "Key Takeaways - $Title"
        "isPartOf"        = @{ "@id" = $articleId }
        "itemListElement" = $takeawayItems
    }
}

if ($hasCaseStudy) {
    $graph += [ordered]@{
        "@type"       = "CreativeWork"
        "@id"         = $caseStudyId
        "name"        = "Illustrative Case Example - $Title"
        "description" = "Composite educational scenario for older adults and caregivers on Aging Health."
        "author"      = @{ "@id" = $authorId }
        "isPartOf"    = @{ "@id" = $articleId }
    }
}

if ($sourceItems.Count -gt 0) {
    $graph += [ordered]@{
        "@type"           = "ItemList"
        "@id"             = $sourcesId
        "name"            = "Trusted Medical and Clinical Sources"
        "isPartOf"        = @{ "@id" = $articleId }
        "itemListElement" = $sourceItems
    }
}

$graph += [ordered]@{
    "@type"           = "BreadcrumbList"
    "@id"             = "$canonicalUrl#breadcrumb"
    "itemListElement" = $breadcrumbList
}

$payload = [ordered]@{
    "@context" = "https://schema.org"
    "@graph"   = $graph
}

$jsonBody = $payload | ConvertTo-Json -Depth 10
$wrappedOutput = "<script type=`"application/ld+json`">`n$jsonBody`n</script>"

if ($OutFile) {
    $resolvedOut = if ([System.IO.Path]::IsPathRooted($OutFile)) {
        $OutFile
    }
    else {
        Join-Path (Get-Location).Path $OutFile
    }
    [System.IO.File]::WriteAllText($resolvedOut, $wrappedOutput, [System.Text.UTF8Encoding]::new($false))
    Write-Host "Wrote unified JSON-LD schema to $resolvedOut" -ForegroundColor Green
}
else {
    Write-Output $wrappedOutput
}