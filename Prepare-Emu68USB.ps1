#requires -Version 5.1
<#
.SYNOPSIS
  Stage the nine experimental Emu68 / Neptune cold-start USB ROM modules.
.DESCRIPTION
  Uses the same workspace as Build-CustomROM.ps1. Looks for pinned LHA
  archives under Downloads, or downloads exactly those assets from their
  upstream GitHub releases if absent. Verifies both archives before extracting.
  No AmigaOS files are included or downloaded. Requires 7-Zip.
.EXAMPLE
  .\Prepare-Emu68USB.ps1
.EXAMPLE
  .\Prepare-Emu68USB.ps1 -DriversArchive C:\Downloads\emu68-drivers-2.4.2.lha -NeptuneArchive C:\Downloads\Neptune-6.5-040.lha
#>
[CmdletBinding()]
param(
    [string]$Root = $PSScriptRoot,
    [string]$DriversArchive,
    [string]$NeptuneArchive,
    [string]$SevenZip,
    [switch]$Offline,
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
$Root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Root)
$downloadDir = Join-Path $Root 'Downloads'
$extraDir = Join-Path $Root 'CustomROM-Additional'
foreach ($dir in @($downloadDir, $extraDir)) {
    New-Item -Path $dir -ItemType Directory -Force | Out-Null
}

$packages = @(
    @{
        Key = 'drivers'; Repo = 'rondoval/emu68-driver-stack'
        Name = 'emu68-drivers-2.4.2.lha'
        Sha256 = '313870030427aaea8bfe33bf71ae8c15ea86931ea35ae74a6b8b772e69eeb6a2'
        Local = $DriversArchive
    },
    @{
        Key = 'neptune'; Repo = 'rondoval/neptune-usb-stack'
        Name = 'Neptune-6.5-040.lha'
        Sha256 = '7aa7b423ca25008b02d81e9008a348ca45f2343dc7ccf4e1a170a3f08146dfb5'
        Local = $NeptuneArchive
    }
)
# This order reproduces the previously measured E0 assembly layout.
$modules = @(
    @{ Package = 'neptune'; Path = 'LIBS/neptune.library' },
    @{ Package = 'neptune'; Path = 'DEVS/USBClasses/hubss.usbclass' },
    @{ Package = 'neptune'; Path = 'DEVS/USBClasses/hub.usbclass' },
    @{ Package = 'neptune'; Path = 'DEVS/USBClasses/massstorage.usbclass' },
    @{ Package = 'neptune'; Path = 'DEVS/USBClasses/bootmouse.usbclass' },
    @{ Package = 'neptune'; Path = 'DEVS/USBClasses/bootkeyboard.usbclass' },
    @{ Package = 'neptune'; Path = 'ROM/usbromstart' },
    @{ Package = 'drivers'; Path = 'LIBS/bcmpcie.library' },
    @{ Package = 'drivers'; Path = 'DEVS/USBHardware/xhci.device' }
)

function Assert-ArchiveHash([string]$Path, [hashtable]$Package) {
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
    if ($actual -ine $Package.Sha256) {
        throw "SHA256 mismatch for $Path. Expected $($Package.Sha256), got $actual. No modules have been copied."
    }
}

function Get-PinnedArchive([hashtable]$Package) {
    if ($Package.Local) {
        $path = (Resolve-Path -LiteralPath $Package.Local).ProviderPath
        Assert-ArchiveHash $path $Package
        return $path
    }
    $path = Join-Path $downloadDir $Package.Name
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        Assert-ArchiveHash $path $Package
        return $path
    }
    $releasePage = "https://github.com/$($Package.Repo)/releases"
    if ($Offline) {
        throw "Missing $path. Obtain the pinned archive from $releasePage or pass its path explicitly."
    }
    Write-Host "Finding $($Package.Name) in $releasePage ..."
    $asset = $null
    try {
        # Search releases rather than assuming a tag naming convention.
        for ($page = 1; $page -le 10 -and -not $asset; $page++) {
            $url = "https://api.github.com/repos/$($Package.Repo)/releases?per_page=100&page=$page"
            $releases = Invoke-RestMethod -Uri $url -Headers @{
                'User-Agent' = 'AmigaCustomROMBuilder'
                'Accept' = 'application/vnd.github+json'
            }
            foreach ($release in $releases) {
                $matches = @($release.assets | Where-Object { $_.name -ceq $Package.Name })
                if ($matches.Count -gt 1) { throw 'Ambiguous release asset name.' }
                if ($matches.Count -eq 1) { $asset = $matches[0]; break }
            }
            if ($releases.Count -lt 100) { break }
        }
        if (-not $asset) { throw 'Pinned release asset not found.' }
        $uri = [uri]$asset.browser_download_url
        $expectedPrefix = "/$($Package.Repo)/releases/download/"
        if ($uri.Scheme -ne 'https' -or $uri.Host -ne 'github.com' -or
            -not $uri.AbsolutePath.StartsWith($expectedPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Unexpected upstream asset URL.'
        }
    } catch {
        throw "Could not locate $($Package.Name): $($_.Exception.Message) Download it from $releasePage into Downloads or pass a local archive."
    }
    $temp = "$path.$([guid]::NewGuid().ToString('N')).partial"
    try {
        Write-Host "Downloading $($Package.Name) ..."
        Invoke-WebRequest -Uri $uri -OutFile $temp -UseBasicParsing
        Assert-ArchiveHash $temp $Package
        Move-Item -LiteralPath $temp -Destination $path
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
    }
    return $path
}

