# PowerShell script to build Windows installer and publish to GitHub Releases
# Requires:
#   - Inno Setup: https://jrsoftware.org/isdl.php
#   - GitHub CLI: https://cli.github.com/ (gh auth login)

param(
    [string]$InnoSetupPath = "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
    [string]$GitHubRepo = "iebb/NekokoLPA2",
    [switch]$SkipBuild = $false,
    [switch]$SkipInstaller = $false
)

$ErrorActionPreference = "Stop"

# Get script directory (root of the project)
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Nlpa2Dir = Join-Path $ScriptDir "NekokoLPA2"

# Get version from pubspec.yaml
$pubspecPath = Join-Path $Nlpa2Dir "pubspec.yaml"
if (-not (Test-Path $pubspecPath)) {
    throw "pubspec.yaml not found at: $pubspecPath"
}

$versionLine = Select-String -Path $pubspecPath -Pattern "^version:" | Select-Object -First 1
if (-not $versionLine) {
    throw "Version not found in pubspec.yaml"
}

$version = ($versionLine.Line -replace "version:\s*", "").Trim()
$versionName = ($version -split "\+")[0]
$buildNumber = ($version -split "\+")[1]
$tagName = "v$version"

Write-Host "=========================================" -ForegroundColor Cyan
Write-Host "  Publishing Windows Build to GitHub" -ForegroundColor Cyan
Write-Host "  Version: $versionName (build $buildNumber)" -ForegroundColor Cyan
Write-Host "  Tag: $tagName" -ForegroundColor Cyan
Write-Host "=========================================" -ForegroundColor Cyan
Write-Host ""

# Check for GitHub CLI
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Host "❌ Error: GitHub CLI (gh) not found" -ForegroundColor Red
    Write-Host "   Install from: https://cli.github.com/" -ForegroundColor Yellow
    Write-Host "   Authenticate: gh auth login" -ForegroundColor Yellow
    exit 1
}

# Check GitHub authentication
Write-Host "[1/5] Checking GitHub authentication..." -ForegroundColor Yellow
try {
    $null = gh auth status 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "GitHub CLI not authenticated"
    }
    Write-Host "✅ GitHub CLI authenticated" -ForegroundColor Green
} catch {
    Write-Host "❌ Error: GitHub CLI not authenticated" -ForegroundColor Red
    Write-Host "   Run: gh auth login" -ForegroundColor Yellow
    exit 1
}

Push-Location $Nlpa2Dir

