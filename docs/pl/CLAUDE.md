# CLAUDE.md — OpenCommander

Lokalny, dwupanelowy menedżer plików na macOS (Swift, SwiftUI + AppKit). **Etapy 1–3 gotowe; etap 4 (SFTP/FTP/FTPS/WebDAV): kod i testy gotowe, interfejs niesprawdzony ręcznie na prawdziwych serwerach** (zob. ROADMAP.md).

## Polecenia
```bash
swift test --scratch-path /tmp/oc-spm     # Core (319 XCTest + 83 Swift Testing) + Remote (109; SFTP/WebDAV/FTP/FTPS na serwerach lokalnych w procesie testowym)
xcodegen generate                          # po zmianie project.yml
xcodebuild -project OpenCommander.xcodeproj -scheme OpenCommander -destination 'platform=macOS' -derivedDataPath /tmp/oc-dd build
```
Repo bywa w folderze iCloud (Documents): artefakty buildu trzymaj poza nim (`--scratch-path`, `-derivedDataPath`), inaczej codesign zgłasza „detritus”.

## Struktura
- `Sources/OpenCommanderCore` — Models, FileSystem, Operations, Persistence, Network (cała logika; bez bibliotek sieciowych)
- `Sources/OpenCommanderRemote` — SFTP (Citadel), WebDAV (URLSession), FTP/FTPS (systemowy libcurl przez `Sources/CCurl`)
- `Tests/OpenCommanderCoreTests` — testy na katalogach tymczasowych (+ `FakeProvider`)
- `Tests/OpenCommanderRemoteTests` — testy na serwerach lokalnych (127.0.0.1) w procesie testowym
- `OpenCommander/` — App, Features/{Browser,Sidebar,Operations}
- `Tools/icon/` — źródła ikony (SVG + skrypt); PNG w `OpenCommander/Assets.xcassets/AppIcon.appiconset`
- `project.yml` → `OpenCommander.xcodeproj`

## Zasady bezpieczeństwa operacji
- Nigdy nie nadpisuj domyślnie; konflikt: pomiń / zachowaj obie / zastąp (zastąp = jawna decyzja, stary element do Kosza).
- Usuwanie w UI = Kosz. Żadnego trwałego kasowania poza usunięciem źródła po *udanej* kopii przy przenoszeniu między woluminami i sprzątaniem własnych plików `.opencommander-tmp-*`.
- Nie usuwaj źródła po nieudanym kopiowaniu. Chroń przed kopiowaniem folderu do siebie/potomka. Nie rozwijaj dowiązań symbolicznych.
- Cofnij (⌘Z) dotyczy tylko zmiany nazwy i przeniesienia na tym Macu w bieżącej sesji i tylko wtedy, gdy to nadal ten sam plik (urządzenie i i-węzeł), stary folder istnieje, a miejsce jest wolne; nigdy nie nadpisuje. Nie obiecuj niczego więcej ani atomowości. Postęp bajtowy tylko tam, gdzie jest naprawdę mierzony (callback `copyfile`); inaczej postęp w elementach. Prędkość i czas do końca to wygładzone szacunki, nie obietnice. Kopiowanie można przerwać w środku pliku — kopia tymczasowa jest wtedy usuwana, źródło nietknięte.
- Testy: wyłącznie katalogi tymczasowe; Kosz tylko przez atrapę `Trashing`. Nie uruchamiaj aplikacji ani testów na prywatnych plikach właściciela.
- Pliki tymczasowe zawsze przez `TempJournal`; sprzątanie wyłącznie plików z prefiksem `.opencommander-tmp-`, a `movedSource` przywracaj, nie kasuj.
- Nie czytaj zawartości plików przy listowaniu; nie licz hashy bez akcji użytkownika. Rozmiary folderów: na żądanie albo na żywo, gdy włączone jest ustawienie **Rozmiary folderów na żywo** (decyzja właściciela, 2026-12-14): w tle, przerywalnie, tylko woluminy lokalne (nigdy serwery ani woluminy sieciowe).

