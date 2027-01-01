from datetime import date

import numpy as np
import pytest

from jharokha.review.server import apply, initial
from jharokha.search.engine import Engine
from jharokha.search.query import parse

PEOPLE = [
    {"name": "Ravi", "relation": "me"},
    {"name": "Sam", "relation": "wife"},
    {"name": "Mira", "relation": "mother"},
    {"name": "Jay", "relation": "father"},
]


@pytest.mark.parametrize(
    "request_text,expected",
    [
        ("20 photos where I look calm", ["Ravi"]),
        ("Show me 10 portraits of Sam", ["Sam"]),
        ("me and my wife", ["Ravi", "Sam"]),
        ("my parents", ["Mira", "Jay"]),
        ("photos of us", ["Ravi", "Sam"]),
        ("Ravi and Sam", ["Ravi", "Sam"]),
        ("five photos of mom and dad", ["Mira", "Jay"]),
    ],
)
def test_who(request_text, expected):
    assert {p["name"] for p in parse(request_text, "Ravi", PEOPLE)[3]} == set(expected)


def test_dates():
    count, label, inside, _, visual = parse(
        "Make a 12-photo album of me looking calm from fall of2024", "Ravi", PEOPLE
    )
    assert count == 12 and visual == "calm" and label == "Sep – Nov 2024"
    assert inside(date(2024, 9, 1)) and inside(date(2024, 11, 30))
    assert not inside(date(2024, 12, 1)) and not inside(None)
    winter = parse("winter 2024", "Ravi", [])[2]
    assert winter(date(2025, 2, 28)) and not winter(date(2024, 1, 1))
    assert parse("photos from April 2024", "Ravi", [])[2](date(2024, 4, 30))
    assert parse("photos on 2024-04-30", "Ravi", [])[2](date(2024, 4, 30))


@pytest.mark.parametrize(
    "text",
    [
        "I look calm",
        "photos of my wife",
        "photos of us",
        "0 pictures",
        "501 shots",
        "1000 photos",
    ],
)
def test_no_guess(text):
    with pytest.raises(ValueError):
        parse(text, "Ravi", [])


def test_intersection_and_privacy(tmp_path):
    ids = list("abcd")
    items = [{"date": "April 05, 2024", "id": v, "quality": 50} for v in ids]
    np.savez(
        tmp_path / "faces-v1.npz",
        ids=ids,
        keys=list("abcbcd"),
        boxes=[[0, 0, 100, 100]] * 6,
        confidence=[0.97] * 6,
        vectors=[[1.0, 0.0]] * 3 + [[0.0, 1.0]] * 3,
    )
    e = Engine(tmp_path, items)
    s = initial([])
    s["names"] = {
        str(g[0]): {"name": p["name"], "relations": {"Ravi": p["relation"]}}
        for g, p in zip(e.clusters, PEOPLE)
    }
    s["labels"] = {"c": "never", "b": "just_us"}
    r = e.search("20 photos of me and my wife from spring 2024", "Ravi", s)
    assert r["ids"] == ["b"] and r["target"] == 20
    excluded = next(j for j in e.clusters[0] if e.keys[j] == "b")
    first = s["names"][str(e.clusters[0][0])]
    first["excluded"] = [excluded]
    assert not e.search("photos of me and my wife", "Ravi", s)["ids"]
    first["excluded"] = []
    assert not e.search("photos from fall 2024", "Ravi", s)["ids"]
    apply(s, {"op": "save_search", "name": "Test", "ids": r["ids"]}, ids)
    assert s["albums"][0]["room"] == "Private draft"
    with pytest.raises(ValueError):
        apply(s, {"op": "approve", "index": 0}, ids)
    apply(s, {"op": "label", "id": "b", "value": "never"}, ids)
    assert not s["albums"][0]["ids"]
