#requires -Version 5.1
<#
.SYNOPSIS
  Build an extended 1 MiB or personalised 512 KiB Amiga Kickstart ROM from a legal 3.2.x ROM.
.DESCRIPTION
  Default root: the folder containing this script (the cloned repository).
  No Python, Git or Linux needed to run the builder.
  The first run installs Capitoline if missing. Its official download page is
  HTTP-only; the default download is the pinned release 2025.04.05.
  Inspect and approve the archive before extracting/running it.
  Use -CapitolineZip for an archive obtained separately or -CapitolineUrl
  for its direct archive URL. -ExpectedSha256 checks a trusted published hash.
  Use -UpdateCapitoline to replace an older installation (retains a backup).
  Run -ListOnly to list ROMs without installing anything.
  Use -BootText to optionally add a personalised line below the boot credits.
  Use -DiskLabel to customise the animated floppy label.
  Use -PatchUSB to skip Neptune ROM startup when the Emu68
  device-tree resource is absent (WinUAE tested; PiStorm USB pending).
  Use -UsbDiagnostic to isolate USB modules.
  Use -NoCustom with -BootText or -DiskLabel to patch an original 512 KiB source directly,
  without installing Capitoline or adding any extended ROM components.
  Only known 3.2.x Kickstart headers are accepted; Capitoline must know the
  actual source ROM and component relocations.
.EXAMPLE
  .\Build-CustomROM.ps1
.EXAMPLE
  .\Build-CustomROM.ps1 -Rom A1200.47.115.rom
.EXAMPLE
  .\Build-CustomROM.ps1 -CapitolineZip C:\Downloads\Capitoline.zip
