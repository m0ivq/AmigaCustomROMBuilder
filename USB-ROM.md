# Prepare a PiStorm USB-enabled ROM

This optional helper is separate from the normal ROM builder and intended for the experimental A1200 Kickstart 3.2.3 (47.115), PiStorm32-Lite, Raspberry Pi 4B and compatible Emu68 setup.

## Requirements

- A working, backed-up PiStorm installation. Previous analysis used Emu68 1.1.0-beta.1. It already provides the required GIC resource.
- Your own licensed A1200 Kickstart 3.2.3 ROM.
- Windows PowerShell 5.1 or later and [7-Zip](https://www.7-zip.org/) (installed separately).
- Matched pinned archives, not the rangeops, serial, legacy xHCI or non-040 variants.

## Preparation

From the cloned repository:

```powershell
.\Prepare-Emu68USB.ps1
.\Build-CustomROM.ps1
```

The helper first looks in the repository's `Downloads` directory. If an archive is absent, it searches the publisher's GitHub releases for the exact asset name, downloads it via HTTPS, and verifies its SHA-256 before extraction. If the asset is unavailable or blocked, obtain the archive manually from the links below and retry. It never silently substitutes a newer release.

| Archive | Upstream releases |
| --- | --- |
| `emu68-drivers-2.4.2.lha` | [Emu68 drivers](https://github.com/rondoval/emu68-driver-stack/releases) |
| `Neptune-6.5-040.lha` | [Neptune](https://github.com/rondoval/neptune-usb-stack/releases) |

To use separately downloaded archives without contacting GitHub:

```powershell
.\Prepare-Emu68USB.ps1 -Offline -DriversArchive "C:\Downloads\emu68-drivers-2.4.2.lha" -NeptuneArchive "C:\Downloads\Neptune-6.5-040.lha"
```

Use `-SevenZip` for a custom 7z.exe location, `-Root` for an alternate build workspace (pass the same value to the builder), and `-Force` only to replace conflicting existing files after backing them up. Identical existing modules are skipped. All nine source modules, the two pinned archive hashes and total input size are validated before copying. The helper does not delete existing additional components or build a ROM itself.

## Nine ROM components

| Module | Source |
| --- | --- |
| neptune.library | Neptune |
| hubss.usbclass | Neptune |
| hub.usbclass | Neptune |
| massstorage.usbclass | Neptune |
| bootmouse.usbclass | Neptune |
| bootkeyboard.usbclass | Neptune |
| usbromstart | Neptune ROM drawer |
| bcmpcie.library | Emu68 driver stack |
| xhci.device | Emu68 driver stack |

The builder recognizes the full set and adds them in the order above. The earlier inspected archives occupied 528,764 bytes on disk; after Capitoline resolves the Hunk relocations and removes format overhead, the measured ROM bank had 12,988 bytes free. Do not add duplicate GIC libraries, full disk HID classes, legacy xHCI, NVMe, Workbench/Icon libraries or the diagnostic halt probe. Normal non-USB builds retain alphabetical module order.

## Deployment and recovery

Test on a cloned PiStorm boot card. Keep the original Kickstart image and native mouse available. Use the combined E0+F8 `*.rom` with the appropriate `initramfs` line in Emu68's config.txt. Do not overwrite the original ROM. Power off before changing the card.

The ROM-start task initializes USB before DOS. This does **not** replace Neptune's normal matching disk installation, full HID classes and `C:USBStart >NIL: xhci.device 1` for the Pi 4B USB-A controller and Workbench handoff. Follow the upstream installation instructions. Test both mouse buttons held at cold start, menu operation and later Workbench input separately. Try direct wired input before a KVM.

The exact earlier E0 layout was independently checked using Capitoline on Linux; the Windows preparation script and complete USB cold boot on actual PiStorm hardware have not been tested. WinUAE can test generic Kickstart booting but does not reproduce the PiStorm USB/PCIe environment.

To revert, select the original ROM on the PiStorm card. For future non-USB builds, move the nine listed modules out of CustomROM-Additional (do not delete unrelated files) and rebuild. Previously generated USB ROMs remain unchanged.

No third-party binary is distributed by this repository. See [third-party notices](THIRD-PARTY-NOTICES.md).
