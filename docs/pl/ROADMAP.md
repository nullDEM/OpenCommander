# Roadmap

Zakres: pliki lokalne oraz **SFTP, FTP, FTPS i WebDAV** (etap 4). Zakaz sieciowy z wcześniejszych etapów został świadomie zniesiony przez właściciela; chmury własnościowe (Dropbox, iCloud Drive API, S3…) nadal nie są w zakresie.

## Etap 1 — zrobiony (0.1)
Dwa panele, tabela, sortowanie, zaznaczanie, nawigacja, okruszki, ukryte, otwieranie, nowy folder, rename, kopiuj/przenieś/Kosz, konflikty, kolejka, ustawienia. Zob. README.

## Etap 2 — w toku (partie A, B i C zrobione; schowek plików — niezrealizowany)
- [x] karty w panelach (`PanelTabs`; każda karta to `PanelState`)
- [x] ulubione i ostatnie lokalizacje
- [x] Quick Look (spacja)
- [x] menu kontekstowe (w tym „Otwórz za pomocą”, pokaż w Finderze, kopiuj ścieżkę)
- [x] drag-and-drop między panelami i schowek plików (⌘C/⌘V)
- [x] filtr bieżącego folderu
- [x] panel informacji, rozmiar folderu na żądanie
- [x] przestrzenie robocze (`Workspace`)
- [x] wpisywanie ścieżki (⌘L, podpowiedzi), widok ikon (⌘2)
- [x] przeciągalny podział między panelami (własny Layout, bez HSplitView)
- [x] automatyczne odświeżanie folderu (DispatchSource, nie pełny FSEvents)

## Etap 3
- [x] wyszukiwanie rekurencyjne (anulowalne)
- [x] masowa zmiana nazw z podglądem i wykrywaniem kolizji (zamiany/łańcuchy są odrzucane, nie obsługiwane)
- [x] porównywanie folderów, wyszukiwanie duplikatów (hash tylko na żądanie)

## Etap 4 — połączenia sieciowe (kod i testy gotowe; interfejs sprawdzony tylko kompilacją i testami logiki)
- [x] warstwa wspólna: `RemoteLocation` (`ocremote://`), `ConnectionProfile` bez sekretów, `FileProvider`, `NetworkError`, Keychain (`SecretStore`), zaufane hosty SSH
- [x] SFTP (Citadel): hasło i klucz, lista, pobieranie, wysyłanie, mkdir, rename, usuwanie, TOFU kluczy hosta
- [x] WebDAV (URLSession): HTTPS, HTTP z ostrzeżeniem, PROPFIND/GET/PUT/MKCOL/MOVE/DELETE
- [x] FTP i FTPS jawny/niejawny (systemowy libcurl): tryb pasywny, MLSD z zapasowym LIST
- [x] kolejka: wysyłanie/pobieranie katalogów, anulowanie, ręczne „Ponów od początku”, konflikty, zdalne usuwanie z potwierdzeniem
- [x] interfejs: sekcja „Połączenia”, menedżer, formularz per protokół, test połączenia, pytania o hasło i klucz hosta, widok zaufanych serwerów
- [ ] ręczne przejście interfejsu na prawdziwym serwerze (lista w [MANUAL_TESTS.md](MANUAL_TESTS.md))
- [x] wznawianie przerwanych transferów pojedynczych plików na żądanie (weryfikacja rozmiaru, daty i 64 KiB zakładki), równoległe transfery w folderach (1–4), otwieranie plików zdalnych (kopia robocza, wysłanie z powrotem tylko po potwierdzeniu)
- [x] klucze ECDSA oraz PEM / PKCS#8 w SFTP, import `known_hosts`
- [x] porównanie z serwerem, kopie serwera, dokańczanie pobierania folderów, lista pomijanych, limit prędkości, uprawnienia, resztki, import z FileZilli / ssh_config, przeciąganie do Findera, dwa tory operacji
- [ ] obserwator zmian folderów zdalnych; klucze hosta RSA w SFTP (wymaga innej biblioteki SSH)

## Wygląd
- [x] wygląd (automatyczny, jasny, ciemny) i kolory akcentu macOS w menu Motyw oraz Liquid Glass na macOS 26+ (do wyłączenia), paski rozmiaru, krótkie animacje (z poszanowaniem „Ogranicz ruch”), wykres prędkości, postęp w Docku, zajętość woluminów, kolory serwerów
- [x] kolory typów plików, gęstość listy
- [ ] własny kolor akcentu, galeria, ekran startowy

## Później
- (historia operacji, synchronizacja folderów, archiwa, paleta poleceń, mapa zajętości, wstrzymywanie, „Odłóż z powrotem” i tagi — zrobione)
- rozważenie App Sandbox + security-scoped bookmarks (dystrybucja MAS)
- (angielski interfejs, cofanie, sumy kontrolne, zaznaczanie według wzorca, powiadomienia, Usługi i Skróty — zrobione)