#>
[CmdletBinding()]
param(
    [string]$Root = $PSScriptRoot,
    [string]$Rom,
    [string]$CapitolineZip,
    [uri]$CapitolineUrl,
    [string]$ExpectedSha256,
    [string]$BootText,
    [string]$DiskLabel,
    [switch]$NoCustom,
    [Alias('OptionalUSB')]
    [switch]$PatchUSB,
    [ValidateSet('SkipStartup','SkipXhci','SkipPcie','NoUSB')]
    [string]$UsbDiagnostic,
    [switch]$UpdateCapitoline,
    [switch]$ListOnly
)
$ErrorActionPreference = 'Stop'
if (-not [IO.Path]::IsPathRooted($Root)) {
    $Root = Join-Path (Get-Location).Path $Root
}
$Root = [IO.Path]::GetFullPath($Root)
$capDir = Join-Path $Root 'Capitoline'
$romDir = Join-Path $Root 'ROMs'
$extraDir = Join-Path $Root 'CustomROM-Additional'
$outputDir = Join-Path $Root 'CustomROM-Output'
$downloadDir = Join-Path $Root 'Downloads'
$officialPage = [uri]'http://capitoline.twocatsblack.com/index.php/download/'
$defaultCapitolineUrl = [uri]'http://capitoline.twocatsblack.com/wp-content/uploads/2025/04/Capitoline.Release.2025.04.05.zip'
$bankSize = 524288
$versions = @{
    '47.96' = '3.2'
    '47.102' = '3.2.1'
    '47.111' = '3.2.2 / 3.2.2.1'
    '47.115' = '3.2.3'
}
foreach ($dir in @($Root, $romDir, $extraDir, $outputDir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}

function Get-RomInfo([System.IO.FileInfo]$File) {
    $version = 'Unknown'
    if ($File.Length -ge 16) {
        $stream = $File.OpenRead()
        try {
            $b = New-Object byte[] 16
            if ($stream.Read($b, 0, 16) -eq 16 -and
                $b[0] -eq 17 -and $b[2] -eq 78 -and $b[3] -eq 249) {
                $major = 256 * [int]$b[12] + [int]$b[13]
                $minor = 256 * [int]$b[14] + [int]$b[15]
                $version = "$major.$minor"
            }
        }
        finally { $stream.Dispose() }
    }
    [pscustomobject]@{
        File = $File
        Version = $version
        OS = $versions[$version]
        Supported = ($File.Length -eq $bankSize -and $versions.ContainsKey($version))
    }
}

function Get-CapRoot([string]$Directory) {
    if (-not (Test-Path -LiteralPath $Directory -PathType Container)) { return }
    $direct = Join-Path $Directory 'CapCLI.exe'
    if (Test-Path -LiteralPath $direct -PathType Leaf) { return $Directory }
    $found = @(Get-ChildItem -LiteralPath $Directory -Recurse -File -Filter 'CapCLI.exe' |
        Sort-Object -Property FullName)
    if ($found.Count -eq 1) { return $found[0].DirectoryName }
    if ($found.Count -gt 1) { throw "Multiple CapCLI.exe installations under $Directory." }
}

function Select-Number([int]$Count, [string]$Prompt) {
    while ($true) {
        $answer = Read-Host "$Prompt (1-$Count, or Q to quit)"
        if ($answer -eq 'q') { throw 'Cancelled.' }
        $n = 0
        if ([int]::TryParse($answer, [ref]$n) -and $n -ge 1 -and $n -le $Count) {
            return ($n - 1)
        }
        Write-Warning 'Invalid selection.'
    }
}

function Install-Capitoline {
    New-Item -ItemType Directory -Path $downloadDir -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    if ($CapitolineZip) {
        $zip = (Get-Item -LiteralPath $CapitolineZip).FullName
    }
    else {
        $uri = $CapitolineUrl
        if (-not $uri) { $uri = $defaultCapitolineUrl }
        if (-not $uri.IsAbsoluteUri -or $uri.Scheme -notin @('http','https')) {
            throw 'Supply an absolute HTTP or HTTPS download URL.'
        }
        if ($uri.Scheme -eq 'http') {
            Write-Warning 'The publisher uses unencrypted HTTP. The archive could be modified in transit.'
        }
        $zip = Join-Path $downloadDir "Capitoline-$stamp.zip"
        Write-Host "Downloading $uri"
        Invoke-WebRequest -UseBasicParsing -Uri $uri -OutFile $zip -TimeoutSec 180
    }

    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    Write-Host "Archive: $zip"
    Write-Host "SHA256: $hash"
    if ($ExpectedSha256) {
        if ($ExpectedSha256 -notmatch '^[0-9a-fA-F]{64}$' -or $hash -ne $ExpectedSha256) {
            throw 'Archive SHA256 does not match the expected hash.'
        }
    } else {
        Write-Warning 'No independently verified SHA256 supplied. The displayed hash alone does not authenticate the archive.'
        if ((Read-Host 'If you trust the archive source, type INSTALL to extract and use it') -cne 'INSTALL') {
            throw 'Installation cancelled.'
        }
    }

    $stage = Join-Path $downloadDir "Capitoline-stage-$stamp"
    Expand-Archive -LiteralPath $zip -DestinationPath $stage
    $newRoot = Get-CapRoot $stage
    if (-not $newRoot) { throw "No Windows CapCLI.exe was found in the extracted archive: $stage" }
    if (-not (Test-Path -LiteralPath (Join-Path $newRoot 'Components\BinaryChunks\1Mb_Scantable.3.2.bin') -PathType Leaf)) {
        throw 'The downloaded archive lacks the required 3.2 scan-table component.'
    }
    # Preserve and display the publisher's original licence notices.
    $noticeFiles = @(Get-ChildItem -LiteralPath $newRoot -File |
        Where-Object { $_.Name -match '^(licen[cs]e|copying|eula|copyright|notice|terms)([._ -].*)?$' })
    foreach ($docsName in @('Docs', 'Documentation')) {
        $docsDir = Join-Path $newRoot $docsName
        if (Test-Path -LiteralPath $docsDir -PathType Container) {
            $noticeFiles += @(Get-ChildItem -LiteralPath $docsDir -File |
                Where-Object { $_.Name -match '^(licen[cs]e|copying|eula|copyright|notice|terms)([._ -].*)?$' })
        }
    }
    if ($noticeFiles.Count -eq 0) {
        Write-Warning 'No obvious licence file was found. Check the official publisher site and bundled documentation.'
    } else {
        Write-Host 'Publisher licence and notice files:'
        foreach ($notice in $noticeFiles) {
            Write-Host "--- $($notice.FullName) ---"
            if ($notice.Extension -in @('', '.txt', '.md') -and $notice.Length -le 131072) {
                Get-Content -LiteralPath $notice.FullName | Out-Host
            } else {
                Write-Host 'Review this file separately in an appropriate viewer.'
            }
        }
    }
    Write-Host "Official Capitoline website: $officialPage"
    if ((Read-Host 'After reviewing the applicable Capitoline terms, type REVIEWED to continue') -cne 'REVIEWED') {
        throw 'Installation cancelled before adopting the extracted files.'
    }
    # Rename existing installation rather than delete it.
    $backup = $null
    if (Test-Path -LiteralPath $capDir) {
        $backup = "$capDir-backup-$stamp"
        Move-Item -LiteralPath $capDir -Destination $backup
    }
    try {
        Move-Item -LiteralPath $newRoot -Destination $capDir
    } catch {
        if ($backup -and -not (Test-Path -LiteralPath $capDir)) {
            Move-Item -LiteralPath $backup -Destination $capDir
        }
        throw
    }
    return $capDir
}

function CapQuote([string]$Value) {
    if ($Value -match '["\r\n\$]' -or $Value -match '[^\x20-\x7E]') {
        throw "Unsupported character in Capitoline path: $Value"
    }
    return '"' + $Value.Replace('\', '/') + '"'
}

function Read-Bank([string]$Stem) {
    $path = @($Stem, "$Stem.rom", "$Stem.bin") |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
        Select-Object -First 1
    if (-not $path) { throw "Capitoline did not write bank $Stem." }
    [byte[]]$bytes = [IO.File]::ReadAllBytes($path)
    if ($bytes.Length -ne $bankSize) { throw "Incorrect bank size: $path" }
    return ,$bytes
}

function Test-KickChecksum([byte[]]$Bytes) {
    # Big-endian 32-bit one's-complement sum with end-around carry.
    [uint64]$sum = 0
    [uint64]$max = 4294967295
    for ($n = 0; $n -lt $Bytes.Length; $n += 4) {
        [uint64]$word = ([uint64]$Bytes[$n] * 16777216) +
            ([uint64]$Bytes[$n+1] * 65536) +
            ([uint64]$Bytes[$n+2] * 256) + [uint64]$Bytes[$n+3]
        $sum += $word
        if ($sum -gt $max) { $sum -= $max }
    }
    return ($sum -eq $max)
}

function Show-RomPreparationHelp {
    Write-Host ""
    Write-Host 'No supported source ROMs are available yet.' -ForegroundColor Yellow
    if ($NoCustom) {
        Write-Host 'How to personalise an original 512 KiB Kickstart ROM:'
    } else {
        Write-Host 'How to build your first custom 1 MiB Kickstart ROM:'
    }
    Write-Host '  1. Use an original, legally obtained 512 KiB Kickstart 3.2.x image.'
    Write-Host '     For AmigaOS 3.2.3, extract the ROM for your Amiga model from'
    Write-Host '     your licensed Hyperion update archive (e.g. A1200.47.115.rom).'
    Write-Host '     Alternatively, use a permitted dump of your original ROM.'
    Write-Host '     The file must be decoded, unswapped and exactly 524288 bytes.'
    Write-Host "  2. Copy that ROM into:"
    Write-Host "     $romDir"
    if ($NoCustom) {
        Write-Host '  3. Run the text-only patch and select the ROM by number:'
        Write-Host ('     & "' + $PSCommandPath + '" -NoCustom -BootText "Your text"')
        Write-Host "  4. Test the resulting 512 KiB ROM from $outputDir in WinUAE."
    } else {
        Write-Host "  3. Optionally put ROM-compatible libraries and devices into:"
        Write-Host "     $extraDir"
        Write-Host '     Leave this folder empty for the first boot test.'
        Write-Host '  4. Run the builder again and select the ROM by number:'
        Write-Host ('     & "' + $PSCommandPath + '"')
        Write-Host "  5. Test the resulting 1 MiB ROM from $outputDir in WinUAE."
    }
    Write-Host ''
    Write-Host 'No ROM images are supplied or downloaded by this project.'
}

# Normal runs perform dependency setup even if the ROM directory is empty.
# -ListOnly and -NoCustom deliberately do not install, update or execute Capitoline.
if (-not $ListOnly -and -not $NoCustom) {
    $capRoot = Get-CapRoot $capDir
    if (-not $capRoot -or $UpdateCapitoline) {
        $capRoot = Install-Capitoline
    }
    $capExe = Join-Path $capRoot 'CapCLI.exe'
    $scan = Join-Path $capRoot 'Components\BinaryChunks\1Mb_Scantable.3.2.bin'
    $header = Join-Path $capRoot 'Components\BinaryChunks\ROMHeader_E0'
    if (-not (Test-Path -LiteralPath $header -PathType Leaf)) { $header += '.bin' }
    foreach ($path in @($capExe, $scan, $header)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Required Capitoline component missing: $path. Install a recent complete release."
        }
    }
    Write-Host "Using Capitoline at $capRoot"
    Write-Host 'Python and the GitHub builder are not needed for this build.'
}

# Only complete, supported 512 KiB source ROMs belong in the numbered menu.
# Skip chip halves, combined ROMs and unsupported Kickstart headers entirely.
$files = @(Get-ChildItem -LiteralPath $romDir -File -Recurse |
    Where-Object { $_.Length -eq $bankSize } |
    Sort-Object -Property FullName)
$roms = @($files | ForEach-Object { Get-RomInfo $_ } |
    Where-Object { $_.Supported })
Write-Host "`nSupported ROMs in $romDir"
for ($i = 0; $i -lt $roms.Count; $i++) {
    $r = $roms[$i]
    $relative = $r.File.FullName.Substring($romDir.TrimEnd('\').Length + 1)
    Write-Host ('{0,3}. {1} | {2} KiB | {3} | AmigaOS {4}' -f
        ($i+1), $relative, ($r.File.Length / 1024), $r.Version, $r.OS)
}
if (-not $Rom -and $roms.Count -eq 0) {
    if (-not $ListOnly -and -not $NoCustom) {
        Write-Host ''
        Write-Host 'Initial setup is complete. Capitoline is ready.' -ForegroundColor Green
    }
    Show-RomPreparationHelp
    return
}
if ($ListOnly) { return }
$hasBootText = $PSBoundParameters.ContainsKey('BootText')
$hasDiskLabel = $PSBoundParameters.ContainsKey('DiskLabel')
if (($PatchUSB -or $UsbDiagnostic) -and $NoCustom) {
    throw 'USB experiments require a 1 MiB build (omit -NoCustom).'
}
if ($PatchUSB -and $UsbDiagnostic) {
    throw 'Choose either -PatchUSB or -UsbDiagnostic, not both.'
}
if ($NoCustom -and -not ($hasBootText -or $hasDiskLabel)) {
    throw 'Use -NoCustom with -BootText "Your text" or -DiskLabel "Your text" to personalise a 512 KiB ROM.'
}
if ($Rom) {
    $path = if ([IO.Path]::IsPathRooted($Rom)) { $Rom } else { Join-Path $romDir $Rom }
    $selected = Get-RomInfo (Get-Item -LiteralPath $path)
} else {
    $selected = $roms[(Select-Number $roms.Count 'Select original boot ROM')]
}
if (-not $selected.Supported) {
    throw 'Select an original 512 KiB Kickstart 3.2.x ROM with a supported version.'
}
$sourceBytes = [IO.File]::ReadAllBytes($selected.File.FullName)
if (-not (Test-KickChecksum $sourceBytes)) {
    throw 'Source ROM checksum failed. Supply an unmodified, decoded and unswapped ROM.'
}
Write-Host "Selected $($selected.File.FullName) (Kickstart $($selected.Version))"

# Standalone 512 KiB mode: patch the validated original bytes directly,
# without any Capitoline interaction, scantable changes or additional modules.
if ($NoCustom) {
    Write-Host 'Personalisation-only build: ignoring CustomROM-Additional and Capitoline.'
    . (Join-Path $PSScriptRoot 'BootText.ps1')
    [byte[]]$personalised = $sourceBytes
    $suffix = '-512K'
    # The label patch must run before the boot-credits geometry is expanded.
    if ($hasDiskLabel) {
        . (Join-Path $PSScriptRoot 'DiskLabel.ps1')
        [byte[]]$personalised = Set-KickstartDiskLabel $personalised $DiskLabel
        $suffix += '-DiskLabel'
    }
    if ($hasBootText) {
        [byte[]]$personalised = Set-KickstartBootText $personalised $BootText
        $suffix += '-BootText'
    }
    if ($personalised.Length -ne $bankSize -or -not (Test-KickChecksum $personalised)) {
        throw 'Personalised 512 KiB ROM validation failed.'
    }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $baseName = $selected.File.BaseName + $suffix
    $run = Join-Path $outputDir "$baseName-build-$stamp"
    New-Item -ItemType Directory -Path $run | Out-Null
    $buildDir = Join-Path $run 'Build'
    New-Item -ItemType Directory -Path $buildDir | Out-Null
    $inputRecord = @($selected.File.FullName, 'Mode: 512 KiB direct personalisation')
    if ($hasBootText) { $inputRecord += 'BootText: ' + $BootText }
    if ($hasDiskLabel) { $inputRecord += 'DiskLabel: ' + $DiskLabel }
    $inputRecord | Set-Content -LiteralPath (Join-Path $buildDir 'Inputs.txt') -Encoding UTF8
    $outPath = Join-Path $run "$baseName.rom"
    [IO.File]::WriteAllBytes($outPath, $personalised)
    Write-Host "`nBuild complete (512 KiB ROM checksum verified):" -ForegroundColor Green
    Write-Host "  $outPath"
    Write-Host 'Test the ROM in WinUAE or a compatible 512 KiB Kickstart target before deployment.'
    return
}

$modules = @(Get-ChildItem -LiteralPath $extraDir -File |
    Sort-Object -Property Name)
# Preserve the measured Neptune 6.5-040 / Emu68 2.4.2 layout when all nine
# USB coldstart components are present. Other builds retain alphabetical order.
$usbOrder = @('neptune.library', 'hubss.usbclass', 'hub.usbclass',
    'massstorage.usbclass', 'bootmouse.usbclass', 'bootkeyboard.usbclass',
    'usbromstart', 'bcmpcie.library', 'xhci.device')
$missingUsb = @($usbOrder | Where-Object { $_ -notin $modules.Name })
if ($missingUsb.Count -eq 0) {
    $orderedUsb = @(foreach ($name in $usbOrder) { $modules | Where-Object Name -EQ $name })
    $otherModules = @($modules | Where-Object { $_.Name -notin $usbOrder })
    $modules = @($orderedUsb + $otherModules)
    if ($otherModules.Count) {
        Write-Warning 'USB ROM modules leave very little free E0 space. Check any additional modules.'
    }
}
if ($PatchUSB -or $UsbDiagnostic) {
    if ($missingUsb.Count -ne 0) {
        throw "First run Prepare-Emu68USB.ps1. Missing: $($missingUsb -join ', ')"
    }
    if ($modules.Name -contains 'ExtendedROMProbe.hunk') {
        throw 'Remove ExtendedROMProbe.hunk before USB experiments; it deliberately halts the machine.'
    }
}
if ($PatchUSB -and $modules.Count -ne $usbOrder.Count) {
    throw 'The experimental resource guard currently requires exactly the nine prepared USB modules (no other additions).'
}
if ($UsbDiagnostic) {
    $excluded = @(switch ($UsbDiagnostic) {
        'SkipStartup' { 'usbromstart' }
        'SkipXhci' { 'usbromstart'; 'xhci.device' }
        'SkipPcie' { 'usbromstart'; 'xhci.device'; 'bcmpcie.library' }
        'NoUSB' { $usbOrder }
    })
    $modules = @($modules | Where-Object { $_.Name -notin $excluded })
    Write-Warning "USB diagnostic $UsbDiagnostic (omitted: $($excluded -join ', ')); source files remain untouched."
}
if ($modules.Count -eq 0) {
    Write-Host 'No additional components: building a boot-test ROM with an empty extended bank.'
} else {
    Write-Host "Extended bank components ($($modules.Count)):"
    foreach ($m in $modules) { Write-Host "  $($m.Name)" }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$baseName = $selected.File.BaseName + '-1MB'
if ($PatchUSB) { $baseName += '-PatchUSB' }
if ($UsbDiagnostic) { $baseName += '-USB-' + $UsbDiagnostic }
$run = Join-Path $outputDir "$baseName-build-$stamp"
New-Item -ItemType Directory -Path $run | Out-Null
$buildDir = Join-Path $run 'Build'
New-Item -ItemType Directory -Path $buildDir | Out-Null
# Stage inputs in Capitoline's normal scan directories. Keep original files
# untouched and use unique staging folders to avoid overwriting other modules.
$sourceStageRel = "ROMs/CustomROM-Input-$stamp"
$extraStageRel = "Components/CustomROM-Additional-$stamp"
$sourceStage = Join-Path $capRoot $sourceStageRel
$extraStage = Join-Path $capRoot $extraStageRel
New-Item -ItemType Directory -Path $sourceStage, $extraStage | Out-Null
Copy-Item -LiteralPath $selected.File.FullName -Destination $sourceStage
foreach ($m in $modules) { Copy-Item -LiteralPath $m.FullName -Destination $extraStage }
$sourceArg = CapQuote "$sourceStageRel/$($selected.File.Name)"
# Retain a record of where all staged files came from.
@($selected.File.FullName) + @($modules | ForEach-Object { $_.FullName }) |
    Set-Content -LiteralPath (Join-Path $buildDir 'Inputs.txt') -Encoding UTF8
if ($PatchUSB) { 'Mode: PatchUSB (conditional Neptune startup)' | Add-Content -LiteralPath (Join-Path $buildDir 'Inputs.txt') -Encoding UTF8 }
if ($UsbDiagnostic) { ('USB diagnostic: ' + $UsbDiagnostic) | Add-Content -LiteralPath (Join-Path $buildDir 'Inputs.txt') -Encoding UTF8 }
$f8 = Join-Path $buildDir 'Boot-F8'
$e0 = Join-Path $buildDir 'Extended-E0'
$parts = $selected.Version.Split('.')
$versionHex = '0x{0:X4}{1:X4}' -f [int]$parts[0], [int]$parts[1]

# Rebuild from the original on every run. Preserve the existing scan exclusions
# and redirect exec to the standard Capitoline replacement scantable.
$cli = @(
    'newrom 512k 255'
    'rom 0'
    'rombase 0xF80000'
    "add $sourceArg exec.library"
    ('add ' + (CapQuote 'Components/BinaryChunks/1Mb_Scantable.3.2.bin'))
    'var ENDSKIP romdata $exec.library.(ROMTAG.ENDSKIP) 4'
    'var ENDSKIP mid 2'
    'patch $1Mb_Scantable.3.2.bin.(START) 0x00F80000$ENDSKIP'
    'var STSTART $1Mb_Scantable.3.2.bin.(START)'
    'var STSTART add $ROMBASE'
    'find $exec.library 0x00F80000$ENDSKIP00F800000100000000F0000000F80000FFFFFFFF'
    'var FIND add $ROMBASE'
    'find $exec.library $FIND'
    'patch $FIND $STSTART'
    "add $sourceArg *"
    'add checksum'
    'add size'
    'add vectors'
    'checksum'
    'rom'
    ('saverom ' + (CapQuote $f8))
    'newrom 512k 255'
    'rom 1'
    'rombase 0xE00000'
    ('add ' + (CapQuote ('Components/BinaryChunks/' + [IO.Path]::GetFileName($header))))
    ('patch $(KICKSTARTVERSION) ' + $versionHex)
)
foreach ($m in $modules) {
    $cli += 'add ' + (CapQuote "$extraStageRel/$($m.Name)")
}
$cli += @(
    'add checksum'
    'add size'
    'add vectors'
    'checksum'
    'rom'
    ('saverom ' + (CapQuote $e0))
    'exit'
)

$scriptFile = Join-Path $buildDir 'Capitoline.txt'
$logFile = Join-Path $buildDir 'Capitoline.log'
$stderrFile = Join-Path $buildDir 'Capitoline.stderr.log'
$cli | Set-Content -LiteralPath $scriptFile -Encoding ASCII
Write-Host "`nBuilding fresh ROM banks..."
$p = Start-Process -FilePath $capExe -WorkingDirectory $capRoot `
    -RedirectStandardInput $scriptFile -RedirectStandardOutput $logFile `
    -RedirectStandardError $stderrFile -PassThru -Wait -NoNewWindow
$log = Get-Content -LiteralPath $logFile -Raw
$stderr = Get-Content -LiteralPath $stderrFile -Raw
Write-Host $log
if ($stderr) { Write-Host $stderr }
if ($p.ExitCode -ne 0 -or "$log`n$stderr" -match '(?im)^\s*(?:>+\s*)?(error\b|fatal\b)' -or
    "$log`n$stderr" -match '(?i)unknown, no ini|out of bounds|not enough space') {
    throw "Capitoline failed. Review $logFile. If the original ROM is unknown, update Capitoline."
}
if ($log -notmatch 'Patch position is in component number \d+ \(exec\.library\)' -or
    $log -notmatch 'Patch position is in component number \d+ \(1Mb_Scantable\.3\.2(?:\.bin)?\)') {
    throw "Both scantable patches could not be confirmed; see $logFile."
}

[byte[]]$boot = Read-Bank $f8
[byte[]]$ext = Read-Bank $e0
if (-not (Test-KickChecksum $boot)) { throw 'F8 bank checksum failed.' }
if (-not (Test-KickChecksum $ext)) { throw 'E0 bank checksum failed.' }
# Verify the F8 version field still matches the selected source.
for ($i = 12; $i -lt 16; $i++) {
    if ($boot[$i] -ne $sourceBytes[$i]) { throw 'F8 ROM version changed unexpectedly.' }
}

# Guard only the final relocated Neptune ROM startup entry, not other residents.
if ($PatchUSB) {
    . (Join-Path $PSScriptRoot 'PatchUSB.ps1')
    [byte[]]$ext = Set-PatchedUsbStartup $ext
    if (-not (Test-KickChecksum $ext)) { throw 'PatchUSB E0 validation failed.' }
}

# Apply optional personalisation after Capitoline relocation and validation.
# The source ROM and extended bank remain unchanged.
if ($hasBootText -or $hasDiskLabel) {
    . (Join-Path $PSScriptRoot 'BootText.ps1')
    if ($hasDiskLabel) {
        . (Join-Path $PSScriptRoot 'DiskLabel.ps1')
        [byte[]]$boot = Set-KickstartDiskLabel $boot $DiskLabel
        ('DiskLabel: ' + $DiskLabel) | Add-Content -LiteralPath (Join-Path $buildDir 'Inputs.txt') -Encoding UTF8
    }
    if ($hasBootText) {
        [byte[]]$boot = Set-KickstartBootText $boot $BootText
        ('BootText: ' + $BootText) | Add-Content -LiteralPath (Join-Path $buildDir 'Inputs.txt') -Encoding UTF8
    }
    if (-not (Test-KickChecksum $boot)) { throw 'Personalised F8 bank checksum failed.' }
}

# WinUAE expects an unknown 1 MiB ROM to contain E0 first and F8 second.
# The boot bank is read from file offset 0x80000, the E0 bank from offset 0.
[byte[]]$merged = New-Object byte[] ($bankSize * 2)
[Array]::Copy($ext, 0, $merged, 0, $bankSize)
[Array]::Copy($boot, 0, $merged, $bankSize, $bankSize)

# Publish all three final ROMs together in the unique timestamped build folder.
$outStem = Join-Path $run $baseName
[IO.File]::WriteAllBytes("$outStem.F8.rom", $boot)
[IO.File]::WriteAllBytes("$outStem.E0.rom", $ext)
[IO.File]::WriteAllBytes("$outStem.rom", $merged)
Write-Host "`nBuild complete (both bank checksums verified):" -ForegroundColor Green
Write-Host "  $outStem.F8.rom  (512 KiB boot bank)"
Write-Host "  $outStem.E0.rom  (512 KiB extended bank)"
Write-Host "  $outStem.rom     (1 MiB combined, E0 then F8)"
Write-Host "  Build log: $logFile"
Remove-Item -LiteralPath $sourceStage, $extraStage -Recurse -Force
Write-Host 'Test the combined image in WinUAE before deploying it to real hardware.'
