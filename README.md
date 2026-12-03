# Sony A7 III tweaks from a Mac

Install the Sony-PMCA-RE "Tweaks" (video recording limit, 4K limit, languages, PAL/NTSC) on a Sony A7 III from macOS, without Windows or Zadig.

## Contents
| Folder | What |
|---|---|
| [`a7tweaks/`](a7tweaks/) | Simple Mac tool: pick tweaks, install them over USB (service mode). Start here. |
| [`maczadig/`](maczadig/) | Swift CLI, the macOS counterpart of Zadig: list USB devices, see who holds them, free them for libusb. |
| [`re-pmca/REPORT.md`](re-pmca/REPORT.md) | Reverse-engineering notes on pmca-console v0.18-22 (Windows). |
| [`re-zadig/REPORT.md`](re-zadig/REPORT.md) | Reverse-engineering notes on Zadig 2.7. |

## Original source
- PMCA v18.22 binaries analysed here (pmca-console / pmca-gui `v0.18-22-ga82f5ba`): https://github.com/evianita08/pmca_v18.22
- Upstream project and source code: [ma1co/Sony-PMCA-RE](https://github.com/ma1co/Sony-PMCA-RE) (MIT), commit `a82f5ba`, vendored in `a7tweaks/vendor/`.
- Zadig / libwdi: [pbatard/libwdi](https://github.com/pbatard/libwdi) (GPL v3 / LGPL).

## Disclaimer
Service mode is unofficial and not supported by Sony. Use at your own risk; the tool saves a backup of the camera settings before writing.
