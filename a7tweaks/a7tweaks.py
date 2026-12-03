#!/usr/bin/env python3
"""a7tweaks: pick Sony camera tweaks and install them over USB from a Mac.

Thin front end over Sony-PMCA-RE (ma1co, MIT), vendored in ./vendor at commit a82f5ba,
the same version as pmca-console / pmca-gui v0.18-22. Uses its service mode ("senser"):
  camera in USB mass storage mode -> switch to service mode -> authenticate
  -> read backup settings -> patch selected tweaks -> write back.

Safety:
  * a full copy of the camera's backup settings is saved to ./backups before anything else;
  * nothing is written unless you pick changes and type YES;
  * --list only reads.

Usage:
  sudo .venv/bin/python a7tweaks.py          interactive: choose tweaks, then apply
  sudo .venv/bin/python a7tweaks.py --list   show tweaks and their state, change nothing
(run ./a7tweaks.command for the same thing with a double-click)
"""
import os
import sys
import time
import warnings

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, 'vendor'))
warnings.filterwarnings('ignore', category=SyntaxWarning)

LIBUSB_CANDIDATES = [
    '/opt/homebrew/lib/libusb-1.0.dylib',
    '/usr/local/lib/libusb-1.0.dylib',
]


def ensure_root():
    """macOS's mass-storage driver owns the camera; libusb can only detach it as root."""
    if os.geteuid() == 0 or os.environ.get('A7TWEAKS_NO_SUDO'):  # env var: testing only
        return
    print('Root is needed so libusb can take the camera from the macOS disk driver.')
    print('Re-running with sudo (your Mac password may be asked)...\n')
    os.execvp('sudo', ['sudo', sys.executable, os.path.abspath(__file__)] + sys.argv[1:])


def ensure_libusb():
    """pyusb looks libusb up by name; under sudo the Homebrew path may not be searched."""
    import usb.backend.libusb1 as libusb1
    if libusb1.get_backend() is not None:
        return
    path = next((p for p in LIBUSB_CANDIDATES if os.path.exists(p)), None)
    if not path:
        sys.exit('libusb not found. Install it with: brew install libusb')
    original = libusb1.get_backend
    libusb1.get_backend = lambda find_library=None: original(find_library=find_library or (lambda name: path))


def ask(prompt):
    try:
        return input(prompt).strip()
    except (EOFError, KeyboardInterrupt):
        print()
        return 'q'


def save_backup(backend, label):
    data = backend.getBackupData()
    os.makedirs(os.path.join(HERE, 'backups'), exist_ok=True)
    path = os.path.join(HERE, 'backups', '%s-%s.bin' % (label, time.strftime('%Y%m%d-%H%M%S')))
    with open(path, 'wb') as f:
        f.write(data)
    sudo_uid = os.environ.get('SUDO_UID')
    if sudo_uid:  # keep the file owned by the real user, not root
        os.chown(path, int(sudo_uid), int(os.environ.get('SUDO_GID', sudo_uid)))
        os.chown(os.path.dirname(path), int(sudo_uid), int(os.environ.get('SUDO_GID', sudo_uid)))
    return path, len(data)


def camera_label(backend):
    from pmca.platform.backup import BackupInterface, BackupPlatformDataInterface
    try:
        props = BackupInterface(BackupPlatformDataInterface(backend))
        name = props.readProp('modelName').decode('latin1').rstrip('\0 ') or 'camera'
        serial = props.readProp('serialNumber').hex()
        return name, serial
    except Exception:
        return 'camera', 'unknown'


def show(tweaks, wanted):
    print()
    for i, (tid, desc, enabled, value) in enumerate(tweaks, 1):
        mark = 'X' if wanted[tid] else ' '
        change = ''
        if wanted[tid] != enabled:
            change = '   <- will be %s' % ('ENABLED' if wanted[tid] else 'DISABLED')
        print('  %d. [%s] %s%s' % (i, mark, desc, change))
        print('         now: %s' % value)
    print()


def session(camera, list_only):
    from pmca.platform.backend.senser import SenserPlatformBackend
    from pmca.platform.tweaks import TweakInterface

    backend = SenserPlatformBackend(camera)
    backend.start()

    name, serial = camera_label(backend)
    print('\nCamera: %s (serial %s)' % (name, serial))

    path, size = save_backup(backend, '%s-%s' % (name.replace(' ', '_'), serial))
    print('Settings backup saved: %s (%d bytes)' % (path, size))

    interface = TweakInterface(backend)
    tweaks = list(interface.getTweaks())
    if not tweaks:
        print('No tweaks available on this camera.')
        return

    wanted = {tid: enabled for tid, _, enabled, _ in tweaks}
    if list_only:
        show(tweaks, wanted)
        print('List only: nothing changed.')
        return

    while True:
        show(tweaks, wanted)
        choice = ask('Number to toggle, A to apply, Q to quit without changes: ').lower()
        if choice == 'q':
            print('Quit: nothing written to the camera.')
            return
        if choice == 'a':
            break
        if choice.isdigit() and 1 <= int(choice) <= len(tweaks):
            tid = tweaks[int(choice) - 1][0]
            wanted[tid] = not wanted[tid]

    changes = [(tid, desc, wanted[tid]) for tid, desc, enabled, _ in tweaks if wanted[tid] != enabled]
    if not changes:
        print('No changes selected: nothing written to the camera.')
        return

    print('\nAbout to write to the camera:')
    for _, desc, on in changes:
        print('  - %s: %s' % ('ENABLE' if on else 'DISABLE', desc))
    print('Do not unplug or switch off the camera while writing.')
    if ask('Type YES to apply: ') != 'YES':
        print('Cancelled: nothing written to the camera.')
        return

    for tid, _, on in changes:
        interface.setEnabled(tid, on)
    print('Writing...')
    interface.apply()

    print('\nDone. State read back from the camera:')
    after = list(TweakInterface(backend).getTweaks())
    show(after, {tid: enabled for tid, _, enabled, _ in after})
    failed = [desc for tid, desc, on in changes
              if next((e for t, _, e, _ in after if t == tid), None) != on]
    if failed:
        print('WARNING: not confirmed on the camera: %s' % ', '.join(failed))
    else:
        print('All selected changes confirmed. Turn the camera off and on again.')


def main():
    list_only = '--list' in sys.argv
    if '-h' in sys.argv or '--help' in sys.argv:
        print(__doc__)
        return

    print('a7tweaks — Sony camera tweaks over USB (service mode)')
    print('Camera setup: Menu > Setup > USB Connection = Mass Storage, then connect by USB.')
    print('Quit Photos, Image Capture, Imaging Edge and cloud-sync apps first.\n')

    ensure_root()
    ensure_libusb()

    from pmca.commands.usb import senserShellCommand
    senserShellCommand(driverName='libusb', complete=lambda camera: session(camera, list_only))


if __name__ == '__main__':
    main()