- Wysuwanie tylko jawnym działaniem użytkownika, tylko woluminów z `canEject`; nigdy dysku systemowego ani woluminu z aktywną operacją w kolejce. Testy wysuwania wyłącznie na własnym obrazie dysku (`hdiutil -nobrowse`).
- Zmiana nazwy i końcowe przeniesienie przez `SafeRename` (`renamex_np(RENAME_EXCL)`), nigdy bezpośrednio `FileManager.moveItem`.
- **Każda funkcja zmieniająca pliki** jest wymieniona w `DESTRUCTIVE_ACTIONS.md` razem z testami; inaczej `SourceAuditTests` zawodzi. Nowy test bezpieczeństwa = mutacja w `Tests/mutations.json`; sprawdzenie: `python3 Tools/mutate/mutate.py <słowo>` (nigdy równolegle z innym `swift test`).
- Kod wątku głównego (widoki, `AppState`, `PanelState`) nie czeka na dysk: bez `standardizedFileURL` / `resolvingSymlinksInPath` (zamiast tego `PathSpelling`), `URL(fileURLWithPath:)` zawsze z `isDirectory:`, atrybuty czytane w `Task.detached` (pilnuje `SourceAuditTests`).

## Bezpieczne testowanie aplikacji (WAŻNE)
Właściciel zwykle uruchamia aplikację sam (z Xcode, pod debuggerem). **Nigdy** nie używaj `pkill -x OpenCommander`, `defaults write/delete` na `org.opencommander.OpenCommander` ani wyszukiwania okna po nazwie procesu — dotykasz jego instancji, ustawień i danych (zrzut okna wybrany po nazwie procesu może przechwycić cudzy ekran).
Zamiast tego: zbuduj do osobnego `-derivedDataPath`, zrób **kopię aplikacji ze zmienionym `CFBundleIdentifier`** (np. `org.opencommander.OpenCommander.test`, re-sign `codesign --force --deep --sign -`), ustawiaj ustawienia tylko w tej domenie, uruchamiaj binarkę bezpośrednio, zapamiętaj PID i zabijaj wyłącznie ten PID; okno do zrzutu wybieraj po PID. Dane demo trzymaj w katalogu tymczasowym.

**Autotest interfejsu (szybka lista plików):** build Debug uruchomiony z `OC_UI_SELFTEST=1` (w kopii `.test`, z danymi z `Tools/bench/make-data.py`) wysyła zdarzenia klawiatury i myszy wewnątrz własnego procesu (bez uprawnień Dostępności), wypisuje ✔/✘ dla Tab, strzałek, kliknięć, ⌘-kliku, sortowania, dwukliku, Return, filtra, ukrywania paneli, menu kolumn i menu kontekstowego, po czym kończy działanie (kod 0 = OK). Na chwilę uaktywnia własne okno. Nie trafia do buildu Release. `OC_UI_SELFTEST=features` i `OC_UI_SELFTEST=new` (z `OC_FEATURES_DIR`, `OC_SFTP_PORT`, `OC_SFTP_ROOT`) robią to samo dla pozostałych funkcji na lokalnym testowym serwerze SFTP.

**Teksty:** każdy tekst interfejsu jest w kodzie po polsku i ma angielski odpowiednik w `OpenCommander/en.lproj/Localizable.strings`. Literały SwiftUI tłumaczą się same; zwykły `String` wymaga `tr("…")`. Po zmianie tekstów uruchom `python3 Tools/i18n/check.py` (resztę sprawdza `LocalizationTests`). Widok SwiftUI poza oknem (`NSHostingMenu`) wymaga `.environment(\.locale, AppLanguage.interfaceLocale)`. Nigdy nie tłumacz identyfikatorów, tekstów protokołów ani wartości porównywanych w kodzie.

