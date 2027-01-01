import json
import os
from concurrent.futures import ThreadPoolExecutor

from .config import REPO, ROOT
from .net import fetch_locked


def main():
    os.umask(0o077)

    def install(row):
        p = ROOT / "models" / row["repo"] / row["path"]
        if not p.resolve().is_relative_to(ROOT / "models"):
            raise PermissionError
        fetch_locked(row, p)
        print("Verified", row["repo"], row["path"], flush=True)

    rows = json.loads((REPO / "models.lock.json").read_text())
    with ThreadPoolExecutor(4) as pool:
        list(
            pool.map(
                install,
                [
                    r
                    for r in rows
                    if r["repo"].startswith(
                        ("immich-app/", "google/", "mlx-community/")
                    )
                ],
            )
        )


if __name__ == "__main__":
    main()
