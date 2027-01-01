"""Read only the numeric fields produced by the local Vision helper."""

import json
import re
from datetime import date
from hashlib import sha256
from uuid import UUID


def current(root):
    marker = root / "current"
    if not marker.exists():
        return root / "preview"
    if marker.is_symlink():
        raise PermissionError
    folder = root / str(UUID(marker.read_text()))
    if (
        folder.is_symlink()
        or not folder.is_dir()
        or not (folder / "results.json").is_file()
    ):
        raise PermissionError
    return folder


def signals(r):
    for k in ("faces", "words", "quality"):
        if type(r[k]) is not int or r[k] < 0:
            raise ValueError
    if r["quality"] > 100 or type(r["utility"]) is not bool:
        raise ValueError
    return {k: r[k] for k in ("faces", "words", "quality", "utility")}


def personal(folder):
    manifest = folder / "results.json"
    if manifest.is_symlink():
        raise PermissionError
    rows = json.loads(manifest.read_bytes())
    if not 1 <= len(rows) <= 500:
        raise ValueError
    items = []
    for i, r in enumerate(rows, 1):
        key = r["id"]
        if not re.fullmatch("[a-f0-9]{64}", key):
            raise ValueError
        file = folder / (key + ".jpg")
        if file.is_symlink() or sha256(file.read_bytes()).hexdigest() != key:
            raise PermissionError
        info = signals(r)
        flag = (
            "Text-heavy image"
            if info["words"] > 12
            else "Possible utility image"
            if info["utility"]
            else None
        )
        items.append(
            {
                "id": key,
                "flag": flag,
                "date": date.fromisoformat(r["date"]).strftime("%B %d, %Y")
                if r["date"]
                else "Date unknown",
                "title": f"Photograph {i:03d}",
                **info,
            }
        )
    return items
