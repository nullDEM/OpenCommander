#!/usr/bin/env python3
"""Dane demonstracyjne do zrzutów ekranu (zmyślone nazwy, obrazy generowane). Wymaga Pillow.
Użycie: make-demo.py <katalog-lokalny> <katalog-serwera>   (oba muszą być puste lub nie istnieć)"""
import math, os, random, sys, time, zipfile
from PIL import Image, ImageDraw, ImageFilter

local, server = sys.argv[1], sys.argv[2]
for d in (local, server):
    os.makedirs(d, exist_ok=True)
    if [f for f in os.listdir(d) if not f.startswith('.')]: sys.exit(f'{d} nie jest pusty')
random.seed(7)
NOW = time.time()

def path(root, rel):
    p = os.path.join(root, rel); os.makedirs(os.path.dirname(p), exist_ok=True); return p
def stamp(p, days): os.utime(p, (NOW - days * 86400,) * 2)
def text(root, rel, s, days=1):
    p = path(root, rel); open(p, 'w').write(s); stamp(p, days)
def blob(root, rel, size, days=1):
    """Plik rzadki: rozmiar bez zajmowania dysku."""
    p = path(root, rel); open(p, 'wb').truncate(int(size)); stamp(p, days)

def landscape(w, h, sky, sun, hills, seed):
    r = random.Random(seed)
    img = Image.new('RGB', (w, h)); d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / h; d.line([(0, y), (w, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(*sky)))
    glow = Image.new('RGB', (w, h)); sx, sy, sr = int(w * sun[0]), int(h * sun[1]), int(h * .07)
    ImageDraw.Draw(glow).ellipse([sx - sr * 3, sy - sr * 3, sx + sr * 3, sy + sr * 3], fill=(90, 70, 40))
    from PIL import ImageChops
    img = ImageChops.add(img, glow.filter(ImageFilter.GaussianBlur(h // 10)))
    d = ImageDraw.Draw(img); d.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=sun[2])
    for i, c in enumerate(hills):
        base = h * (.5 + .14 * i); ph = [r.uniform(0, 6.28) for _ in range(4)]
        pts = [(x, base + h * (.07 * math.sin(x / w * 5 + ph[0]) + .035 * math.sin(x / w * 13 + ph[1]) + .012 * math.sin(x / w * 41 + ph[2]))) for x in range(0, w + 8, 8)]
        d.polygon(pts + [(w, h), (0, h)], fill=c)
    return img

SCENES = {
 'świt w górach.jpg':   (((250,170,130),(255,225,190)), (.7,.36,(255,245,215)), [(196,132,140),(140,92,120),(86,62,98),(44,38,68)]),
 'jezioro.jpg':         (((90,160,215),(205,232,245)), (.25,.22,(255,252,235)), [(120,160,175),(70,125,135),(40,95,105),(22,62,74)]),
 'jesienny las.jpg':    (((240,205,150),(252,235,205)), (.5,.28,(255,250,230)), [(214,150,84),(184,104,52),(140,70,38),(86,44,30)]),
 'noc polarna.jpg':     (((14,22,58),(52,96,130)), (.8,.2,(235,240,250)), [(40,78,108),(26,54,84),(16,34,60),(8,18,36)]),
 'wydmy.jpg':           (((120,190,220),(245,235,215)), (.35,.25,(255,250,225)), [(232,196,140),(214,168,108),(186,134,78),(146,98,56)]),
 'zielone wzgórza.jpg': (((130,195,235),(225,242,250)), (.6,.2,(255,253,235)), [(150,196,130),(106,166,92),(70,132,66),(40,94,48)]),
 'zachód nad morzem.jpg':(((88,60,120),(250,150,100)), (.45,.44,(255,225,170)), [(150,84,112),(98,58,98),(60,42,82),(34,28,60)]),
}
for i, (name, (sky, sun, hills)) in enumerate(SCENES.items()):
    p = path(local, 'Zdjęcia/' + name); landscape(1800, 1200, sky, sun, hills, i).save(p, quality=90); stamp(p, 3 + i * 4)

CODE = '''import Foundation

/// Liczy średnią kroczącą dla pomiarów z czujnika.
struct RollingAverage {
    private var samples: [Double] = []
    let window: Int

    init(window: Int = 12) {
        self.window = max(1, window)
    }

    mutating func add(_ value: Double) -> Double {
        samples.append(value)
        if samples.count > window { samples.removeFirst() }
        return samples.reduce(0, +) / Double(samples.count)
    }
}

// Przykład użycia
var average = RollingAverage(window: 3)
for reading in [21.4, 21.9, 22.6, 22.1] {
    let mean = average.add(reading)
    print("odczyt: \\(reading) °C, średnia: \\(mean)")
}
'''
README = '''# Stacja pogodowa

Mały projekt: **czujnik**, *serwer* i strona z wykresami.

## Uruchomienie
- `make build`
- `make run`

> Dane są zapisywane co 5 minut.
'''
for n, s, d in [('Projekty/stacja-pogodowa/RollingAverage.swift', CODE, .2), ('Projekty/stacja-pogodowa/README.md', README, .4),
                ('Projekty/stacja-pogodowa/serwer.py', 'print("ok")\n', 2), ('Projekty/stacja-pogodowa/style.css', 'body { margin: 0 }\n', 5)]: text(local, n, s, d)
blob(local, 'Projekty/stacja-pogodowa/pomiary.csv', 38.2e6, .1)
blob(local, 'Projekty/stacja-pogodowa/build/aplikacja.bin', 212e6, .3)
blob(local, 'Projekty/strona-www/wideo-tlo.mp4', 184e6, 9)
text(local, 'Projekty/strona-www/index.html', '<h1>Cześć</h1>\n', 9)
blob(local, 'Filmy/wakacje 2026.mov', 4.8e9, 40); blob(local, 'Filmy/urodziny Oli.mov', 2.1e9, 90); blob(local, 'Filmy/koncert.mp4', 1.4e9, 12)
blob(local, 'Muzyka/playlista.flac', 420e6, 30); blob(local, 'Muzyka/podcast.mp3', 96e6, 3)
blob(local, 'Dokumenty/umowa najmu.pdf', 2.4e6, 60); blob(local, 'Dokumenty/faktury 2026.zip', 64e6, 14)
blob(local, 'Archiwum 2025.tar.gz', 1.9e9, 200); blob(local, 'instalator.dmg', 760e6, 20)
blob(local, 'Budżet 2026.xlsx', 86e3, 2); blob(local, 'Prezentacja kwartalna.key', 148e6, 6)
text(local, 'lista zakupów.txt', 'chleb\nmasło\nkawa\n', .1)
text(local, 'Notatki ze spotkania.md', '# Spotkanie\n- termin: piątek\n- budżet: 12 000 zł\n- osoba: Ola\n', .3)
with zipfile.ZipFile(path(local, 'szablony.zip'), 'w') as z:
    for n, k in [('szablony/list.docx', 41), ('szablony/faktura.xlsx', 28), ('szablony/logo/logo.svg', 6), ('szablony/logo/logo-male.png', 12), ('czytaj.txt', 1)]: z.writestr(n, 'x' * k * 1000)
text(local, 'Dokumenty/Notatki ze spotkania.md', '# Spotkanie\n- termin: piątek\n- budżet: 12 000 zł\n- osoba: Ola\n', .3)
text(local, 'Dokumenty/lista zakupów.txt', 'chleb\nmasło\nkawa\n', .1); blob(local, 'Dokumenty/Budżet 2026.xlsx', 86e3, 2)
blob(local, 'Dokumenty/plan remontu.pdf', 3.1e6, 7); blob(local, 'Kopia zapasowa/umowa najmu.pdf', 2.4e6, 60)
# Druga wersja do porównania i konfliktu
text(local, 'Kopia zapasowa/Notatki ze spotkania.md', '# Spotkanie\n- termin: czwartek\n- budżet: 10 000 zł\n', 4)
text(local, 'Kopia zapasowa/lista zakupów.txt', 'chleb\nmasło\n', 4); blob(local, 'Kopia zapasowa/Budżet 2026.xlsx', 81e3, 12)
blob(local, 'Kopia zapasowa/stary plan.pdf', 1.2e6, 120)
for d, days in [('Zdjęcia', 3), ('Projekty/stacja-pogodowa/build', .3), ('Projekty/stacja-pogodowa', .1), ('Projekty/strona-www', 9), ('Projekty', .1), ('Filmy', 12), ('Muzyka', 3), ('Dokumenty', 14), ('Kopia zapasowa', 4)]: stamp(os.path.join(local, d), days)

blob(server, 'kopie/baza-2026-12-14.sql.gz', 640e6, 1); blob(server, 'kopie/baza-2026-12-07.sql.gz', 622e6, 8)
blob(server, 'www/index.html', 8.2e3, 2); blob(server, 'www/style.css', 21e3, 2); blob(server, 'logi/access.log', 48e6, .1)
blob(server, 'nagranie z konferencji.mp4', 6.2e9, 5); blob(server, 'galeria.zip', 1.7e9, 11); blob(server, 'raport roczny.pdf', 18e6, 21)
text(server, 'konfiguracja.yml', 'port: 8080\nlog: info\n', 2)
for d, days in [('kopie', 1), ('www', 2), ('logi', .1)]: stamp(os.path.join(server, d), days)
