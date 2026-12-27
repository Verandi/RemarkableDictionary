#!/usr/bin/env python3
"""Install RemarkableDictionary on a reMarkable over SSH.

    python3 install.py                 asks for the address
    python3 install.py 192.168.1.50    installs
    python3 install.py --check ...     only checks what the tablet has
    python3 install.py --uninstall ... removes it

Needs Python 3.8 or later and the "ssh" command (included in macOS, Linux and
Windows 10 or later). The password is asked by ssh itself, once: this script
never sees it. Nothing is changed if the tablet lacks something it needs.
"""
import argparse
import io
import re
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

PAYLOAD = Path(__file__).resolve().parent / "payload"
USB = "10.11.99.1"


def package():
    """The files for the tablet, as a tar.gz in memory."""
    files = [PAYLOAD / "install.sh", PAYLOAD / "dictionarySettings.qmd"]
    files += sorted(p for p in (PAYLOAD / "app").iterdir() if p.is_file() and not p.name.startswith("."))
    if not all(p.is_file() for p in files) or not (PAYLOAD / "app" / "rmdict").is_file():
        sys.exit("Some files are missing: download the whole repository, not only install.py.")
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:gz") as tar:
        for path in files:
            data = path.read_bytes()
            program = path.name == "rmdict"
            if not program:
                data = data.replace(b"\r\n", b"\n")  # git on Windows may change line endings
            info = tarfile.TarInfo(path.relative_to(PAYLOAD).as_posix())
            info.size = len(data)
            info.mode = 0o755 if program or path.suffix == ".sh" else 0o644
            tar.addfile(info, io.BytesIO(data))
    return out.getvalue()


def main():
    ap = argparse.ArgumentParser(description="Install RemarkableDictionary on a reMarkable over SSH.")
    ap.add_argument("address", nargs="?", help=f"address of the tablet ({USB} over USB)")
    group = ap.add_mutually_exclusive_group()
    group.add_argument("--check", action="store_true", help="only check what the tablet has")
    group.add_argument("--uninstall", action="store_true", help="remove RemarkableDictionary")
    ap.add_argument("--no-autostart-check", action="store_true", help="install even without xovi-tripletap")
    args = ap.parse_args()

    if not shutil.which("ssh"):
        sys.exit('The "ssh" command was not found. Install OpenSSH and try again.')
    address = args.address
    if not address:
        print("The address and the password are on the tablet, in Settings > Help > Copyrights and licenses.")
        address = input(f"Tablet address [{USB}]: ").strip() or USB
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.:_-]*", address):
        sys.exit("This is not a valid address.")

    action = "check" if args.check else "uninstall" if args.uninstall else "install"
    autostart = "skip" if args.no_autostart_check else "need"
    remote = ("d=$(mktemp -d /home/root/.remarkable-dictionary.XXXXXX) || exit 1; "
              "trap 'rm -rf \"$d\"' EXIT; "
              f"tar -xzf - -C \"$d\" && bash \"$d/install.sh\" {action} {autostart} < /dev/null")
    print(f"Connecting to {address}. Type the tablet's password if asked.", flush=True)
    try:
        code = subprocess.run(["ssh", "-T", "-o", "StrictHostKeyChecking=accept-new", "-o", "ConnectTimeout=15",
                               "-o", "ServerAliveInterval=15", "-l", "root", address, remote], input=package()).returncode
    except KeyboardInterrupt:
        sys.exit("\nStopped.")
    if code == 255:
        print("\nCould not connect. Check that the tablet is awake, the address and the password.\n"
              "If ssh says that the host key has changed, which happens after a tablet update, run:\n"
              f"    ssh-keygen -R {address}")
    sys.exit(code)


if __name__ == "__main__":
    main()