try {
    # Build Flutter Windows release
    if (-not $SkipBuild) {
        Write-Host ""
        Write-Host "[1.5/5] Ensuring 'std' flavor assets..." -ForegroundColor Yellow
        python3 scripts/prepare_flavor.py std

        Write-Host ""
        Write-Host "[2/5] Building Flutter Windows release..." -ForegroundColor Yellow
        flutter build windows --release "--dart-define=GM_PSK_URL=$env:GM_PSK_URL"
        
        if ($LASTEXITCODE -ne 0) {
            throw "Flutter build failed"
        }
        Write-Host "✅ Flutter build completed" -ForegroundColor Green
    } else {
        Write-Host ""
        Write-Host "[2/5] Skipping Flutter build (--SkipBuild specified)" -ForegroundColor Yellow
    }
    
    # Create installer
    if (-not $SkipInstaller) {
        Write-Host ""
        Write-Host "[3/5] Creating installer with Inno Setup..." -ForegroundColor Yellow
        
        # Check if Inno Setup is installed
        if (-not (Test-Path $InnoSetupPath)) {
            Write-Host "❌ Error: Inno Setup not found at: $InnoSetupPath" -ForegroundColor Red
            Write-Host "   Please install Inno Setup from: https://jrsoftware.org/isdl.php" -ForegroundColor Yellow
            Write-Host "   Or specify the path using -InnoSetupPath parameter" -ForegroundColor Yellow
            throw "Inno Setup not found"
        }
        
        $issFile = Join-Path $Nlpa2Dir "scripts\installer.iss"
        
        if (-not (Test-Path $issFile)) {
            throw "Installer script not found: $issFile"
        }
        
        # Inno Setup resolves paths relative to the .iss file's directory (scripts/)
        # The installer.iss file uses ..\ paths to reference files in the app directory
        & $InnoSetupPath "/DAppVersion=$versionName" "/DAppBuildNumber=$buildNumber" $issFile
        
        if ($LASTEXITCODE -ne 0) {
            throw "Inno Setup compilation failed"
        }
        
        Write-Host "✅ Installer created" -ForegroundColor Green
    } else {
        Write-Host ""
        Write-Host "[3/5] Skipping installer creation (--SkipInstaller specified)" -ForegroundColor Yellow
    }
    
    # Find the installer
    Write-Host ""
    Write-Host "[4/5] Locating installer..." -ForegroundColor Yellow
    
    $installerName = "ee.nekoko.nlpa2.windows-${versionName}-${buildNumber}-setup.exe"
    $outputDir = Join-Path $Nlpa2Dir "build\windows\installer"
    $installerPath = Join-Path $outputDir $installerName
    
    if (-not (Test-Path $installerPath)) {
        # Try default Inno Setup output location
        $defaultOutput = Join-Path $env:USERPROFILE "Documents\Inno Setup Scripts\Output\$installerName"
        if (Test-Path $defaultOutput) {
            $installerPath = $defaultOutput
        } else {
            throw "Installer not found in expected locations: $installerPath or $defaultOutput"
        }
    }
    
    $installerSize = [math]::Round((Get-Item $installerPath).Length / 1MB, 2)
    Write-Host "✅ Installer found: $installerPath ($installerSize MB)" -ForegroundColor Green
    
    # Check if release exists
    Write-Host ""
    Write-Host "[5/5] Publishing to GitHub Releases..." -ForegroundColor Yellow
    
    $releaseExists = $false
    try {
        $null = gh release view $tagName --repo $GitHubRepo 2>&1
        if ($LASTEXITCODE -eq 0) {
            $releaseExists = $true
            Write-Host "📦 Release $tagName already exists, uploading assets..." -ForegroundColor Cyan
        }
    } catch {
        # Release doesn't exist, will create new one
        $releaseExists = $false
    }
    
    if ($releaseExists) {
        # Upload asset to existing release
        Write-Host "   Uploading installer to existing release..." -ForegroundColor Yellow
        
        # Check if asset already exists and remove it first if needed
        $existingAssets = gh release view $tagName --repo $GitHubRepo --json assets --jq '.assets[].name' 2>&1
        if ($LASTEXITCODE -eq 0 -and $existingAssets) {
            $assetNames = $existingAssets | Where-Object { $_ -like "*nlpa2*setup.exe" }
            if ($assetNames) {
                Write-Host "   Removing existing installer asset..." -ForegroundColor Yellow
                foreach ($assetName in $assetNames) {
                    gh release delete-asset $tagName "$assetName" --repo $GitHubRepo --yes 2>&1 | Out-Null
                }
            }
        }
        
        gh release upload $tagName "$installerPath" --repo $GitHubRepo --clobber
        
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to upload asset to GitHub release"
        }
        Write-Host "✅ Installer uploaded to existing release" -ForegroundColor Green
    } else {
        # Create new release
        Write-Host "   Creating new release $tagName..." -ForegroundColor Yellow
        
        # Try to get release notes from CHANGELOG.md (in root directory)
        $changelogPath = Join-Path $ScriptDir "CHANGELOG.md"
        $releaseNotes = ""
        
        if (Test-Path $changelogPath) {
            $changelogContent = Get-Content $changelogPath -Raw
            # Extract the first version section (between ## [version] and next ##)
            $escapedVer = [regex]::Escape($versionName)
            $escapedBuild = [regex]::Escape($buildNumber)
            if ($changelogContent -match "(?s)##\s*\[$escapedVer(\+$escapedBuild)?\](.*?)(?=##|$)") {
                $releaseNotes = $matches[2].Trim()
                # Limit to first 20 lines
                $releaseNotes = ($releaseNotes -split "`n" | Select-Object -First 20) -join "`n"
            }
        }
        
        if ([string]::IsNullOrWhiteSpace($releaseNotes)) {
            $releaseNotes = "Windows installer for NekokoLPA2 $tagName"
        }
        
        # Create release with installer
        gh release create $tagName `
            --repo $GitHubRepo `
            --title "NekokoLPA2 $tagName" `
            --notes $releaseNotes `
            "$installerPath"
        
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to create GitHub release"
        }
        Write-Host "✅ New release created and installer uploaded" -ForegroundColor Green
    }
    
    # Update config.json / Notify build worker
    Write-Host ""
    Write-Host "[6/6] Notifying build worker..." -ForegroundColor Yellow
    
    $configArg = "none"
    
    $downloadUrl = "https://github.com/$GitHubRepo/releases/download/$tagName/$installerName"
    $updateScript = "scripts/update_config_json.py"
    
    Write-Host "   Notifying build worker..." -ForegroundColor DarkGray
    
    python3 $updateScript "$configArg" "windows" "std" "$versionName" "$buildNumber" "$downloadUrl" "$installerPath"
    
    if ($LASTEXITCODE -ne 0) {
        Write-Host "⚠️  Warning: Failed to update metadata" -ForegroundColor Red
    } else {
         Write-Host "✅ Metadata updated" -ForegroundColor Green
    }
    
    Write-Host ""
    Write-Host "=========================================" -ForegroundColor Green
    Write-Host "  ✅ Successfully published to GitHub!" -ForegroundColor Green
    Write-Host "=========================================" -ForegroundColor Green
    Write-Host ""
    Write-Host "Release URL: https://github.com/$GitHubRepo/releases/tag/$tagName" -ForegroundColor Cyan
    Write-Host "Installer: $installerPath ($installerSize MB)" -ForegroundColor Cyan
    
} finally {
    Pop-Location
}
