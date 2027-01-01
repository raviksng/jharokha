import ast
import re
import subprocess

from .config import REPO

SECRET = re.compile(
    rb"""(?i)(?:sk-(?:ant-|proj-)?[a-z0-9_-]{20,}|AIza[\w-]{30,}|AKIA[A-Z0-9]{16}|gh[pousr]_[\w]{24,}|-----BEGIN (?:RSA |EC )?PRIVATE KEY|(?:api[_-]?key|refresh[_-]?token|client[_-]?secret|password)\s*[:=]\s*["']?[a-z0-9_./+-]{8,})"""
)
MAGIC = (
    b"\xff\xd8\xff",
    b"\x89PNG",
    b"GIF8",
    b"II*\0",
    b"MM\0*",
    b"RIFF",
    b"BM",
    b"PK\x03\x04",
    b"\x1f\x8b",
    b"7z\xbc\xaf",
    b"Rar!",
    b"\0\0\0\x0cjP",
)


def unsafe(name, b):
    if (
        len(b) > 1_000_000
        or b.startswith(MAGIC)
        or b[4:8] == b"ftyp"
        or b[257:262] == b"ustar"
        or SECRET.search(b)
    ):
        return True
    if re.search(
        r"(?i)(?:^|/)(?:results\.json|vision\.json|manifest[^/]*\.csv|\.env.*|jharokha\.toml)$|\.(?:jpeg|jpg|heic|png|mov|mp4|zip|gz|tar|key|pem|npy|npz|onnx|safetensors|pt|pth|sqlite3?|db|avif|webp|gif|tiff?|raw|dng|heif|7z|mkv)$",
        name,
    ):
        return True
    if name.endswith(".py") and name != "src/jharokha/net.py":
        for n in ast.walk(ast.parse(b)):
            modules = (
                [a.name for a in n.names]
                if isinstance(n, ast.Import)
                else [
                    n.module or "",
                    *((n.module or "") + "." + a.name for a in n.names),
                ]
                if isinstance(n, ast.ImportFrom)
                else []
            )
            if any(
                m == v or m.startswith(v + ".")
                for m in modules
                for v in ("httpx", "requests", "urllib.request", "socket", "aiohttp")
            ):
                return True
    return False


def git(*args):
    return subprocess.check_output(["git", *args], cwd=REPO)


def scan(staged=False):
    paths = (
        git("diff", "--cached", "--name-only", "--diff-filter=ACMR", "-z")
        if staged
        else git("ls-files", "-co", "--exclude-standard", "-z")
    )
    for raw in paths.split(b"\0"):
        if not raw:
            continue
        name = raw.decode()
        p = REPO / name
        if p.is_symlink():
            return False
        if not staged and not p.exists():
            continue
        if not staged and p.stat().st_size > 1_000_000:
            return False
        if unsafe(name, git("show", ":" + name) if staged else p.read_bytes()):
            return False
    return True


if __name__ == "__main__":
    import sys

    if not scan("--staged" in sys.argv):
        sys.exit("Blocked unsafe file or network import")
