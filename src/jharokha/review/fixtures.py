"""Generate original travel illustrations in the private preview directory."""

import itertools
import random
from hashlib import sha256
from io import BytesIO

from PIL import Image, ImageChops, ImageColor, ImageDraw

PLACES = [
    "Lake Como, Italy",
    "Jaisalmer, India",
    "Santorini, Greece",
    "Banff, Canada",
    "Kyoto, Japan",
    "Big Sur, California",
    "Udaipur, India",
    "Zermatt, Switzerland",
    "Milford Sound, New Zealand",
    "Sedona, Arizona",
    "Amalfi, Italy",
    "Lake Louise, Canada",
]
PALETTES = [
    "76b8c8 fce4b9 fff4ce 92afa9 527f83 235459 0e353a 52999c ffa45d",
    "be6352 ffd895 fff4bc e19859 bd5b39 84382d 492638 d17744 ffc662",
    "598cc1 ffe1c1 fff6cf 8c9db6 4a70a0 284177 112f50 347fba f68c56",
    "7b9aba f7cee2 fff2df a3acc8 627897 324f6b 152e42 59b2ba e58049",
    "f19489 ffd5b3 fff5d1 c78489 a04e63 623950 302938 d68380 ffd083",
    "437f88 fdd399 ffeeac 8c9c87 547872 345452 172f37 26888a ff9858",
]


def art(i):
    rng = random.Random(i + 137)
    sky, haze, sun, far, mid, near, ink, water, accent = [
        "#" + s for s in PALETTES[i % 6].split()
    ]
    w, h = 1440, 960
    im = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(im)

    def gradient(y0, y1, a, b):
        a, b = map(ImageColor.getrgb, (a, b))
        for y in range(y0, y1):
            t = (y - y0) / (y1 - y0)
            d.line(
                (0, y, w, y), tuple(round(x * (1 - t) + z * t) for x, z in zip(a, b))
            )

    gradient(0, 610, sky, haze)
    sx = 910 if i % 2 == 0 else 490
    sy = 275 + i % 3 * 48
    d.ellipse((sx - 106, sy - 106, sx + 106, sy + 106), sun)
    for _ in range(13):
        x, y = rng.randrange(w), rng.randrange(70, 410)
        d.polygon([(x, y), (x + 80, y - 6), (x + 110, y - 5), (x + 195, y)], haze)

    def ridge(points, c):
        line = []
        for (x, y), (xx, yy) in itertools.pairwise(points):
            a = 0
            for k in range(x, xx, 4):
                a = 0.79 * a + rng.uniform(-5, 5)
                line.append((k, y + (yy - y) * (k - x) / (xx - x) + a))
        d.polygon([(0, h), *line, (w, points[-1][1]), (w, h)], c)

    ridge([(x, rng.randint(230, 490)) for x in range(0, 1441, 120)], far)
    ridge(
        [
            (0, 245),
            (170, 310),
            (390, 455),
            (570, 370),
            (820, 535),
            (1100, 410),
            (1290, 335),
            (1440, 300),
        ],
        mid,
    )
    desert = i in (1, 9)
    ridge(
        [
            (0, 300),
            (180, 393),
            (330, 515),
            (570, 590),
            (680, 604),
            (910, 593),
            (1090, 558),
            (1320, 448),
            (1440, 425),
        ],
        near,
    )
    if not desert:
        gradient(595, h, haze, water)
        for _ in range(1550):
            x, y = rng.randrange(w), rng.randrange(598, h)
            c = (
                sun
                if abs(x - sx) < rng.randrange(15, 125)
                else rng.choice([water, far, haze])
            )
            d.line((x, y, x + rng.randrange(3, 60), y), c, width=rng.choice([1, 2, 3]))
    else:
        ridge([(0, 510), (390, 650), (820, 570), (1220, 440), (1440, 470)], water)
    for x in range(15, 580, 13):
        y = round(535 + x * 0.19)
        height = rng.randint(14, 85)
        d.ellipse((x - 6, y - height, x + 6, y), ink)
    for _ in range(43):
        x = rng.randrange(0, 505)
        y = int(490 + x * 0.25 + rng.randint(0, 49))
        size = rng.randint(18, 54)
        d.rectangle((x, y - size, x + size, y), rng.choice([haze, sun, accent]))
        d.polygon(
            [
                (x - 4, y - size),
                (x + size * 0.4, y - size - 12),
                (x + size + 3, y - size),
            ],
            "#be5837",
        )
        for a in range(x + 4, x + size - 3, 10):
            for b in range(y - size + 5, y - 4, 13):
                d.rectangle((a, b, a + 3, b + 6), near)
    if not desert:
        for x, y, s in [(830, 762, 1), (1050, 678, 0.43), (660, 650, 0.28)]:
            d.polygon(
                [
                    (x - 70 * s, y),
                    (x + 65 * s, y),
                    (x + 44 * s, y + 17 * s),
                    (x - 48 * s, y + 17 * s),
                ],
                ink,
            )
            d.polygon(
                [(x - 4, y - 171 * s), (x - 4, y - 7 * s), (x - 65 * s, y - 7 * s)], sun
            )
            d.polygon(
                [(x + 2, y - 145 * s), (x + 2, y - 7 * s), (x + 56 * s, y - 7 * s)],
                accent,
            )
    for j in range(6):
        x, y = rng.randint(450, 770), rng.randint(110, 280)
        d.line(
            [(x - 14, y - 5), (x - 6, y - 4), (x, y), (x + 6, y - 7), (x + 14, y - 9)],
            ink,
            3,
        )
    for x, y, t in [
        (28, 850, 680),
        (116, 847, 494),
        (1350, 910, 550),
        (1430, 870, 740),
        (1280, 925, 365),
    ]:
        d.polygon([(x - 9, y), (x, y - t), (x + 11, y)], ink)
        for _ in range(330):
            a = rng.random()
            xx = x + rng.gauss(0, 10 + 27 * a)
            yy = y - t + a * t * 0.84
            d.ellipse((xx - 11, yy - 17, xx + 11, yy + 20), ink)
    ridge(
        [
            (0, 740),
            (175, 789),
            (398, 899),
            (620, 967),
            (920, 988),
            (1190, 878),
            (1440, 785),
        ],
        ink,
    )
    for _ in range(500):
        x = rng.randrange(w)
        y = rng.randrange(790, 970)
        if y > 788 + min(x, w - x) * 0.38:
            d.ellipse((x, y, x + 7, y + 6), rng.choice([accent, sun, mid, near]))
    noise = Image.frombytes("L", (w, h), rng.randbytes(w * h)).point(
        lambda a: 128 + (a - 128) * 0.10
    )
    im = ImageChops.add(im, noise.convert("RGB"), offset=-128)
    if i >= 6:
        im = im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    out = BytesIO()
    im.save(out, "JPEG", quality=87)
    return out.getvalue()


def fixtures(folder):
    items = []
    for i, title in enumerate(PLACES):
        data = art(i)
        sha = sha256(data).hexdigest()
        p = folder / (sha + ".jpg")
        if not p.exists():
            with p.open("xb") as f:
                f.write(data)
        if p.is_symlink() or sha256(p.read_bytes()).hexdigest() != sha:
            raise PermissionError
        items.append(
            {
                "id": sha,
                "title": title,
                "date": f"{['June', 'March', 'April', 'July'][i % 4]} {12 + i}, {2025 - i // 6}",
                "flag": {
                    1: "Uncertain room",
                    4: "Needs a second look",
                    8: "Uncertain room",
                }.get(i),
            }
        )
    return items
