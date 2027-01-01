"""Local prompt interpretation. Names and dates are hard filters, model scores only rank."""

import calendar
import re
from datetime import date

SEASONS = {"spring": 3, "summer": 6, "fall": 9, "autumn": 9, "winter": 12}
MONTHS = {
    m.lower(): i
    for names in (calendar.month_name, calendar.month_abbr)
    for i, m in enumerate(names)
    if i
}
MONTHS["sept"] = 9
RELATIONS = {
    "wife": "spouse",
    "husband": "spouse",
    "spouse": "spouse",
    "partner": "spouse",
    "mom": "mother",
    "mum": "mother",
    "mama": "mother",
    "mother": "mother",
    "dad": "father",
    "papa": "father",
    "father": "father",
    "brother": "brother",
    "sister": "sister",
    "daughter": "daughter",
    "son": "son",
    "friend": "friend",
    "grandma": "grandmother",
    "grandpa": "grandfather",
    "parents": "parents",
    "kids": "children",
    "children": "children",
    "siblings": "siblings",
}
GROUPS = {
    "parents": {"mother", "father"},
    "children": {"daughter", "son", "child"},
    "siblings": {"brother", "sister", "sibling"},
}
NUMBERS = {
    "one": 1,
    "two": 2,
    "three": 3,
    "four": 4,
    "five": 5,
    "six": 6,
    "seven": 7,
    "eight": 8,
    "nine": 9,
    "ten": 10,
    "twelve": 12,
    "fifteen": 15,
    "twenty": 20,
    "thirty": 30,
    "forty": 40,
    "fifty": 50,
    "hundred": 100,
}


def phrase(term):
    return r"(?<!\w)" + re.escape(term) + r"(?!\w)"


def dates(text):
    years = [int(x) for x in re.findall(r"\b(?:19|20)\d{2}\b", text)]
    if len(set(years)) > 1:
        raise ValueError("Use one year per search.")
    year = years[0] if years else None
    iso = re.search(r"\b(?:19|20)\d{2}-\d\d-\d\d\b", text)
    if iso:
        d = date.fromisoformat(iso.group())
        return text.replace(iso.group(), ""), d.strftime("%b %d, %Y"), lambda x: x == d
    terms = [x for x in [*SEASONS, *MONTHS] if re.search(phrase(x), text)]
    if len(terms) > 1:
        raise ValueError("Choose a single month or season.")
    t = terms[0] if terms else None
    if not t and not year:
        return text, "", lambda x: True
    if t:
        text = re.sub(phrase(t), " ", text)
    if year:
        text = re.sub(phrase(str(year)), " ", text)
    m = SEASONS.get(t, MONTHS.get(t, 1))
    span = 3 if t in SEASONS else 1 if t else 12
    end = (m + span - 2) % 12 + 1
    label = calendar.month_abbr[m]
    if span > 1:
        if year and end < m:
            label += f" {year}"
        label += " – " + calendar.month_abbr[end]
    if year:
        label += " " + str(year + int(end < m))

    def inside(d):
        if not d:
            return False
        if year:
            return 0 <= (d.year - year) * 12 + d.month - m < span
        return (d.month - m) % 12 < span

    return text, label, inside


def parse(prompt, owner, people, default=20):
    text = " ".join(prompt.lower().replace("’", "'").split())
    if not text or len(text) > 320:
        raise ValueError("Enter a short search.")
    text = re.sub(r"(?<=[a-z])(?=(?:19|20)\d{2}\b)", " ", text)
    text = re.sub(
        r"\b(show|give|find|pull|build|create|make|get|pick) me\b", r"\1", text
    )
    text = re.sub(r"(?<=\d)-(?=photos?\b|pictures?\b)", " ", text)
    text, period, inside = dates(text)
    number = re.search(r"\b(\d+|" + "|".join(NUMBERS) + r")\b", text)
    count = default
    if number:
        token = number.group()
        count = int(token) if token.isdigit() else NUMBERS[token]
        text = text[: number.start()] + " " + text[number.end() :]
    if not 1 <= count <= 500:
        raise ValueError("Choose between 1 and 500 photos.")
    required = []

    def add(person):
        if person not in required:
            required.append(person)

    named = [p for p in people if p.get("name")]
    for p in sorted(named, key=lambda x: -len(x["name"])):
        pattern = phrase(p["name"].lower())
        if re.search(pattern, text):
            add(p)
            text = re.sub(pattern, " ", text)

    def find_self():
        mine = [p for p in named if p.get("relation") == "me"] or [
            p for p in named if p["name"].lower() == owner.lower()
        ]
        if len(mine) != 1:
            raise ValueError("In People, mark your face as Me first.")
        add(mine[0])

    if re.search(r"\b(i|me|myself|my portraits?|my headshots?|i'm|us|we)\b", text):
        find_self()
    if re.search(r"\b(us|we)\b", text):
        spouses = [
            p
            for p in named
            if p.get("relation") in ("spouse", "partner", "wife", "husband")
        ]
        if len(spouses) != 1:
            raise ValueError("Name your partner in People, or use both names.")
        add(spouses[0])
    for rel in [
        *sorted((p.get("relation", "") for p in named), key=len, reverse=True),
        *RELATIONS,
        owner.lower(),
        "ravi",
        "sam",
    ]:
        if not rel or rel == "me":
            continue
        pattern = phrase(rel)
        if not re.search(pattern, text):
            continue
        canonical = RELATIONS.get(rel, rel)
        matches = [
            p
            for p in named
            if RELATIONS.get(p.get("relation"), p.get("relation"))
            in GROUPS.get(canonical, {canonical})
        ]
        if not matches:
            raise ValueError("Set that name or relationship in People first.")
        if len(matches) > 1 and canonical not in GROUPS:
            raise ValueError("More than one person matches. Use a name instead.")
        if canonical == "parents" and len(matches) < 2:
            raise ValueError("Set both parents in People first.")
        for p in matches:
            add(p)
        text = re.sub(pattern, " ", text)
    text = re.sub(
        r"\b(find|create|generate|make|show|pull|give|build|select|pick|get|an?|the|album|named|with|pics?|pictures?|photos?|photographs?|shots?|images?|of|my|our|where|i|me|i'm|myself|we|us|together|both|and|look|looks|looking|from|during|in|on|at|for|that|is|are|please|best|top|great|ones|only)\b",
        " ",
        text,
    )
    visual = " ".join(re.sub(r"[^\w\s-]", " ", text).split())
    return count, period, inside, required, visual
