# a7tweaks

Pick Sony camera tweaks and install them over USB from a Mac (tested target: A7 III).
Front end over Sony-PMCA-RE service mode (vendored in `vendor/`, MIT, commit a82f5ba).

## Use
1. Camera: Menu > Setup > USB Connection = **Mass Storage**. Battery charged.
2. Quit Photos, Image Capture, Imaging Edge, Dropbox/Google Drive.
3. Connect the camera, then double-click `a7tweaks.command` (or `sudo .venv/bin/python a7tweaks.py`).
4. It asks for your Mac password (libusb must take the camera from the macOS disk driver).
5. Toggle tweaks by number, `A` to apply, type `YES`. `Q` quits without writing.

`--list` shows tweaks and their state without changing anything.

## Tweaks (shown only if the camera supports them)
- Disable video recording limit (29m50s -> 13h01m)
- Disable 4K video recording limit (5m -> 9h06m)
- Unlock all languages
- Enable PAL / NTSC selector & warning
- Enable USB app installer (old app-capable cameras only; not the A7 III)

To undo, run again and untick.

## Safety
- A copy of the camera's backup settings is saved to `backups/` before anything else.
- Service mode is unofficial; use at your own risk.
- Do not unplug or power off the camera while writing.
