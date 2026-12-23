#!/usr/bin/env python3
"""Sprawdza angielskie tłumaczenia: kompilator wypisuje wszystkie teksty interfejsu (SWIFT_EMIT_LOC_STRINGS), a skrypt
porównuje je z OpenCommander/en.lproj/Localizable.strings. Kluczem jest polski tekst z kodu.

Użycie (z katalogu repozytorium):
  python3 Tools/i18n/check.py          # brakujące i nieużywane klucze; kod wyjścia 1, gdy czegoś brakuje
"""
import glob, json, os, plistlib, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DD = "/tmp/oc-dd-i18n"   # osobny katalog kompilacji (poza iCloud)
STRINGS = os.path.join(ROOT, "OpenCommander", "en.lproj", "Localizable.strings")
# Teksty, których kompilator nie widzi jako kluczy (surowe wartości wyliczeń).
MANUAL = {"Wszystkie", "Tylko lewy", "Tylko prawy", "Różnią się"}

def main():
    p = subprocess.run(["xcodebuild", "-project", "OpenCommander.xcodeproj", "-scheme", "OpenCommander", "-destination", "platform=macOS",
                        "-derivedDataPath", DD, "SWIFT_EMIT_LOC_STRINGS=YES", "build"], cwd=ROOT, capture_output=True, text=True)
    if p.returncode: sys.exit("Kompilacja nie powiodła się:\n" + "\n".join(l for l in p.stdout.splitlines() if "error:" in l))
    keys = set(MANUAL)
    for f in glob.glob(DD + "/Build/Intermediates.noindex/OpenCommander*/**/*.stringsdata", recursive=True):
        data = json.load(open(f, encoding="utf-8"))
        name = os.path.basename(data["source"])
        if "SelfTest" in name or "UIScreenshots" in name or not os.path.exists(data["source"]): continue
        for table in data["tables"].values(): keys |= {e["key"] for e in table}
    # Same znaki i liczby nie wymagają tłumaczenia.
    keys = {k for k in keys if re.search("[A-Za-zĄ-ż]", re.sub(r"%(\d+\$)?(lld|@|d)", "", k))}
    have = plistlib.loads(subprocess.run(["plutil", "-convert", "xml1", "-o", "-", STRINGS], capture_output=True, check=True).stdout)
    missing, unused = sorted(keys - set(have)), sorted(set(have) - keys)
    for k in missing: print("BRAK:      ", repr(k))
    for k in unused: print("NIEUŻYWANY:", repr(k))
    print(f"Tekstów: {len(keys)}, bez tłumaczenia: {len(missing)}, nieużywanych: {len(unused)}")
    sys.exit(1 if missing else 0)

main()
