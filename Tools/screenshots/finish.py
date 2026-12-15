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
