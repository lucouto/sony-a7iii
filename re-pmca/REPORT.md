# pmca-console v0.18-22-ga82f5ba (Windows) — reverse-engineering notes

Target: `pmca-console-v0.18-22-ga82f5ba-win.exe`, sha256 `23e223d3…fd7fb0`, unsigned.
Goal context: install the "Tweaks" on a Sony A7 III (ILCE-7M3) from a Mac.
Static analysis only; nothing executed, no camera connected.

## Packaging (observed)
- PyInstaller 2.1 layout, Python 3.6 (`python36.dll`), 236 entries, PYZ with 426 modules.
- Upstream project: Sony-PMCA-RE (ma1co), open source.
- Bundles `libusb0.dll` (libusb-win32), pyusb, Cryptodome, tlslite, a local HTTPS market server (`certs/localtest.me.pem`).
- `pmca-modules/pmca/` holds the extracted Python 3.6 bytecode (no decompiler installed; strings and constants read).

## Camera USB modes the tool handles (`pmca/commands/usb`, `pmca/usb/sony`)
| Mode | How detected | Used for |
|---|---|---|
| Mass storage (MSC) | USB class 8, Sony model | info, entry point for updater / service mode |
| MTP / PTP | USB class 6 | info, app-install mode (older cameras with apps) |
| Updater | MSC, updater PID (`054c:033a`, `054c:03e2`, inferred) | `updatershell` (custom firmware-update shell) |
| **Service ("senser")** | vendor-specific class, PID `054c:02a9` / `054c:0336` (inferred) | **`serviceshell` + Tweaks** |

## Tweaks (`pmca/platform/tweaks`, `pmca/platform/backup`)
Implemented as patches of the camera's *Backup* settings data (`BackupPatchDataInterface`), then saved:
- Disable video recording limit (`recLimit`)
- Disable 4K video recording limit (`recLimit4k`)
- Unlock all languages (`language`)
- Enable PAL / NTSC selector & warning (`palNtscSelector`)
- Enable USB app installer (`usbAppInstaller`, only cameras with the old app platform)
Each tweak reports `available()` at runtime: the code holds no per-model allowlist for service mode; support depends on what the camera's backup data exposes.

## Service-mode flow (decoded from names/strings)
1. Camera connected in **mass storage** mode.
2. `SONY_VendorRequest_StartSenser` vendor control request → camera re-enumerates as vendor-specific "senser" device.
3. `SonySenserAuthDevice.authenticate` — challenge/response with embedded keys (`senserKeysSha1`, `senserKeysSha256` in `pmca/usb/constants`; key material not reproduced here).
4. `SenserPlatformBackend`: read/write backup (`readBackup`/`writeBackup`/`saveBackup`), `setBackupProtection`, `setBackupId1`, file/memory access, terminal.
5. Tweak patch applied, backup saved, `SONY_VendorRequest_StopSenser`.

Windows-only constraint found in strings: *"Only libusb drivers are supported for switching to service mode. Please use Zadig to install the libusb-win32 driver for the mass storage device / service mode device."* → this is why Zadig is needed on Windows.

## Updater shell does NOT cover the A7 III
`updatershell/fdat/` has firmware headers per model for platforms CXD4105, CXD4115(_ilc), CXD4120, CXD4132, CXD90014. Newest ILCE models: ILCE-7, 7R, 7S, 7M2, 7RM2, 7SM2, 6000/6300/6500, 5000/5100, QX1. **No ILCE-7M3.** Only service mode is relevant for the A7 III.

## On macOS
- The code has a `darwin` branch: native mass-storage access + generic libusb backend (`usb.driver.generic.libusb`, uses `detach_kernel_driver` when needed).
- In service mode the camera is a vendor-specific device: macOS binds no driver to it, so libusb can claim it directly. No Zadig equivalent is required; `maczadig test 054c:<pid>` can confirm the device is free.
- Run the macOS build or the Python source of Sony-PMCA-RE (current upstream release recommended over this 0.18-dev Windows build).

## Community reports (not verified here)
- A7 III 29-minute limit removal via these tweaks reported by sonyalpharumors.
- Service mode = at your own risk, outside Sony support.

## Limits / unknowns
- PIDs are inferred from constant order in bytecode, not from decompiled assignments.
- No decompilation of auth/patch logic; exact backup offsets per model unknown.
- A7 III support observed only in third-party reports; confirm with the camera (tweak `available()` state) before writing.
