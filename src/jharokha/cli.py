import argparse
import os
import secrets
import shutil
import subprocess
import sys
import threading
import tomllib
import webbrowser

from .config import DIRS, REPO, ROOT, setup, weights
from .guard import SECRET, git, scan
from .net import checked


def doctor():
    checks = {}

    def test(label, fn):
        try:
            checks[label] = bool(fn())
        except (OSError, ValueError, KeyError, subprocess.SubprocessError):
            checks[label] = False

    test(
        "FileVault",
        lambda: subprocess.check_output(
            ["fdesetup", "status"], stderr=subprocess.DEVNULL
        ).startswith(b"FileVault is On."),
    )
    test(
        "Private directories",
        lambda: all(
            not p.is_symlink() and p.is_dir() and p.stat().st_mode & 0o777 == 0o700
            for p in [ROOT, *(ROOT / x for x in DIRS)]
        ),
    )
    test(
        "Original permissions",
        lambda: (
            checks["Private directories"]
            and all(
                not p.is_symlink() and (p.is_dir() or p.stat().st_mode & 0o777 == 0o444)
                for p in (ROOT / "library/originals").rglob("*")
            )
        ),
    )
    test("Free space >50 GB", lambda: shutil.disk_usage(ROOT.parent).free > 50 * 10**9)
    test(
        "Python 3.12, uv and ExifTool",
        lambda: (
            sys.version_info[:2] == (3, 12)
            and shutil.which("uv")
            and shutil.which("exiftool")
        ),
    )

    def blocked():
        try:
            checked("setup", "https://example.org")
        except PermissionError:
            return True
        return False

    test("Network allowlist", blocked)
    cfg = ROOT / "jharokha.toml"
    test(
        "Repository and config scan",
        lambda: scan() and not SECRET.search(cfg.read_bytes()),
    )
    test(
        "Pre-commit guard",
        lambda: (
            git("config", "--get", "core.hooksPath").strip() == b"hooks"
            and os.access(REPO / "hooks/pre-commit", os.X_OK)
        ),
    )

    def locked():
        ai = tomllib.loads(cfg.read_text())["ai"]
        return (
            ai["channel"] == "disabled"
            and ai["cloud_may_see"] == "none"
            and ai["spend_stop_usd"] == 0
        )

    test("Offline mode · $0 limit", locked)
    ok, total = weights()
    checks[f"Model files verified ({ok}/{total})"] = ok == total and total > 0
    checks["Judge canary · disabled"] = False
    checks["Frames Keychain, OAuth and Aura test · disconnected"] = False
    for k, v in checks.items():
        print("PASS" if v else "WAIT", k)
    return 0 if all(checks.values()) else 1


def main():
    p = argparse.ArgumentParser()
    p.add_argument("command", choices=["setup", "doctor", "review"])
    p.add_argument("--no-browser", action="store_true")
    a = p.parse_args()
    if a.command == "doctor":
        return doctor()
    setup()
    if a.command == "setup":
        print("Private directories ready. Cloud AI and uploads disabled.")
        return
    import uvicorn

    from .review.server import BASE, create

    token = secrets.token_urlsafe()
    from .review.library import current

    app = create(current(ROOT), token)
    url = BASE + "/start?t=" + token
    if a.no_browser:
        print(url, flush=True)
    else:
        threading.Timer(1, webbrowser.open, args=[url]).start()
    uvicorn.run(app, host="127.0.0.1", port=8737, access_log=False, log_level="warning")