if ($SevenZip) {
    $SevenZip = (Resolve-Path -LiteralPath $SevenZip).ProviderPath
} else {
    $cmd = Get-Command 7z.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { $SevenZip = $cmd.Source }
    else {
        foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
            if (-not $base) { continue }
            $candidate = Join-Path $base '7-Zip\7z.exe'
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                $SevenZip = $candidate
                break
            }
        }
    }
}
if (-not $SevenZip -or -not (Test-Path -LiteralPath $SevenZip -PathType Leaf)) {
    throw '7-Zip is required to extract LHA files. Install it from https://www.7-zip.org/ or specify -SevenZip C:\path\to\7z.exe.'
}

# GitHub and the archive publishers retain their own licence notices.
Write-Host 'Preparing pinned Emu68 2.4.2 / Neptune 6.5-040 archives; review their upstream licences before use.'
$archivePaths = @{}
foreach ($package in $packages) {
    $archivePaths[$package.Key] = Get-PinnedArchive $package
    Write-Host "Verified $($package.Name) (SHA256)"
}

$stage = Join-Path $downloadDir ("USB-stage-" + [guid]::NewGuid().ToString('N'))
New-Item -Path $stage -ItemType Directory | Out-Null
try {
    $extracted = @{}
    foreach ($package in $packages) {
        $destination = Join-Path $stage $package.Key
        New-Item -Path $destination -ItemType Directory | Out-Null
        & $SevenZip x "-o$destination" -y -- $archivePaths[$package.Key] | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "7-Zip failed extracting $($package.Name) (exit $LASTEXITCODE)." }
        $extracted[$package.Key] = @(Get-ChildItem -LiteralPath $destination -File -Recurse)
    }

    $plan = @()
    foreach ($module in $modules) {
        $suffix = '/' + $module.Path
        $matches = @($extracted[$module.Package] | Where-Object {
            $_.FullName.Replace('\','/').EndsWith($suffix, [StringComparison]::OrdinalIgnoreCase)
        })
        if ($matches.Count -ne 1) {
            throw "Expected exactly one $($module.Path) in $($module.Package); found $($matches.Count)."
        }
        $file = $matches[0]
        $name = [IO.Path]::GetFileName($module.Path)
        $dest = Join-Path $extraDir $name
        if ($file.Length -le 0) { throw "Empty module: $($file.FullName)" }
        $copy = $true
        if (Test-Path -LiteralPath $dest) {
            if (-not (Test-Path -LiteralPath $dest -PathType Leaf)) { throw "Destination is not a file: $dest" }
            if ((Get-FileHash -LiteralPath $dest).Hash -eq (Get-FileHash -LiteralPath $file.FullName).Hash) {
                $copy = $false
            } elseif (-not $Force) {
                throw "Existing module differs: $dest. No modules copied. Back up the file and rerun with -Force if you want to replace it."
            }
        }
        $plan += [pscustomobject]@{ Source = $file.FullName; Destination = $dest; Name = $name; Bytes = $file.Length; Copy = $copy }
    }
    $total = ($plan | Measure-Object -Property Bytes -Sum).Sum
    # The exact Hunk input byte count from the previous measured build.
    if ($total -ne 528764) { throw "Unexpected aggregate module size: $total bytes (expected 528764)." }
    foreach ($entry in $plan) {
        if ($entry.Copy) {
            Copy-Item -LiteralPath $entry.Source -Destination $entry.Destination -Force:$Force
            Write-Host "Copied $($entry.Name) ($($entry.Bytes) bytes)"
        } else {
            Write-Host "Already present: $($entry.Name)"
        }
    }
    $others = @(Get-ChildItem -LiteralPath $extraDir -File | Where-Object { $_.Name -notin $plan.Name })
    if ($others.Count) {
        Write-Warning "Other components remain in CustomROM-Additional: $($others.Name -join ', '). The USB-only build had just 12,988 spare bytes after ROM relocation; remove unnecessary modules (especially ExtendedROMProbe.hunk, which halts the machine)."
    }
    Write-Host ""
    Write-Host "Ready: $($plan.Count) modules ($total bytes on disk) in $extraDir"
    Write-Host 'Next: run Build-CustomROM.ps1 -PatchUSB and select your A1200 Kickstart ROM.'
    Write-Host 'Patched ROM boot screen verified in WinUAE. Actual USB cold boot on PiStorm32-Lite / Pi 4B still needs testing.'
    Write-Host 'Keep matching Neptune disk installation and USBStart for full Workbench HID.'
} finally {
    Remove-Item -LiteralPath $stage -Recurse -Force
}

