# Amiga Custom ROM Builder

Build a custom 1 MiB Amiga Kickstart ROM or personalise an original 512 KiB ROM directly from Windows PowerShell. Developed for the A1200, with WinUAE testing and PiStorm32-Lite USB support in development.

## Features and validation

| Feature | Status |
| --- | --- |
| 1 MiB ROM assembly (F8 + E0) and checksum validation | Booted in WinUAE with Kickstart 3.2 and 3.2.3 |
| Extended bank diagnostic resident | Confirmed execution in WinUAE with 3.2.3 |
| Personalised boot credits and animated floppy label | Confirmed in WinUAE with 3.2 (47.96), individually and together |
| 512 KiB personalisation-only builds | Personalised 512 KiB images visually tested with 3.2 in WinUAE; TheA1200 not yet tested |
| USB preparation and nine-module ROM assembly | Successfully built on Windows |
| Conditional USB startup (`-PatchUSB`) | Confirmed normal Kickstart screen in WinUAE with 3.2 (47.96); PiStorm USB operation pending |

Supported source headers are 47.96 (3.2), 47.102 (3.2.1), 47.111 (3.2.2 / 3.2.2.1) and 47.115 (3.2.3). The personalisation routines additionally check the actual renderer instructions; support for a source header is not proof that every optional patch works on that revision. Real hardware, physical chip programming and the USB-present path still require validation.

## Quick start

