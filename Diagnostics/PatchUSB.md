# Conditional Neptune USB startup (-PatchUSB)

Goal: the same 1 MiB Kickstart boots on ordinary A1200/WinUAE hardware and,
when the necessary Emu68 resources exist, runs Neptune's pre-Workbench USB
startup on PiStorm32-Lite/Pi 4B. **Confirmed in WinUAE with Kickstart 3.2 (47.96).** Physical PiStorm USB
initialisation remains to be verified. The unpatched USB ROM went blank purple
after showing the normal screen; both SkipStartup and the guarded build
restored the normal screen. This isolates the trigger to the startup resident,
not the presence of the other eight modules.

## Build a guarded ROM

Use the nine unmodified modules from `Prepare-Emu68USB.ps1` (Emu68 driver
stack 2.4.2 and Neptune 6.5-040). Remove the intentional-halt diagnostic
`ExtendedROMProbe.hunk` and any other additions for the guarded build.

```powershell
.\Build-CustomROM.ps1 -PatchUSB -DiskLabel "Simon M0IVQ"
```

Choose your original 512 KiB ROM as usual. The normal output folder contains
a new timestamped build named `*-1MB-PatchUSB-*`, with E0, F8 and the combined
ROM. Load the combined ROM into WinUAE, with an A1200 configuration and no
USB/PiStorm emulation. Test both the floppy prompt and a normal Workbench boot.
When the PiStorm arrives, test the same file with actual USB input/storage.

The guard is opt-in while the hardware-present path awaits validation. The
usual script invocation is unchanged. The former -OptionalUSB name remains an
alias for existing commands.

## What the patch changes

After Capitoline builds and relocates the E0 bank, it locates the unique
self-referencing resident named `Neptune ROM Init` and checks its
coldstart/task/version/priority fields and original RT_INIT address.
It uses 66 bytes of an 80-byte verified FF-padded tail before the E0 ROM
footer, not a fixed offset inside the original ROM. It replaces only this
resident's RT_INIT pointer with an original 68000 wrapper:

- Call Exec's OpenResource("devicetree.resource").
- If absent, return zero without invoking Neptune's coldstart entry.
- If present, restore the incoming registers and jump to the original entry.
- Recompute and verify the E0 checksum; leave the size and vectors alone.

This does **not** disable the other USB ROM residents. The upstream PCIe
probe already checks for the devicetree resource, and xHCI has dependency
checks. The exact failing operation inside the original startup path has not been identified.

## If the guarded ROM still fails

Run these cumulative tests individually, using the same source ROM and emulator
settings and all nine original files still in CustomROM-Additional:

```powershell
.\Build-CustomROM.ps1 -UsbDiagnostic SkipStartup
.\Build-CustomROM.ps1 -UsbDiagnostic SkipXhci
.\Build-CustomROM.ps1 -UsbDiagnostic SkipPcie
.\Build-CustomROM.ps1 -UsbDiagnostic NoUSB
```

| Profile | Modules excluded from the build |
|---|---|
| SkipStartup | usbromstart |
| SkipXhci | usbromstart, xhci.device |
| SkipPcie | usbromstart, xhci.device, bcmpcie.library |
| NoUSB | All nine prepared USB modules |

Files on disk are unchanged; builds are named after the selected profile.
Note the first profile that boots normally and whether the floppy animation
continues and Workbench boots. Never deploy the diagnostic profiles as an
intended USB ROM. Do not combine -UsbDiagnostic with -PatchUSB.

## Upstream references

- [Neptune v6.5 coldstart resident](https://github.com/rondoval/neptune-usb-stack/blob/v6.5/romstartup/usbromstart.c)
- [Pinned PCIe controller resource check](https://github.com/rondoval/emu68-pcie-library/blob/1cf0e6687831674cfc6e049af8869208a1e0543c/pcie/src/pcie_brcmstb.c)
- [Pinned xHCI device](https://github.com/rondoval/emu68-xhci-driver/blob/e11d1c3c7fb8c6ebbeaa327e1679556767a4a119/xhci.device/src/device.c)
- [Exec OpenResource autodoc](https://amigadev.elowar.com/read/ADCD_2.1/Includes_and_Autodocs_3._guide/node0223.html)

No upstream binaries or Kickstart ROMs are redistributed here.
