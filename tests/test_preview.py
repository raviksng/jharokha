import pytest
from fastapi.testclient import TestClient
from hypothesis import given
from hypothesis import strategies as st

from jharokha import net
from jharokha.config import setup
from jharokha.guard import unsafe
from jharokha.providers.base import Disabled, restrict
from jharokha.review import server


@pytest.mark.parametrize("method", ["judge", "plan", "publish", "analyze"])
def test_off(method, monkeypatch):
    monkeypatch.setenv("ANTHROPIC_API_KEY", "dummy")
    with pytest.raises(PermissionError):
        getattr(Disabled(), method)()
    with pytest.raises(PermissionError):
        net.request("api", "POST", "https://api.anthropic.com")


@pytest.mark.parametrize(
    "url",
    [
        "http://huggingface.co",
        "https://huggingface.co.evil.org",
        "https://user@huggingface.co",
        "https://huggingface.co:444",
        "https://localhost",
        "https://api.anthropic.com",
    ],
)
def test_denied(url):
    with pytest.raises(PermissionError):
        net.checked("setup", url)


@given(st.sampled_from(server.ROOMS), st.text(), st.booleans())
def test_tier(local, data, uncertain):
    assert server.ROOMS.index(
        restrict(local, uncertain, data, "end_turn")
    ) >= server.ROOMS.index(local)


def test_valid_result():
    data = '{"room":"everyone","room_confidence":0.9,"room_reasons":[],"keeper_score":78,"moment":"","caption":"","flags":[]}'
    assert restrict("everyone", False, data, "end_turn") == "everyone"
    for local, flag, stop in [
        ("just_us", False, "end_turn"),
        ("everyone", True, "end_turn"),
        ("everyone", False, "refusal"),
    ]:
        assert restrict(local, flag, data, stop) == "just_us"
    assert (
        restrict("everyone", False, data.replace("78", "101"), "end_turn") == "just_us"
    )


@pytest.mark.parametrize("room", ["TV", "Bedroom", "Living room"])
def test_draft(room):
    ids = list("abcd")
    s = server.initial(ids)
    s["labels"] = dict(zip(ids, server.ROOMS))
    server.apply(s, {"op": "create", "name": "Trip", "room": room}, ids)
    album = s["albums"][0]
    assert album["ids"] == (["a", "b"] if room == "Bedroom" else ["a"])
    server.apply(s, {"op": "approve", "index": 0}, ids)
    server.apply(s, {"op": "label", "id": "a", "value": "never"}, ids)
    assert not album["approved"] and "a" not in album["ids"]


def test_guard():
    for b in [
        b"\xff\xd8\xff",
        b"xxxxftyp",
        b"a" * 1000001,
        b"import socket",
        b"from urllib import request",
        b"api_key=" + b"x" * 32,
    ]:
        assert unsafe("x.py", b)


def test_local(tmp_path, monkeypatch):
    root = tmp_path / "private"
    setup(root)
    setup(root)
    assert root.stat().st_mode & 0o777 == 0o700
    monkeypatch.setattr(server, "fixtures", lambda folder: [{"id": "abc"}])
    c = TestClient(server.create(root, "test"), base_url=server.BASE)
    assert c.get("/state").status_code == 403
    assert c.get("/start?t=test").status_code == 200
    assert c.get("/start?t=test", follow_redirects=False).status_code != 303
    assert c.get("/photo/not-a-sha").status_code == 404
    assert c.get("/state", headers={"Host": "evil.example"}).status_code == 403
    assert c.post("/action", json={}).status_code == 403
    c.headers.update({"Origin": server.BASE, "X-CSRF": c.get("/state").json()["csrf"]})
    assert c.post("/action", json={"op": "owner", "value": "Ravi", "rev": 0}).is_success
    assert c.post(
        "/action", json={"op": "label", "id": "abc", "value": "everyone", "rev": 0}
    ).is_success
    assert c.post("/action", json={"op": "undo", "rev": 0}).status_code == 409
    assert c.post("/action", json={"op": "undo", "rev": 1}).json()["labels"] == {}


def test_private(tmp_path):
    import json
    from hashlib import sha256
    from uuid import uuid4

    from jharokha.review.library import current, personal

    folder = tmp_path / str(uuid4())
    folder.mkdir()
    (tmp_path / "current").write_text(folder.name)
    data = b"fixture"
    key = sha256(data).hexdigest()
    (folder / (key + ".jpg")).write_bytes(data)
    row = {
        "id": key,
        "date": "2026-01-02",
        "faces": 2,
        "words": 13,
        "utility": False,
        "quality": 63,
        "caption": "DO NOT DISPLAY",
    }
    manifest = folder / "results.json"
    manifest.write_text(json.dumps([row]))
    assert current(tmp_path) == folder
    c = TestClient(server.create(folder, "once"), base_url=server.BASE)
    c.get("/start?t=once")
    s = c.get("/state").json()
    assert s["personal"] and s["groups"] == [] and not s["labels"]
    assert "DO NOT DISPLAY" not in str(s)
    assert s["items"][0]["flag"] == "Text-heavy image"
    assert c.get("/photo/" + key).status_code == 404
    c.headers.update({"Origin": server.BASE, "X-CSRF": s["csrf"]})
    assert c.post(
        "/action", json={"op": "owner", "value": "Sam", "rev": 0}
    ).is_success
    assert c.get("/photo/" + key).content == data
    row["id"] = "../outside"
    manifest.write_text(json.dumps([row]))
    with pytest.raises(ValueError):
        personal(folder)


def test_frame_choices_are_private_by_default():
    state = server.initial(["a", "b"])

    def choose(value, **kwargs):
        server.apply(
            state, dict(op="destination", id="a", value=value, **kwargs), ["a", "b"]
        )

    with pytest.raises(ValueError):
        choose("living")
    choose("both", guest=True)
    assert state["labels"]["a"] == "everyone"
    server.apply(state, {"op": "label", "id": "a", "value": "just_us"}, ["a"])
    assert "a" not in state["destinations"]
    with pytest.raises(ValueError):
        choose("both", guest=True)
    choose("bedroom")
    choose("none")
    assert state["destinations"]["a"] == "none"
    server.apply(state, {"op": "label", "id": "a", "value": "never"}, ["a"])
    with pytest.raises(ValueError):
        choose("bedroom")
    assert "a" not in state["destinations"]