**Requirements:** Windows PowerShell 5.1 or PowerShell 7 on Windows; your own legal, decoded, unmodified 512 KiB Kickstart 3.2.x ROM. Capitoline is installed locally on first run for 1 MiB builds. [7-Zip](https://www.7-zip.org/) is only needed for optional USB preparation. No Python or Linux is needed for normal builds.

Clone or download this repository into any folder:

```powershell
git clone https://github.com/m0ivq/AmigaCustomROMBuilder.git
cd AmigaCustomROMBuilder

.\Build-CustomROM.ps1
```

Run the builder once even if you have no ROM files. It sets up the local workspace and Capitoline, displays source-ROM preparation instructions and exits normally if there is no supported ROM. No separate `C:\AmigaTools` installation is needed.

1. Copy your original 512 KiB Kickstart ROM into `ROMs`. For example, extract the correct A1200 ROM from your licensed AmigaOS 3.2.3 update.
2. Put any ROM-compatible components you want in `CustomROM-Additional`. Leave it empty for the first boot test.
3. Run the builder again and select a source ROM by number.
4. Load the new combined 1 MiB ROM from `CustomROM-Output` as the main Kickstart ROM in WinUAE. Leave the separate extended ROM setting empty.

Only complete 512 KiB images with supported headers appear in the menu. Chip halves, combined images and unsupported versions are omitted. The selected original must pass a checksum check. No original ROM or module file is modified.

### Workspace

```text
AmigaCustomROMBuilder/
├── Build-CustomROM.ps1
├── Prepare-Emu68USB.ps1
├── Diagnostics/
├── Capitoline/             # installed locally
├── Downloads/              # downloaded dependency archives
├── ROMs/                   # your original ROMs
├── CustomROM-Additional/   # your additional modules
└── CustomROM-Output/       # generated images and build logs
```

The five local working directories and Capitoline backups are ignored by Git. The script defaults to its own directory, regardless of where you launch it. Use `-Root` for a different workspace.

## Personalise your Kickstart

### Animated floppy label

```powershell
.\Build-CustomROM.ps1 -DiskLabel "Simon M0IVQ"
```

The original white floppy label displays up to two automatically wrapped, individually centred lines in dark blue. Each line is at most nine printable ASCII characters. Longer words or text requiring more than two lines are rejected instead of clipped. The label moves with the original floppy animation.

### Boot credits

```powershell
.\Build-CustomROM.ps1 -BootText "With PiStorm USB Drivers"
```

Adds a centred line, separated by a blank line, below the existing Kickstart credits. Use 1–30 printable ASCII characters. The original version, copyright, Boing Ball and floppy animation are retained.

### Both options together

```powershell
.\Build-CustomROM.ps1 -BootText "With PiStorm USB Drivers" -DiskLabel "Simon M0IVQ"
```

Both patches run on the F8 bank after relocation, use its unused space and recalculate its checksum. The disk label is patched first. The routines check the original renderer instructions and geometry and refuse unsupported layouts or insufficient padding. The extended bank is not affected by personalisation.

### Standard 512 KiB ROM (no extended bank)

```powershell
.\Build-CustomROM.ps1 -NoCustom -DiskLabel "Simon M0IVQ"
.\Build-CustomROM.ps1 -NoCustom -BootText "Custom Kickstart"
```

`-NoCustom` requires at least one personalisation option. It skips Capitoline, scan-table changes and additional modules and produces a single unswapped 524,288-byte ROM. Useful for 512 KiB-only targets, such as TheA1200 if compatible; that device has not yet been tested.

## PiStorm USB support

This optional workflow prepares the nine ROM-compatible components for PiStorm32-Lite with a Raspberry Pi 4B and compatible Emu68.

```powershell
.\Prepare-Emu68USB.ps1
.\Build-CustomROM.ps1 -PatchUSB
```

You can combine the USB patch with personalisation:

```powershell
.\Build-CustomROM.ps1 -PatchUSB -BootText "With PiStorm USB Drivers" -DiskLabel "Simon M0IVQ"
```

The preparation helper downloads the pinned Emu68 driver stack 2.4.2 and Neptune 6.5-040 archives from their upstream releases if they are not already in `Downloads`. It checks their SHA-256 hashes and stages nine components using 7-Zip. It does not build a ROM itself. See the [USB preparation and deployment guide](USB-ROM.md) for offline archives, prerequisites, module list and recovery.

**Why -PatchUSB?** The unpatched USB ROM displayed the Kickstart screen and then went blank purple in WinUAE. Removing only `usbromstart` restored the normal screen. The guarded build also restored the normal screen with all nine modules included.

The patch locates Neptune's relocated cold-start resident and redirects its initialisation pointer to a 66-byte routine in unused E0 space. The routine checks for `devicetree.resource`. If absent, it skips the original startup; if present, it calls the original routine. The other eight modules and original extracted files are unchanged. The E0 checksum is regenerated.

At present, `-PatchUSB` is opt-in and requires exactly the nine prepared modules with no additional files. Keep the diagnostic halt probe and Workbench/Icon libraries out of this USB build; space is tight. The former `-OptionalUSB` name remains a compatibility alias. The hardware-present path must be tested on PiStorm before making the patch automatic. Without the switch, the original Neptune startup is used.

## Diagnostics

### Extended bank execution

The [extended ROM probe](Diagnostics/README.md) shows the normal Kickstart screen, then switches to cyan/magenta stripes after approximately 12 seconds at PAL and deliberately halts. This verifies that code in E0 is actually executed, without a boot disk or Workbench.

```powershell
Copy-Item .\Diagnostics\ExtendedROMProbe.hunk .\CustomROM-Additional\
.\Build-CustomROM.ps1
```

Remove the probe and rebuild before normal use. It is never included automatically.

### USB startup isolation

With the nine USB components staged, these profiles omit modules cumulatively without modifying your files:

| Option | Excluded modules |
| --- | --- |
| `-UsbDiagnostic SkipStartup` | usbromstart |
| `-UsbDiagnostic SkipXhci` | Above plus xhci.device |
| `-UsbDiagnostic SkipPcie` | Above plus bcmpcie.library |
| `-UsbDiagnostic NoUSB` | All nine USB modules |

```powershell
.\Build-CustomROM.ps1 -UsbDiagnostic SkipStartup
```

Do not combine `-UsbDiagnostic` with `-PatchUSB` or use diagnostic ROMs for normal USB-enabled deployment. See [USB patch diagnostics](Diagnostics/PatchUSB.md) for how the guard works and the remaining tests.

## Command-line reference

| Option | Purpose |
| --- | --- |
| `-Rom <filename>` | Select an original ROM by filename in ROMs, or an absolute path |
| `-ListOnly` | List supported source ROMs without installing Capitoline or building |
| `-BootText <text>` | Personal signature below the credits |
| `-DiskLabel <text>` | Personalise the animated floppy label |
| `-NoCustom` | Personalise a 512 KiB ROM without Capitoline or E0 |
| `-PatchUSB` | Guard Neptune cold-start according to Emu68 resource availability |
| `-UsbDiagnostic <profile>` | Omit specified USB components for isolation testing |
| `-Root <path>` | Use a different workspace |
| `-CapitolineZip <path>` | Install Capitoline from an existing ZIP |
| `-CapitolineUrl <url>` | Specify a direct archive URL |
| `-ExpectedSha256 <hash>` | Check the archive against an independently trusted hash |
| `-UpdateCapitoline` | Replace an existing installation (retains a backup) |

## Capitoline installation

The default is [Capitoline release 2025.04.05](<http://capitoline.twocatsblack.com/wp-content/uploads/2025/04/Capitoline.Release.2025.04.05.zip>), version 2.00 with Hyperion 3.2.3 ROM and component definitions. The executable version is the same as the preceding January release; update the installation if the newer hashes are missing.

The publisher uses plain HTTP. Verify the source and review the licence notices before approving installation. A local archive or a separately trusted SHA-256 can be supplied:

```powershell
.\Build-CustomROM.ps1 -CapitolineZip "C:\Downloads\Capitoline.zip"
.\Build-CustomROM.ps1 -UpdateCapitoline
```

See [Capitoline's official download page](http://capitoline.twocatsblack.com/index.php/download/) and [third-party notices](THIRD-PARTY-NOTICES.md).

## ROM layout and output

Every successful build has a unique timestamped folder in `CustomROM-Output`. Earlier builds are retained. For a normal 1 MiB build:

| Output file | Size | Purpose |
| --- | --- | --- |
| `*.rom` | 1 MiB | Combined E0 then F8, unswapped WinUAE format |
| `*.F8.rom` | 512 KiB | Boot bank at $F80000 |
| `*.E0.rom` | 512 KiB | Extended bank at $E00000 |

E0 occupies file offset `0x00000` and F8 occupies `0x80000` in the combined ROM, as expected by [WinUAE's ROM loader](https://github.com/tonioni/WinUAE/blob/master/memory.cpp). Split files are separate **banks**, not high/low interleaved physical A1200 chip-programming images. The published bank files match the combined image, including optional patches.

A `Build/` subfolder retains the original Capitoline intermediate bank files, `Capitoline.txt`, logs and `Inputs.txt` recording the inputs and selected patch modes. Patched USB builds have `-PatchUSB` in their names; diagnostic builds have `-USB-<profile>`. A `-NoCustom` build writes only the personalised 512 KiB image and input record.

Internally, the builder relocates exec and the 3.2 scan table into F8, copies the original ENDSKIP exclusion, redirects the scan-table pointer, adds the remaining boot modules and builds E0 with its own header and the extra modules. Both banks must pass their checksum checks before output. Source ROM and component definitions must be known to Capitoline.

## Credits and distribution

This independent project uses [Capitoline](http://capitoline.twocatsblack.com/) by Mikeywikey, following its documented extended-ROM technique and the [scan-table technical notes](https://github.com/pulchart/amigaos-kickstart-builder/blob/master/docs/kickstart-scantable.md). The optional USB workflow uses upstream Emu68 drivers and Neptune by rondoval and contributors.

No Kickstart ROMs, Workbench libraries, third-party module binaries or Capitoline executables are distributed here. Use your own legally obtained source material; do not commit generated copyrighted ROMs. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for dependency attribution and licence review status. A licence for the builder source has not yet been selected.