## Połączenia sieciowe — zasady (etap 4)
Zakaz sieciowy został **zniesiony przez właściciela** dla: SFTP, FTP, FTPS (jawny/niejawny), WebDAV (HTTPS; HTTP tylko jako jawnie wybrany, ostrzegany wariant). Inne protokoły i chmury własnościowe nadal wymagają zmiany zakresu.
- **Sekrety:** hasła/passphrase wyłącznie w Keychain (`SecretStore`) albo w pamięci sesji; nigdy w UserDefaults/JSON/SQLite/bookmarkach, kodzie, logach, testach (poza fikcyjnymi hasłami serwerów testowych), repozytorium ani komunikatach błędów (`Redactor`). Klucz prywatny — tylko ścieżka pliku.
- **Nie łącz się z prawdziwymi serwerami** właściciela ani publicznymi (testy wyłącznie na serwerach w procesie testowym na 127.0.0.1). Nie używaj prawdziwych haseł ani kluczy w testach.
- **Nie implementuj SSH, TLS ani kryptografii** samodzielnie. TLS: zawsze weryfikacja certyfikatu i nazwy hosta; nigdy „akceptuj wszystko” (zaufanie można tylko *zawęzić*, np. `CAINFO` w testach). Zwykłe FTP i HTTP tylko po `allowInsecure`; FTPS nigdy nie spada po cichu do FTP.
- **SSH:** nieznany klucz hosta → pytanie z odciskiem, zapis dopiero po akceptacji; zmieniony klucz → blokada bez pytania.
- **Transfery:** tylko kopiowanie lokalne↔zdalne (bez przenoszenia i bez serwer→serwer); źródło lokalne nigdy nie jest usuwane; wysyłanie przez nazwę tymczasową `.opencommander-tmp-*` i weryfikację rozmiaru; pobieranie przez plik tymczasowy w `TempJournal`; nazwy z serwera niezaufane (path traversal, CR/LF); symlinków zdalnych nie rozwijamy; nie deklaruj atomowości; po utracie połączenia nie ponawiaj automatycznie operacji destrukcyjnych. Wznawianie istnieje tylko jako jawna akcja użytkownika („Wznów przerwane”) dla pojedynczych plików przerwanych zerwaniem połączenia lub przekroczeniem czasu i tylko po weryfikacji (rozmiar i data źródła bez zmian, zgodna zakładka 64 KiB; inaczej pozostałość jest usuwana, a plik idzie od początku) oraz jako *Dokończ pobieranie z serwera* dla folderu zachowanego jako „nazwa (niepełne)”: pobiera tylko brakujące pliki (porównuje nazwę i rozmiar), pliku o innym rozmiarze nie rusza i go zgłasza. Wszystko inne ponawia się od początku. Zadania lokalne i serwerowe idą dwoma torami; te, które dotykają tych samych plików, czekają na siebie (`OperationCenter`). Kopie serwera nigdy nie zmieniają ani nie usuwają starszych kopii. Resztki na serwerze są najpierw wypisywane, a usuwane dopiero po potwierdzeniu. Transfery równoległe otwierają dodatkowe połączenia z tymi samymi danymi i zawsze je zamykają. Pliki otwarte z serwera to kopie robocze; wysłanie z powrotem zawsze wymaga potwierdzenia.
- **UI:** usuwanie zdalne to nie Kosz — osobne potwierdzenie z serwerem, ścieżką i liczbą elementów oraz informacją o nieodwracalności. Nie pokazuj funkcji, której dany serwer nie obsługuje.
- **Testowanie aplikacji z połączeniami:** tylko w kopii z innym `CFBundleIdentifier` (jak niżej); serwer testowy: `OC_SERVE_SECONDS=300 swift test --filter SFTPIntegrationTests/testServeForManualUI` (127.0.0.1:2222). Zrzuty i kliknięcia wyłącznie w oknie własnej kopii (po PID).

## Zakres
Bez commitów/pushy bez zgody. Przy dodawaniu zależności: wersja przypięta, licencja sprawdzona i opisana w README. Bez sandboxa (decyzja w ARCHITECTURE.md); bez wymagania Full Disk Access.
