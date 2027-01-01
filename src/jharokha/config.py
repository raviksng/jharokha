import hashlib
import json
import os
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
ROOT = Path.home() / "JharokhaPreview"
DIRS = (
    "inbox",
    "library",
    "library/originals",
    "library/derived",
    "catalog",
    "catalog/vectors",
    "exports",
    "models",
    "logs",
    "runs",
    "preview",
)


def setup(root=ROOT):
    os.umask(0o077)
    if root.resolve().is_relative_to(REPO):
        raise PermissionError
    for name in ("", *DIRS):
        p = root / name
        if p.is_symlink():
            raise PermissionError
        p.mkdir(mode=0o700, exist_ok=True)
        if p.stat().st_uid != os.getuid() or p.stat().st_mode & 0o777 != 0o700:
            raise PermissionError("Expected private directories (0700)")
    config = root / "jharokha.toml"
    if config.is_symlink():
        raise PermissionError
    if not config.exists():
        with config.open("xb") as f:
            f.write((REPO / "jharokha.example.toml").read_bytes())


def weights(root=ROOT):
    rows = json.loads((REPO / "models.lock.json").read_text())
    good = 0
    for row in rows:
        p = root / "models" / row["repo"] / row["path"]
        if (
            not p.resolve().is_relative_to(root / "models")
            or not p.is_file()
            or p.stat().st_size != row["size"]
        ):
            continue
        expected = row["digest"]
        h = hashlib.sha256()
        if expected.startswith("git:"):
            h = hashlib.sha1(f"blob {row['size']}\0".encode())
        with p.open("rb") as f:
            while chunk := f.read(1024**2):
                h.update(chunk)
        good += h.hexdigest() == expected.removeprefix("git:")
    return good, len(rows)
