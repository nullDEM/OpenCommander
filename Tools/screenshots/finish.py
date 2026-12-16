#!/usr/bin/env python3
"""Kadruje okna narzędzi i zmniejsza zrzuty do README. Użycie: finish.py <katalog roboczy> <katalog wynikowy>"""
import os, sys
from PIL import Image

work, out = sys.argv[1], sys.argv[2]
for line in open(os.path.join(work, 'rects.txt')):
    name, *r = line.split(); x, y, w, h = map(int, r)
    img = Image.open(f'{work}/shots/{name}.png')
    if (x, y) == (0, 0):
        img = img.resize((1800, round(img.height * 1800 / img.width)), Image.LANCZOS)
    else:
        k, m = img.width / 1300, 22   # szerokość okna w punktach (UIScreenshots) i margines wokół arkusza
        img = img.crop((int((x - m) * k), int((y - m) * k), int((x + w + m) * k), int((y + h + m) * k))).convert('RGB')
        if img.width > 1400: img = img.resize((1400, round(img.height * 1400 / img.width)), Image.LANCZOS)
    img.save(f'{out}/{name}.png', optimize=True)

# Zbiorczy obraz kolorów akcentu (tylko po przebiegu `OC_SCREEN_SET=themes`).
order = ['blue', 'purple', 'pink', 'red', 'orange', 'yellow', 'green', 'graphite']
files = [f'{work}/shots/g-{n}.png' for n in order]
if all(os.path.exists(f) for f in files):
    cols, w, gap = 2, 700, 12
    tiles = [Image.open(f).convert('RGB') for f in files]
    tiles = [t.resize((w, round(t.height * w / t.width)), Image.LANCZOS) for t in tiles]
    h = max(t.height for t in tiles)
    rows = (len(tiles) + cols - 1) // cols
    sheet = Image.new('RGB', (cols * w + (cols - 1) * gap, rows * h + (rows - 1) * gap), (24, 24, 28))
    for i, t in enumerate(tiles):
        sheet.paste(t, (i % cols * (w + gap), i // cols * (h + gap)))
    sheet.save(f'{out}/themes.png', optimize=True)
