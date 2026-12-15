#!/usr/bin/env python3
"""Testy mutacyjne reguł bezpieczeństwa (pomysł za Strata Files, MIT: scripts/mutate.py; kod napisany od nowa).

Każdy wpis w Tests/mutations.json to jedna celowa zmiana w kodzie, która łamie regułę (np. „nie pytaj o konflikt”),
i testy, które muszą wtedy zawieść. Skrypt dla każdego wpisu:
  1. sprawdza, że wskazane testy przechodzą na niezmienionym kodzie,
  2. wprowadza zmianę, uruchamia te testy i oczekuje porażki („złapana”),
  3. zawsze przywraca plik z kopii w pamięci (także po Ctrl-C), więc działa również przy niezatwierdzonych zmianach.

Użycie (z katalogu repozytorium):
  python3 Tools/mutate/mutate.py            # wszystkie
  python3 Tools/mutate/mutate.py trash      # tylko wpisy, których id albo reguła zawiera „trash”
Nie uruchamiaj równolegle z innym `swift test` na tym samym katalogu kompilacji.
"""
import json, os, re, signal, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCRATCH = "/tmp/oc-spm-mut"   # osobny katalog kompilacji (poza iCloud)
LOCK = os.path.join(SCRATCH, ".mutate.lock")

def run_tests(filter_regex):
    p = subprocess.run(["swift", "test", "--scratch-path", SCRATCH, "--filter", filter_regex],
                       cwd=ROOT, capture_output=True, text=True)
    out = p.stdout + p.stderr
    # Testy wystartowały (także gdy proces testów padł w trakcie — awaria testu po mutacji też jest „złapaniem”).
    ran = re.search(r"Test Case '.*' started|Test \S+ started|Executed [1-9]\d* tests?|Test run with [1-9]\d* tests?", out) is not None
    return p.returncode, ran, out

def main():
    entries = json.load(open(os.path.join(ROOT, "Tests", "mutations.json"), encoding="utf-8"))
    word = sys.argv[1].lower() if len(sys.argv) > 1 else None
    if word:
        entries = [e for e in entries if word in e["id"].lower() or word in e["rule"].lower()]
    if not entries:
        sys.exit("Brak pasujących wpisów.")
    os.makedirs(SCRATCH, exist_ok=True)
    try:
        fd = os.open(LOCK, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
        os.write(fd, str(os.getpid()).encode()); os.close(fd)
    except FileExistsError:
        sys.exit(f"Inny przebieg mutacji trwa (albo został przerwany): usuń {LOCK}, jeśli to nieaktualne.")

    current = {"path": None, "original": None}
    def restore(*_):
        if current["path"]:
            with open(current["path"], "w", encoding="utf-8") as f: f.write(current["original"])
            current["path"] = None
    def on_signal(sig, frame):
        restore(); os.path.exists(LOCK) and os.remove(LOCK); sys.exit(130)
    signal.signal(signal.SIGINT, on_signal); signal.signal(signal.SIGTERM, on_signal)

    caught, problems = [], []
    try:
        for e in entries:
            path = os.path.join(ROOT, e["file"])
            source = open(path, encoding="utf-8").read()
            if source.count(e["find"]) != 1:
                problems.append((e["id"], "tekst „find” nie występuje dokładnie raz — zaktualizuj wpis")); continue
            rc, ran, out = run_tests(e["tests"])
            if rc != 0 or not ran:
                problems.append((e["id"], "testy nie przechodzą (albo nie znaleziono żadnego) na niezmienionym kodzie")); continue
            current["path"], current["original"] = path, source
            with open(path, "w", encoding="utf-8") as f: f.write(source.replace(e["find"], e["replace"]))
            try:
                rc, ran, out = run_tests(e["tests"])
            finally:
                restore()
            if rc == 0:
                problems.append((e["id"], "PRZEŻYŁA — testy nie wykrywają złamania reguły: " + e["rule"]))
            elif not ran:
                problems.append((e["id"], "zmiana nie kompiluje się — popraw „replace”"))
            else:
                caught.append(e["id"])
            print(("✔ złapana  " if e["id"] in caught else "✘ problem  ") + e["id"], flush=True)
    finally:
        restore()
        if os.path.exists(LOCK): os.remove(LOCK)

    print(f"\nZłapane: {len(caught)}/{len(entries)}")
    for ident, msg in problems: print(f"  {ident}: {msg}")
    sys.exit(0 if not problems else 1)

if __name__ == "__main__":
    main()
