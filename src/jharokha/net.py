"""Only outbound HTTP boundary. No environment proxies or automatic redirects."""

import httpx

HOSTS = {
    "setup": {
        "huggingface.co",
        "cdn-lfs.huggingface.co",
        "cdn-lfs.hf.co",
        "cas-bridge.xethub.hf.co",
        "us.aws.cdn.hf.co",
    },
    "publish": {
        "photoslibrary.googleapis.com",
        "oauth2.googleapis.com",
        "accounts.google.com",
    },
    "api": {"api.anthropic.com"},
}


def checked(purpose, url):
    if purpose != "setup":
        raise PermissionError("Live services disabled")
    u = httpx.URL(url)
    if (
        u.scheme != "https"
        or u.host not in HOSTS.get(purpose, ())
        or u.port not in (None, 443)
        or u.userinfo
        or u.fragment
        or "\\" in str(url)
    ):
        raise PermissionError("Network policy denied request")
    return u


def request(*args, **kwargs):
    raise PermissionError("Offline preview blocks all outbound requests")


download = request


def fetch_locked(row, destination):
    """Setup only. Request a pinned artifact, resuming verified-length partials."""
    import hashlib
    import time
    from pathlib import Path

    destination = Path(destination)
    destination.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    part = destination.with_suffix(destination.suffix + ".part")
    if destination.is_symlink() or part.is_symlink():
        raise PermissionError

    def verified(p):
        if not p.is_file() or p.stat().st_size != row["size"]:
            return False
        h = (
            hashlib.sha256()
            if not row["digest"].startswith("git:")
            else hashlib.sha1(f"blob {row['size']}\0".encode())
        )
        with p.open("rb") as f:
            while chunk := f.read(2**20):
                h.update(chunk)
        return h.hexdigest() == row["digest"].removeprefix("git:")

    if verified(destination):
        return
    url = "https://huggingface.co/{repo}/resolve/{revision}/{path}".format(**row)
    with httpx.Client(trust_env=False, timeout=90) as client:
        for retry in range(6):
            if verified(part):
                part.replace(destination)
                return
            start = part.stat().st_size if part.exists() else 0
            if start >= row["size"]:
                start = 0
            target = url
            try:
                for _ in range(6):
                    with client.stream(
                        "GET",
                        checked("setup", target),
                        headers={"Range": f"bytes={start}-"} if start else {},
                    ) as response:
                        if response.is_redirect:
                            target = response.url.join(response.headers["location"])
                            if target.host not in HOSTS["setup"]:
                                raise PermissionError(
                                    "Unverified download host: " + target.host
                                )
                            continue
                        response.raise_for_status()
                        if response.status_code == 206:
                            if not response.headers.get("content-range", "").startswith(
                                f"bytes {start}-"
                            ):
                                raise OSError("bad range")
                        else:
                            start = 0
                        with part.open("ab" if start else "wb") as f:
                            for block in response.iter_bytes(2**20):
                                if f.tell() + len(block) > row["size"]:
                                    raise OSError("unexpected length")
                                f.write(block)
                        break
            except httpx.HTTPError as e:
                print(
                    type(e).__name__,
                    getattr(getattr(e, "response", None), "status_code", None),
                    flush=True,
                )
                time.sleep(2 + retry)
        if not verified(part):
            raise OSError("download incomplete or digest mismatch")
        part.replace(destination)
