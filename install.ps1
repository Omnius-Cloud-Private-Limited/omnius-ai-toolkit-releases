# Omnius AI Toolkit Install Script for Windows
# Usage: irm https://raw.githubusercontent.com/Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases/main/install.ps1 | iex
#
# Parameters (set before running):
#   $Version = "4.2.2"  # Install specific version
#   $DryRun = $true      # Preview commands without executing
#   $env:GH_TOKEN = "..."  # OPTIONAL. Downloads come from the PUBLIC releases
#                          # repo, so no token is needed; one only raises the
#                          # anonymous GitHub API rate limit.

if (-not $Version) { $Version = "" }
if (-not $DryRun) { $DryRun = $false }

$ErrorActionPreference = "Continue"

$Repo = "Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases"
$AppName = "Omnius AI Toolkit"
$GithubApi = "https://api.github.com/repos/$Repo/releases"
$script:ReleaseVersion = ""
$script:DownloadUrl = ""
$script:Filename = ""
$script:HasError = $false

# A token enables the private-repo path; without one the public URLs are used.
$script:GhToken = if ($env:GH_TOKEN) { $env:GH_TOKEN } elseif ($env:GITHUB_TOKEN) { $env:GITHUB_TOKEN } else { "" }
function Get-AuthHeaders {
    param([string]$Accept = "application/vnd.github.v3+json")
    $h = @{ "User-Agent" = "Omnius-Installer"; "Accept" = $Accept }
    if ($script:GhToken) { $h["Authorization"] = "Bearer $($script:GhToken)" }
    return $h
}

# Colors helper
function Write-ColorOutput {
    param([string]$ForegroundColor, [string]$Message)
    Write-Host $Message -ForegroundColor $ForegroundColor
}

function Info { Write-ColorOutput "Cyan" "[INFO] $args" }
function Success { Write-ColorOutput "Green" "[OK] $args" }
function Warn { Write-ColorOutput "Yellow" "[WARN] $args" }
function Script-Error {
    Write-ColorOutput "Red" "[ERROR] $args"
    $script:HasError = $true
}

function Wait-AndExit {
    param([int]$ExitCode = 0)
    Write-Host ""
    Write-Host "Press any key to exit..." -ForegroundColor Gray
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
    exit $ExitCode
}

# A version GitHub could plausibly have tagged: 4.6.0, 4.6, 4.6.0-beta.1.
# The download URL is built out of this string, so anything that is not a
# version number is rejected here instead of becoming an unexplained 404.
function Test-VersionString {
    param([string]$Candidate)
    return $Candidate -match '^\d+\.\d+(\.\d+)?([-+][0-9A-Za-z.-]+)?$'
}

# PowerShell 5.1 surfaces a WebException and 7.x an HttpResponseMessage; both
# expose StatusCode as an enum, and neither is present for a DNS or TCP failure.
function Get-ErrorStatusCode {
    param($ErrorRecord)
    try {
        $response = $ErrorRecord.Exception.Response
        if ($response -and $response.StatusCode) { return [int]$response.StatusCode }
    } catch { }
    return 0
}

function Show-NoReleaseError {
    Script-Error "No release has been published to $Repo yet, so there is nothing to install."
    Write-Host "  See https://github.com/$Repo/releases" -ForegroundColor Yellow
}

