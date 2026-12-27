# Third-party notices

## Capitoline

This project is an independent PowerShell front end to Capitoline (CapCLI), not an official Capitoline product. Capitoline is developed by the author who identifies as **Mikeywikey** on the official website.

- Official website: http://capitoline.twocatsblack.com/
- Official download page: http://capitoline.twocatsblack.com/index.php/download/
- Pinned release: [2025.04.05](<http://capitoline.twocatsblack.com/wp-content/uploads/2025/04/Capitoline.Release.2025.04.05.zip>), v2.00 with Hyperion 3.2.3 definitions.
- CLI documentation: http://capitoline.twocatsblack.com/index.php/capcli/
- Role: ROM component assembly, relocation, patching and checksum generation.

**Licence review pending:** The official site credits the author and states that no ROMs are included, but the supplied home and download page text does not specify a software licence grant. The exact Capitoline licence, copyright notice for the software, and any attribution or distribution requirements have not yet been verified. No claim is made that Capitoline is open-source, public-domain or freely redistributable.

The dependency is obtained from its publisher or supplied locally by the user and installed into the ignored `Capitoline/` directory; it is not bundled or redistributed by this repository. The installer retains original notices and prompts the user to review the applicable terms. Users must comply with the publisher's actual terms. If they do not permit this workflow, do not proceed.

## AmigaOS and optional modules

Kickstart ROMs, Workbench libraries and other AmigaOS files remain subject to the applicable rights holders' licences. This repository does not include them. Users supply source files that they are entitled to use. Additional modules may have their own licence and redistribution requirements. Generated ROM images can contain copyrighted material and are not licensed by this project.

## Optional Emu68 USB preparation

`Prepare-Emu68USB.ps1` can obtain and extract pinned original archives from these upstream projects:

- [Emu68 driver stack](https://github.com/rondoval/emu68-driver-stack), release archive `emu68-drivers-2.4.2.lha`, by rondoval and contributors. Only the PCIe library and xHCI device are staged. Refer to the component-specific upstream licence notices in the archive.
- [Neptune USB stack](https://github.com/rondoval/neptune-usb-stack), archive `Neptune-6.5-040.lha`, by rondoval and contributors. Neptune is derived from Poseidon/AROS; refer to the upstream licence notices, including the applicable AROS Public License.
- [7-Zip](https://www.7-zip.org/), by Igor Pavlov and contributors, is a separately installed archive utility; consult its upstream licence information. No 7-Zip executable is bundled.

The helper retains original archives in the ignored Downloads directory, including their documentation and notices, but does not redistribute them or any extracted modules through Git. Users must review applicable licences before use and distribution of ROM images.

## Technical references

- Capitoline's extended-ROM instructions: replacement scan-table and ROM-bank construction approach.
- [pulchart/amigaos-kickstart-builder](https://github.com/pulchart/amigaos-kickstart-builder), especially its scan-table technical documentation. The builder does not download, distribute or execute that repository.

## Project source licence

The original project code and documentation are licensed under the [Traditional Pub Public Licence (TPPL), Version 1.0](LICENSE). This custom licence applies only to material the project copyright holder has the necessary rights to license. It does not license Capitoline, AmigaOS ROMs, Neptune, Emu68, third-party artwork (including original Kickstart artwork visible in the screenshot), or any other third-party material. The customary pint is honorary, not a condition of the grant.
