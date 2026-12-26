# Amiga Custom ROM Builder

A standalone Windows PowerShell tool for building custom 1 MiB Amiga Kickstart ROMs with Capitoline or personalising standard 512 KiB Kickstart ROMs. Designed for the A1200 and WinUAE/PiStorm testing.

> **Development status:** Experimental implementation. The Windows ROM build and extended-bank diagnostic have been successfully tested with Kickstart 3.2.3 in WinUAE. Test every ROM in WinUAE before using it on real hardware.

## Requirements

- Windows PowerShell 5.1 or later, or PowerShell 7 on Windows.
- A legally obtained, unmodified, decoded 512 KiB Kickstart 3.2.x ROM.
- [Capitoline](http://capitoline.twocatsblack.com/), [release 2025.04.05](<http://capitoline.twocatsblack.com/wp-content/uploads/2025/04/Capitoline.Release.2025.04.05.zip>), or a newer compatible release, for Kickstart 3.2.3 support.
- Optional ROM-compatible additional modules.

No Python, Git or Linux is needed to run the builder.

## Getting started

Clone the repository into any directory. The script uses the directory containing `Build-CustomROM.ps1` as its workspace, regardless of where you launch it from. No separate `C:\AmigaTools` installation is required.

```powershell
git clone https://github.com/m0ivq/AmigaCustomROMBuilder.git
cd AmigaCustomROMBuilder
```

On a fresh clone, run the script once even if you do not have source ROMs in place yet. It installs Capitoline, creates the workspace folders, shows how to prepare a source ROM and exits normally if there is no supported ROM. `-ListOnly` is the exception and never installs Capitoline.

Put your source ROM(s) in the `ROMs` directory when ready.

```text
AmigaCustomROMBuilder\
├── Build-CustomROM.ps1
├── Capitoline\
├── Downloads\
├── ROMs\
├── CustomROM-Additional\
└── CustomROM-Output\
```

The builder creates the working folders as needed and installs Capitoline into the local `Capitoline` directory. All five local working directories and any Capitoline backups are ignored by Git. Put only ROM-compatible components in `CustomROM-Additional`. Leave it empty for an initial boot test.

From the cloned repository:

```powershell
.\Build-CustomROM.ps1
```

Choose the original Kickstart image by its number in the menu. The numbered list (also shown by `-ListOnly`) includes only complete 512 KiB images with supported Kickstart 3.2.x headers. HI/LO chip halves, combined images and unsupported versions are omitted. The selected source must also pass the checksum check before building. The builder checks the source version and checksum, rebuilds a fresh F8 bank, applies the replacement scan-table patch, and creates the E0 bank containing your additional components.

## Optional PiStorm cold-start USB

On a PiStorm32-Lite with a Raspberry Pi 4B running a compatible Emu68 release, an experimental USB-enabled ROM can be prepared with a separate helper:

```powershell
.\Prepare-Emu68USB.ps1
.\Build-CustomROM.ps1
```

The helper requires [7-Zip](https://www.7-zip.org/) and obtains the pinned Emu68 driver stack 2.4.2 and Neptune 6.5-040 archives from their upstream releases if they are not present in `Downloads`. It validates their SHA-256 checksums, extracts the nine ROM-compatible components, and copies only those files into `CustomROM-Additional`. No Python is needed. See [the USB preparation guide](USB-ROM.md) for manual/offline options, prerequisites, space limits and recovery instructions.

The original USB-only E0 assembly was verified separately; the Windows helper and end-to-end PiStorm cold boot are not yet tested. The nine USB modules nearly fill E0, so do not add the Workbench/Icon libraries or the intentional-halting diagnostic to this build. Keep the normal builder and USB preparation separate.

## Optional extended-bank diagnostic

The [Diagnostics folder](Diagnostics/README.md) contains a ready-to-use resident module that waits for approximately 12 seconds at PAL refresh, displays cyan and magenta stripes and intentionally halts. It verifies that code in the extended E0 bank is executed without requiring Workbench or a boot disk. It is never included automatically; copy it into `CustomROM-Additional` only for testing and remove it before building a normal ROM.

## Optional personalised boot text

```powershell
.\Build-CustomROM.ps1 -BootText "Simon M0IVQ"
```

Adds a blank line and a centred personal signature underneath the original Kickstart credits. The original Boing Ball, floppy animation, version and copyright remain intact. Text must be 1–30 printable ASCII characters. Omit the option for the normal unmodified boot screen.

The patch runs **after** Capitoline has built and relocated the two banks. It finds the supported `strap` renderer and checks its instruction and geometry signatures, expands both display bitmaps, adds the text in unused F8 space, and recalculates the F8 checksum. It does not consume E0 space or change the original source ROM. Output contains the personalised F8 and combined images; E0 is unchanged.

The equivalent patch has been successfully tested in WinUAE on A1200 Kickstart 3.2 (47.96). The new PowerShell integration and later Kickstart versions (including 3.2.3) still require testing. If the renderer differs or there is insufficient F8 padding, the optional patch fails safely rather than modifying an unknown layout. Re-run without `-BootText` in that case. The repository does not contain the original or patched copyrighted ROMs.

### Personalised 512 KiB ROM only

```powershell
.\Build-CustomROM.ps1 -NoCustom -BootText "Simon M0IVQ"
```

Use this mode if you only want the personalised boot screen in a standard-sized Kickstart ROM, for example for emulators or targets such as TheA1200 that use a 512 KiB ROM. Select a source from the same numbered menu or specify `-Rom`. This mode skips Capitoline installation, scan-table changes, and all files in `CustomROM-Additional`. It writes a single unswapped 524,288-byte `*-512K-BootText.rom` file in its own timestamped output folder, with the input record under `Build`. It does not modify the source ROM and does not produce an extended bank or physical chip-pair files. Either `-BootText` or the experimental `-DiskLabel` is required in this mode.

The equivalent 512 KiB patch was visually tested in WinUAE with Kickstart 3.2 (47.96). The PowerShell mode and TheA1200 itself have not yet been tested.

## Experimental animated floppy label (disklabel branch)

```powershell
.\Build-CustomROM.ps1 -NoCustom -DiskLabel "Simon M0IVQ"

# Both personalised lines, with the extended 1 MiB ROM
.\Build-CustomROM.ps1 -BootText "Custom Kickstart" -DiskLabel "Simon M0IVQ"
```

The experimental `-DiskLabel` option accepts printable ASCII text, automatically wrapped at spaces into at most two lines of nine characters each, centred independently in dark blue on the original white label using graphics.library TextLength to measure the current font's actual pixel widths. A word longer than nine characters or text requiring more than two lines is rejected rather than clipped. The complete text block is centred vertically. The patch draws text into the source bitmap immediately before the sixteen animation frames are composed, so it is intended to move with the animated floppy. It requires no extra bitmap rows and preserves the original boot credits. It uses only the unused F8 tail and recalculates the checksum. The option can be used with or without `-BootText` (the disk label patch runs first), and `-NoCustom` requires either personalisation option.

The current prototype targets the identified renderer in Kickstart 3.2 (47.96). Binary checks passed, but the visual appearance, animation and later versions have not yet been tested. The patch checks the animation instructions and geometry and refuses an incompatible ROM. No copyrighted ROM file is committed.

## Command-line options

```powershell
# List available ROMs without building
.\Build-CustomROM.ps1 -ListOnly

# Select a specific ROM without the numbered prompt
.\Build-CustomROM.ps1 -Rom A1200.47.115.rom

# Install from a local copy of the Capitoline ZIP
.\Build-CustomROM.ps1 -CapitolineZip "C:\Downloads\Capitoline.zip"

# Update an existing Capitoline installation
.\Build-CustomROM.ps1 -UpdateCapitoline

# Optional alternate root directory
.\Build-CustomROM.ps1 -Root "D:\AmigaTools"
```

When Capitoline is missing, the script downloads the official April 2025 release (2025.04.05) directly. This version includes the Hyperion 3.2.3 ROM and component definitions. The executable version is still 2.00, so the executable version alone cannot distinguish January 2025 from April 2025. If using the older release, run `-UpdateCapitoline`. The publisher notes that updating the `Capitoline Hashes` directory from the April archive also works. The official download uses plain HTTP. Inspect the archive source before approving installation, and use `-ExpectedSha256` with an independently trusted hash if available. A direct download URL may also be provided using `-CapitolineUrl`. If the download fails, use the local ZIP option. The installer lists any obvious licence notice files in the extracted release and asks you to review the applicable terms before proceeding. Capitoline and its original notices are retained in the local installation.

## ROM layout and output

Each successful build creates a uniquely timestamped folder under `CustomROM-Output`, containing the three ready-to-use ROM files. A `Build` subfolder contains intermediate bank images, the CLI script, input record and logs. Earlier builds are not overwritten.

For example:

```text
CustomROM-Output/
└── A1200.47.115-1MB-build-20261226-183000-000/
    ├── A1200.47.115-1MB.rom
    ├── A1200.47.115-1MB.F8.rom
    ├── A1200.47.115-1MB.E0.rom
    └── Build/
        ├── Capitoline.txt
        ├── Capitoline.log
        ├── Capitoline.stderr.log
        ├── Inputs.txt
        └── (intermediate bank images)
```

Output files:

| Output | Size | Purpose |
| --- | --- | --- |
| `*.F8.rom` | 512 KiB | Boot bank at `$F80000` |
| `*.E0.rom` | 512 KiB | Extended bank at `$E00000` |
| `*.rom` | 1 MiB | Combined E0 + F8 ROM in unswapped WinUAE byte order |

The combined ROM places E0 at file offset `0x00000` and F8 at file offset `0x80000`, matching WinUAE's [ROM loader](https://github.com/tonioni/WinUAE/blob/master/memory.cpp) for unrecognised 1 MiB images. The two split bank images remain unchanged. These are bank images, not the high/low interleaved files for programming physical A1200 ROM chips. PiStorm/Emu68 compatibility still requires validation. The builder also retains the generated Capitoline CLI commands, build logs and input record.

The scan-table routine is intended for Kickstart 3.2.x (47.96, 47.102, 47.111 and 47.115). Other ROM layouts require different patches. Capitoline must recognize the source and its module relocation data.

## Credits and distribution

Uses Capitoline's documented extended-ROM build approach, with the scan-table method described in the [Capitoline-related technical notes](https://github.com/pulchart/amigaos-kickstart-builder/blob/master/docs/kickstart-scantable.md).

No Kickstart ROMs, Workbench libraries, third-party modules or Capitoline executables are distributed in this repository. Users must supply their own legally obtained source files. Do not commit copyrighted ROMs or generated ROM images.

See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for dependency attribution, licence review status and redistribution boundaries. A licence for the builder's own source code has not yet been selected.