function Get-ReleaseVersion {
    if ($Version) {
        # Accept "4.6.0" and "v4.6.0" alike - the download URL adds the "v" back,
        # and "vv4.6.0" is a 404 with no useful message.
        $script:ReleaseVersion = $Version -replace "^v", ""
        if (-not (Test-VersionString $script:ReleaseVersion)) {
            Script-Error "Version '$Version' is not a version number. Use something like `$Version = `"4.6.0`""
            return $false
        }
        Info "Using specified version: v$($script:ReleaseVersion)"
        return $true
    }

    Info "Fetching latest version..."

    # Method 1: the releases API. A 404 means no release has been published,
    # which is terminal and distinct from being rate limited.
    try {
        $release = Invoke-RestMethod -Uri "$GithubApi/latest" -Headers (Get-AuthHeaders) -TimeoutSec 10
        $candidate = "$($release.tag_name)" -replace "^v", ""
        if (Test-VersionString $candidate) {
            $script:ReleaseVersion = $candidate
            Info "Latest version: v$($script:ReleaseVersion)"
            return $true
        }
        Warn "Release API returned an unusable tag name: '$($release.tag_name)'"
    } catch {
        $status = Get-ErrorStatusCode $_
        if ($status -eq 404) {
            Show-NoReleaseError
            return $false
        }
        if ($status -eq 0) {
            Warn "Release API unreachable; trying fallbacks..."
        } else {
            Warn "Release API unavailable (HTTP $status); trying fallbacks..."
        }
    }

    # Method 2: updater.json published alongside the release (no API rate limit).
    try {
        $updaterJson = Invoke-RestMethod -Uri "https://github.com/$Repo/releases/latest/download/updater.json" -TimeoutSec 10
        $candidate = "$($updaterJson.version)" -replace "^v", ""
        if (Test-VersionString $candidate) {
            $script:ReleaseVersion = $candidate
            Info "Latest version (from updater.json): v$($script:ReleaseVersion)"
            return $true
        }
    } catch {
        Warn "No updater.json on the latest release; trying the releases redirect..."
    }

    # Method 3: the /releases/latest redirect. 5.1 throws on a 302 that is not
    # followed while 7.x returns the response, so the Location header is read
    # from whichever of the two arrives. With no release published GitHub
    # redirects to the releases LISTING, which has no /tag/ segment - that is
    # what keeps a URL from being mistaken for a version number.
    $redirectUrl = $null
    try {
        $resp = Invoke-WebRequest -Uri "https://github.com/$Repo/releases/latest" -MaximumRedirection 0 -UseBasicParsing -ErrorAction Stop
        $redirectUrl = $resp.Headers.Location
    } catch {
        try { $redirectUrl = $_.Exception.Response.Headers.Location } catch { $redirectUrl = $null }
    }
    if ($redirectUrl -is [array]) { $redirectUrl = $redirectUrl[0] }
    $redirectUrl = "$redirectUrl"

    if ($redirectUrl -match "/tag/v?(.+)$") {
        $candidate = $Matches[1]
        if (Test-VersionString $candidate) {
            $script:ReleaseVersion = $candidate
            Info "Latest version (from redirect): v$($script:ReleaseVersion)"
            return $true
        }
    } elseif ($redirectUrl) {
        Show-NoReleaseError
        return $false
    }

    Script-Error "Failed to determine latest version. Try specifying version manually:"
    Write-Host '  $Version = "4.6.0"; irm https://raw.githubusercontent.com/Omnius-Cloud-Private-Limited/omnius-ai-toolkit-releases/main/install.ps1 | iex' -ForegroundColor Yellow
    return $false
}

function Get-DownloadUrl {
    # NSIS installer: <stem>_4.3.3_x64-setup.exe
    # Releases published before the "Omnius AI Toolkit" rebrand use the older
    # stems, so every stem is offered as a candidate — otherwise a -Version pin
    # to any existing release 404s and is misreported as a network failure.
    $stems = @("Omnius.AI.Toolkit", "Omnius.Toolkit", "Antigravity.Tools")
    $script:CandidateFilenames = @()
    foreach ($stem in $stems) {
        $script:CandidateFilenames += "$($stem)_$($script:ReleaseVersion)_x64-setup.exe"
    }
    $script:BaseUrl = "https://github.com/$Repo/releases/download/v$($script:ReleaseVersion)"
    $script:Filename = $script:CandidateFilenames[0]
    $script:DownloadUrl = "$($script:BaseUrl)/$($script:Filename)"

    Info "Download URL: $($script:DownloadUrl)"
}

function Install-App {
    $tempDir = [System.IO.Path]::GetTempPath()
    $downloadPath = Join-Path $tempDir $script:Filename

    Info "Downloading $AppName v$($script:ReleaseVersion)..."

    if ($DryRun) {
        Write-ColorOutput "Yellow" "[DRY-RUN] Invoke-WebRequest -Uri $($script:DownloadUrl) -OutFile $downloadPath"
    } else {
        # With a token, resolve the release once so assets can be pulled from
        # /releases/assets/<id>, the only endpoint that serves private assets.
        $releaseAssets = $null
        if ($script:GhToken) {
            try {
                $rel = Invoke-RestMethod -Uri "$GithubApi/tags/v$($script:ReleaseVersion)" -Headers (Get-AuthHeaders) -TimeoutSec 15
                $releaseAssets = $rel.assets
            } catch { $releaseAssets = $null }
        }

        $downloaded = $false
        foreach ($candidate in $script:CandidateFilenames) {
            $downloadPath = Join-Path $tempDir $candidate
            $ProgressPreference = 'Continue'

            if ($releaseAssets) {
                $asset = $releaseAssets | Where-Object { $_.name -eq $candidate } | Select-Object -First 1
                if ($asset) {
                    try {
                        Invoke-WebRequest -Uri $asset.url -Headers (Get-AuthHeaders "application/octet-stream") `
                            -OutFile $downloadPath -UseBasicParsing
                        $script:Filename = $candidate
                        $script:DownloadUrl = $asset.url
                        $downloaded = $true
                        break
                    } catch {
                        Remove-Item $downloadPath -ErrorAction SilentlyContinue
                    }
                }
            }

            $url = "$($script:BaseUrl)/$candidate"
            try {
                Invoke-WebRequest -Uri $url -OutFile $downloadPath -UseBasicParsing
                $script:Filename = $candidate
                $script:DownloadUrl = $url
                $downloaded = $true
                break
            } catch {
                Remove-Item $downloadPath -ErrorAction SilentlyContinue
                Warn "Not published under this name: $candidate"
            }
        }
        if (-not $downloaded) {
            if (-not $script:GhToken) {
                Script-Error "Download failed for v$($script:ReleaseVersion). Check that this release exists at $Repo. Tried: $($script:CandidateFilenames -join ', ')"
            } else {
                Script-Error "Download failed for v$($script:ReleaseVersion). Check that this release exists and has assets. Tried: $($script:CandidateFilenames -join ', ')"
            }
            return $false
        }
    }

    # Verify download
    if (-not $DryRun -and -not (Test-Path $downloadPath)) {
        Script-Error "Downloaded file not found at $downloadPath"
        return $false
    }

    Success "Downloaded to $downloadPath"

    Info "Running installer..."

    if ($DryRun) {
        Write-ColorOutput "Yellow" "[DRY-RUN] Start-Process -FilePath $downloadPath -Wait"
    } else {
        try {
            Start-Process -FilePath $downloadPath -Wait
        } catch {
            Script-Error "Installation failed: $_"
            return $false
        }
    }

    # Cleanup
    if (-not $DryRun -and (Test-Path $downloadPath)) {
        Remove-Item $downloadPath -Force
        Info "Cleaned up installer file"
    }

    return $true
}

# Main
Write-Host ""
Write-ColorOutput "Cyan" "========================================"
Write-ColorOutput "Cyan" "    $AppName Installer"
Write-ColorOutput "Cyan" "========================================"
Write-Host ""

# Step 1: Get version
if (-not (Get-ReleaseVersion)) {
    Wait-AndExit 1
}

# Step 2: Build download URL
Get-DownloadUrl

# Step 3: Download and install
if (-not (Install-App)) {
    Wait-AndExit 1
}

if ($script:HasError) {
    Wait-AndExit 1
}

Write-Host ""
Success "Installation complete!"
Write-Host ""
Info "Launch '$AppName' from the Start Menu or desktop shortcut."
Write-Host ""

# Only wait if running interactively
if ($Host.Name -eq "ConsoleHost") {
    Wait-AndExit 0
}
