import json
import secrets
import sqlite3
from contextlib import closing
from functools import lru_cache
from io import BytesIO
from pathlib import Path

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import FileResponse, RedirectResponse, Response
from PIL import Image

from ..search.engine import Engine
from .fixtures import fixtures
from .library import personal, signals

HOST = "127.0.0.1:8737"
BASE = "http://" + HOST
STATIC = Path(__file__).parent / "static"
ROOMS = ("everyone", "just_us", "never")
OWNERS = ("Ravi", "Sam")


def initial(ids):
    return {
        "labels": {},
        "stars": {},
        "groups": [
            {"name": "", "ids": ids[i : i + 4], "hidden": False}
            for i in range(0, len(ids), 4)
        ],
        "albums": [],
    }


def apply(s, a, ids):
    op = a["op"]
    key = a.get("id")
    if op in ("label", "star", "skip"):
        if key not in ids:
            raise ValueError
        if op == "label":
            if a["value"] not in ROOMS:
                raise ValueError
            s["labels"][key] = a["value"]
            routes = s.setdefault("destinations", {})
            if a["value"] == "never" or (
                a["value"] == "just_us" and routes.get(key) in ("living", "both")
            ):
                routes.pop(key, None)
            for album in s["albums"]:
                if key in album["ids"]:
                    album["approved"] = False
                    if not allowed(s, key, album["room"]):
                        album["ids"].remove(key)
        if op == "star":
            if type(a["value"]) is not bool:
                raise ValueError
            s["stars"][key] = a["value"]
    elif op in ("rename", "merge", "split", "hide"):
        groups = s["groups"]
        g = groups[a["index"]]
        if op == "rename":
            g["name"] = name(a)
        if op == "hide":
            g["hidden"] = not g["hidden"]
        if op == "merge":
            other = groups[a["target"]]
            if other is g:
                raise ValueError
            g["ids"].extend(other["ids"])
            groups.remove(other)
        if op == "split":
            if key not in g["ids"] or len(g["ids"]) < 2:
                raise ValueError
            g["ids"].remove(key)
            groups.append({"name": "", "ids": [key], "hidden": False})
    elif op == "destination":
        room = a["value"]
        tier = s["labels"].get(key)
        if (
            key not in ids
            or tier == "never"
            or room not in ("living", "both", "bedroom", "none")
        ):
            raise ValueError
        if room in ("living", "both") and tier != "everyone":
            if tier is not None or a.get("guest") is not True:
                raise ValueError
            apply(s, {"op": "label", "id": key, "value": "everyone"}, ids)
        elif room == "bedroom" and tier is None:
            apply(s, {"op": "label", "id": key, "value": "just_us"}, ids)
        s.setdefault("destinations", {})[key] = room
    elif op == "save_search":
        chosen = a["ids"]
        if (
            not isinstance(chosen, list)
            or not 1 <= len(chosen) <= 500
            or len(set(chosen)) != len(chosen)
            or any(k not in ids or s["labels"].get(k) == "never" for k in chosen)
        ):
            raise ValueError
        s["albums"].append(
            {"name": name(a), "room": "Private draft", "ids": chosen, "approved": False}
        )
    elif op == "create":
        room = a["room"]
        if room not in ("Living room", "TV", "Bedroom"):
            raise ValueError
        picks = [k for k in ids if allowed(s, k, room) and s["stars"].get(k, True)]
        if not picks:
            raise ValueError
        s["albums"].append(
            {"name": name(a), "room": room, "ids": picks, "approved": False}
        )
    elif op in ("drop", "keep", "move", "approve"):
        album = s["albums"][a["index"]]
        picks = album["ids"]
        if album["approved"]:
            raise ValueError
        if op == "drop":
            picks.remove(key)
        if op == "keep" and key in ids and key not in picks:
            picks.append(key)
        if op == "move":
            picks.remove(key)
            picks.insert(a["target"], key)
        if op == "approve":
            if album["room"] == "Private draft":
                raise ValueError
            if not picks:
                raise ValueError
            album["approved"] = True
        if not all(allowed(s, k, album["room"]) for k in picks):
            raise ValueError
    else:
        raise ValueError


def name(a):
    v = a["name"].strip()
    if not 1 <= len(v) <= 60:
        raise ValueError
    return v


def allowed(s, k, room):
    tier = s["labels"].get(k)
    if room == "Private draft":
        return tier != "never"
    return tier == "everyone" or (tier == "just_us" and room == "Bedroom")


def create(folder, token):
    private = (folder / "results.json").exists()
    items = personal(folder) if private else fixtures(folder)
    if not private and (folder / "vision.json").is_file():
        scores = json.loads((folder / "vision.json").read_text())
        for item in items:
            if item["id"] in scores:
                item.update(signals(scores[item["id"]]))
    ids = [x["id"] for x in items]
    engine = (
        Engine(folder, items)
        if private and (folder / "faces-v1.npz").is_file()
        else None
    )
    db = folder / "preview.db"
    if db.is_symlink():
        raise PermissionError
    with closing(sqlite3.connect(db)) as c:
        c.execute(
            "CREATE TABLE IF NOT EXISTS decisions(rev INTEGER PRIMARY KEY, time TEXT DEFAULT CURRENT_TIMESTAMP, owner TEXT, op TEXT, state TEXT, previous INTEGER)"
        )
    app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
    session, csrf = secrets.token_urlsafe(), secrets.token_urlsafe()
    active = {"token": token, "owner": None}

    @app.middleware("http")
    async def guard(req: Request, next_call):
        if req.headers.get("host") != HOST:
            raise_403 = True
        elif (
            req.url.path == "/start"
            and active["token"]
            and req.query_params.get("t") == active["token"]
        ):
            active["token"] = None
            r = RedirectResponse("/", 303)
            r.set_cookie("session", session, httponly=True, samesite="strict")
            r.headers["Referrer-Policy"] = "no-referrer"
            r.headers["Cache-Control"] = "no-store"
            return r
        else:
            raise_403 = req.cookies.get("session") != session or (
                req.method != "GET"
                and (
                    req.method != "POST"
                    or req.headers.get("origin") != BASE
                    or req.headers.get("x-csrf") != csrf
                )
            )
        if raise_403:
            return Response(status_code=403)
        r = await next_call(req)
        r.headers.update(
            {
                "Cache-Control": "no-store",
                "Content-Security-Policy": "default-src 'self'; frame-ancestors 'none'; object-src 'none'; base-uri 'none'",
                "X-Content-Type-Options": "nosniff",
                "Referrer-Policy": "no-referrer",
            }
        )
        return r

    @app.get("/")
    def home():
        return FileResponse(STATIC / "index.html")

    @app.get("/asset/{file}")
    def asset(file: str):
        if file not in ("app.js", "style.css", "search.js", "frames.js"):
            raise HTTPException(404)
        return FileResponse(STATIC / file)

    @lru_cache(maxsize=500)
    def thumb(sha):
        with Image.open(folder / (sha + ".jpg")) as image:
            image.draft("RGB", (480, 480))
            image.thumbnail((600, 600))
            buf = BytesIO()
            image.convert("RGB").save(buf, format="JPEG", quality=84)
            return buf.getvalue()

    @app.get("/photo/{sha}")
    def photo(sha: str, small: bool = False):
        if (
            (private and not active["owner"])
            or sha not in ids
            or (folder / (sha + ".jpg")).is_symlink()
        ):
            raise HTTPException(404)
        if small:
            return Response(thumb(sha), media_type="image/jpeg")
        return FileResponse(folder / (sha + ".jpg"))

    def transact(a=None):
        with closing(sqlite3.connect(db)) as c, c:
            c.execute("BEGIN IMMEDIATE")

            def read(rev):
                if not rev:
                    return initial([] if private else ids)
                return json.loads(
                    c.execute(
                        "SELECT state FROM decisions WHERE rev=?", (rev,)
                    ).fetchone()[0]
                )

            rev, prev, who = c.execute(
                "SELECT rev,previous,owner FROM decisions ORDER BY rev DESC LIMIT 1"
            ).fetchone() or (0, None, None)
            state = read(rev)
            if a is not None:
                if a.get("rev") != rev:
                    raise HTTPException(409)
                op = a["op"]
                if op == "owner":
                    if active["owner"] or a["value"] not in OWNERS:
                        raise ValueError
                    active["owner"] = a["value"]
                else:
                    if not active["owner"]:
                        raise ValueError
                    if op == "undo":
                        if prev is None or who != active["owner"]:
                            raise ValueError
                        state = read(prev)
                        prev = c.execute(
                            "SELECT previous FROM decisions WHERE rev=? AND owner=?",
                            (prev, who),
                        ).fetchone() or (None,)
                        prev = prev[0]
                    else:
                        if op == "identity":
                            if not engine or a["key"] not in {
                                str(g[0]) for g in engine.clusters
                            }:
                                raise ValueError
                            names = state.setdefault("names", {})
                            key = a["key"]
                            members = next(
                                g for g in engine.clusters if str(g[0]) == key
                            )
                            excluded = a.get("excluded", [])
                            if (
                                not isinstance(excluded, list)
                                or not all(
                                    type(j) is int and j in members for j in excluded
                                )
                                or len(set(excluded)) >= len(members)
                            ):
                                raise ValueError
                            person = a["name"].strip()
                            rel = a["relation"].strip().lower()
                            if (
                                len(person) > 48
                                or len(rel) > 25
                                or not all(
                                    c.isalpha() or c in " .'-" for c in person + rel
                                )
                            ):
                                raise ValueError
                            if rel and not person:
                                raise ValueError
                            if (
                                rel == "me"
                                and person.casefold() != active["owner"].casefold()
                            ):
                                raise ValueError
                            if not person:
                                names.pop(key, None)
                            else:
                                entry = names.setdefault(key, {"relations": {}})
                                if (
                                    entry.get("name", "").casefold()
                                    != person.casefold()
                                ):
                                    entry["relations"] = {}
                                entry["name"] = person
                                entry["excluded"] = sorted(set(excluded))
                                for other in names.values():
                                    if other["name"].casefold() == person.casefold():
                                        other["relations"][active["owner"]] = rel
                        else:
                            apply(state, a, ids)
                        prev = rev
                    rev = c.execute(
                        "INSERT INTO decisions(owner,op,state,previous) VALUES(?,?,?,?)",
                        (active["owner"], op, json.dumps(state), prev),
                    ).lastrowid
                    who = active["owner"]
            return dict(
                **{k: v for k, v in state.items() if k != "names"},
                people=engine.faces(state.get("names", {}), active["owner"])
                if active["owner"] and engine
                else [],
                searchable=bool(engine),
                items=items,
                personal=private,
                owner=active["owner"],
                csrf=csrf,
                rev=rev,
                undo=prev is not None and who == active["owner"],
            )

    @app.get("/state")
    def state():
        return transact()

    @app.post("/action")
    def action(a: dict):
        try:
            return transact(a)
        except (KeyError, TypeError, AttributeError, IndexError, ValueError):
            raise HTTPException(400) from None

    @app.get("/face/{index}")
    def face(index: int):
        if not active["owner"] or not engine or not 0 <= index < len(engine.keys):
            raise HTTPException(404)
        return Response(engine.avatar(index), media_type="image/jpeg")

    @app.post("/search")
    def search(a: dict):
        if not engine or not active["owner"]:
            raise HTTPException(403)
        prompt = a.get("prompt")
        if type(prompt) is not str or not 1 <= len(prompt) <= 320:
            raise HTTPException(400, "Enter a short request.")
        with closing(sqlite3.connect(db)) as c:
            row = c.execute(
                "SELECT state FROM decisions ORDER BY rev DESC LIMIT 1"
            ).fetchone()
        state = json.loads(row[0]) if row else initial([])
        try:
            return engine.search(prompt, active["owner"], state, a.get("deep") is True)
        except ValueError as error:
            msg = str(error)
            if not msg.startswith(
                (
                    "Use ",
                    "Choose ",
                    "Enter ",
                    "In People",
                    "Name your",
                    "Set ",
                    "More than",
                    "Semantic indexing",
                )
            ):
                msg = "Check the search dates or wording."
            raise HTTPException(422, msg) from None
        except (RuntimeError, OSError, ImportError, AttributeError, TypeError):
            raise HTTPException(
                503, "Local model unavailable. Try a date or person filter."
            ) from None

    return app
