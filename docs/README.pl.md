# OpenCommander

> 🇬🇧 English version: [README.md](../README.md)

**Natywny, dwupanelowy menedżer plików na macOS** (SwiftUI + AppKit), open source — pliki lokalne oraz serwery **SFTP, FTP, FTPS i WebDAV** w tych samych panelach.
*(EN: a native dual-pane file manager for macOS with local files plus SFTP, FTP, FTPS and WebDAV. UI languages: Polish and English.)*

<p align="center">
  <img src="screenshots/dark.png" alt="OpenCommander, motyw grafitowy: po lewej folder lokalny, po prawej serwer SFTP, trwa pobieranie z wykresem prędkości" width="900"><br>
  <sub>Folder lokalny obok serwera SFTP, w trakcie pobierania (motyw grafitowy).</sub><br><br>
  <img src="screenshots/light.png" alt="OpenCommander, jasny motyw, dwa foldery lokalne z paskami rozmiaru" width="900"><br>
  <sub>Rozmiary folderów na żywo i paski rozmiaru (motyw jasny).</sub>
</p>

> **Zakres:** pliki lokalne oraz — na jawne żądanie użytkownika — serwery SFTP, FTP, FTPS i WebDAV (zob. [Połączenia sieciowe](#połączenia-sieciowe)). Aplikacja niczego nie wysyła „do domu” i nie zbiera żadnych danych; łączy się wyłącznie z serwerami, które sam dodasz.

## Status
Wczesna wersja **0.3**. Logika plikowa jest pokryta testami automatycznymi (SwiftPM, wyłącznie na katalogach tymczasowych), ale **interfejs jest sprawdzany ręcznie** — lista rzeczy do przeklikania jest w [MANUAL_TESTS.md](pl/MANUAL_TESTS.md). Spodziewaj się błędów; zgłaszaj je przez Issues. Interfejs jest po polsku i po angielsku (Widok → Język albo język systemu).

Aplikacja **nie jest notaryzowana** ani podpisana certyfikatem dewelopera — zbuduj ją ze źródeł (poniżej). Działa bez sandboxa i bez Full Disk Access (uzasadnienie: [ARCHITECTURE.md](pl/ARCHITECTURE.md)).

Niektóre pliki są chronione przez macOS (np. odebrane w Wiadomościach lub przez AirDrop) i aplikacja bez Pełnego dostępu do dysku nie może ich przenieść do Kosza. Wtedy OpenCommander prosi o to Finder (zgoda na Automatyzację, tylko woluminy lokalne); możesz też sam nadać Pełny dostęp do dysku.

## Co nowego (grudzień 2026)
- **Więcej dla serwerów:** porównanie folderu z serwerem i wysłanie samych zmian, kopia serwera jednym kliknięciem, dokańczanie przerwanego pobierania folderu, lista pomijanych, limit prędkości, uprawnienia (chmod), sprzątanie resztek, import z FileZilli i `~/.ssh/config`, przeciąganie plików z serwera do Findera.
- **Na co dzień:** cofanie zmiany nazwy i przeniesienia (⌘Z), zaznaczanie według wzorca, sumy SHA-256, powiadomienia, kolory typów plików, gęstość listy, usługa w Finderze, akcje w Skrótach i angielski interfejs (Widok → Język).
- **Serwery:** otwieranie i edycja plików prosto z serwera z odesłaniem po potwierdzeniu, równoległe transfery, wznawianie przerwanych plików, klucze ECDSA, import zaufania z `known_hosts`.
- **Oglądanie plików:** widok ikon z miniaturami, panel podglądu na żywo (F3), rozmiary folderów na żywo, mapa zajętości.
- **Praca z plikami:** archiwa, synchronizacja folderów, podgląd konfliktu z różnicami w tekście, wstrzymywanie kopiowania, „Odłóż z powrotem” z Kosza, tagi Findera, historia operacji.
- **Poruszanie się:** wpisywanie ścieżki z podpowiedziami (⌘L), paleta poleceń (⌘K), szukanie w treści i po metadanych, klawisze F2–F8, Terminal w folderze.
- **Wygląd:** motywy zgodne z ustawieniami wyglądu macOS (jasny/ciemny i kolor akcentu) oraz **Liquid Glass** (macOS 26 i nowszy), paski rozmiaru, krótkie animacje, wykres prędkości, postęp w Docku, zajętość dysków, kolory serwerów.

## Zrzuty ekranu
<table>
  <tr>
    <td width="50%" valign="top"><img src="screenshots/icons-preview.png" alt="Widok ikon z miniaturami zdjęć i panelem podglądu"><br><sub><b>Widok ikon i podgląd na żywo</b> (⌘2, F3), fioletowy akcent</sub></td>
    <td width="50%" valign="top"><img src="screenshots/code-preview.png" alt="Plik Swift z kolorowaniem składni w panelu podglądu"><br><sub><b>Podgląd kodu</b> z kolorowaniem składni, na liście paski rozmiaru</sub></td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="screenshots/disk-usage.png" alt="Mapa zajętości z listą największych plików"><br><sub><b>Mapa zajętości</b> (⌥⌘U) z listą największych plików</sub></td>
    <td width="50%" valign="top"><img src="screenshots/compare-sync.png" alt="Porównanie folderów z planem synchronizacji"><br><sub><b>Porównanie i synchronizacja</b> (⇧⌘K) z planem, zanim cokolwiek się zmieni</sub></td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="screenshots/conflict.png" alt="Okno konfliktu z obiema wersjami obok siebie"><br><sub><b>Konflikty</b>: obie wersje obok siebie, różnice w tekście, domyślnie nic nie jest nadpisywane</sub></td>
    <td width="50%" valign="top"><img src="screenshots/archive.png" alt="Zawartość archiwum ZIP"><br><sub><b>Archiwa</b> otwierają się jak foldery</sub></td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="screenshots/palette.png" alt="Paleta poleceń ze skrótami"><br><sub><b>Paleta poleceń</b> (⌘K): polecenia i foldery</sub></td>
    <td width="50%" valign="top"><img src="screenshots/connection.png" alt="Formularz połączenia z wyborem koloru"><br><sub><b>Połączenia</b> z własnym kolorem każdego serwera</sub></td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="screenshots/theme-pink.png" alt="Różowy akcent, ciemny wygląd, podczas pobierania"><br><sub>Ciemny wygląd z <b>różowym</b> akcentem</sub></td>
    <td width="50%" valign="top"><img src="screenshots/theme-green.png" alt="Zielony akcent, jasny wygląd, podczas pobierania"><br><sub>Jasny wygląd z <b>zielonym</b> akcentem</sub></td>
  </tr>
</table>

## Motywy i Liquid Glass
Motyw to to, co znasz z **Ustawień systemowych → Wygląd**, z własnym menu (**Motyw**, w pasku menu i na pasku narzędzi):
- **Wygląd:** *Automatycznie* (idzie za macOS, także przełączenie na noc), *Jasny* albo *Ciemny*.
- **Kolor akcentu:** te same, co w macOS: niebieski, fioletowy, różowy, czerwony, pomarańczowy, żółty, zielony i grafitowy, albo „jak w ustawieniach systemu”.

Cała reszta (okna, pasek boczny, pasek narzędzi, karty, arkusze, menu) używa kolorów systemowych, więc aplikacja wygląda jak każda natywna.

<p align="center">
  <img src="screenshots/themes.png" alt="Osiem kolorów akcentu na przemian w jasnym i ciemnym wyglądzie" width="900">
</p>

Na **macOS 26 i nowszym** interfejs używa **Liquid Glass** (Motyw → Szkło (Liquid Glass), domyślnie włączone): pasek boczny i pasek narzędzi są szklane, każdy panel ma pływający, szklany nagłówek z kartami, nawigacją i ścieżką, a pasek stanu i klawisze funkcyjne też są ze szkła. Lista plików leży na pełnokryjącej karcie, więc tekst zachowuje pełny kontrast. Aktywny panel ma obwódkę w kolorze akcentu i podbarwiony nagłówek. Przy włączonym „Zmniejsz przezroczystość” macOS sam robi ze szkła powierzchnię nieprzezroczystą. Na macOS 14.4–25 albo po wyłączeniu szkła wygląd jest ten sam, tylko z jednolitymi paskami.

<sub>Pliki i serwery są zmyślone; obrazy tworzy [Tools/screenshots](../Tools/screenshots/run.sh) z osobnej, testowej kopii aplikacji.</sub>

## Funkcje
**Przeglądanie**
- Dwa niezależne panele; **karty** w każdym (⌘T, do 10 na panel) i **przestrzenie robocze** (zapis/przywracanie kart obu paneli).
- Tabela z wielokrotnym zaznaczaniem i sortowaniem, okruszki ścieżki, historia, przeciągany separator paneli, konfigurowalne kolumny.
- Pasek boczny: ulubione, miejsca, woluminy (z przyciskiem **wysuń** dla USB/kart/obrazów dysków — dysk systemowy nigdy), ostatnie lokalizacje.
- **Szukanie (⌘F)** po nazwie w folderze i podfolderach (bez rozróżniania wielkości liter i polskich znaków; `tag:nazwa` filtruje po tagu Findera), Quick Look na Spacji, panel informacji (⌘I) z podglądem zdjęć i dokumentów oraz wymiarami obrazu.
- **Wpisywanie ścieżki** (⌘L albo dwuklik w ścieżkę) z podpowiedziami folderów (`~/…`, ścieżka względna, nazwa ulubionego) i **paleta poleceń** (⌘K) z wyszukiwaniem rozmytym poleceń i folderów.
- **Rozmiary folderów na żywo** w panelach lokalnych (menu Widok, domyślnie włączone; liczone w tle, przerywalne, nigdy na serwerach i woluminach sieciowych) oraz **mapa zajętości** (treemap) z listą największych plików (⌥⌘U).
- **Tagi Findera**: kolorowe kropki na liście, menu Tagi, filtr `tag:`.
- **Widok listy i ikon** (⌘1 / ⌘2, osobno dla każdego panelu): siatka miniatur Quick Look (zdjęcia, PDF, wideo) z rozmiarami i tagami.
- **Panel podglądu na żywo** (F3): tekst i kod z kolorowaniem składni, Markdown, zdjęcia, PDF i wszystko, co pokazuje Quick Look.
- **Szukanie w treści i po metadanych**: w pasku filtra szukanie w treści plików przez indeks Spotlight (aplikacja sama nie czyta plików) oraz szybkie filtry rodzaju, daty modyfikacji i rozmiaru.
- **Historia operacji** (⌘Y): co, skąd, dokąd i z jakim wynikiem — tylko zapis (cofanie to ⌘Z).
- **Zaznaczanie** według wzorca (⇧⌘A, `*.jpg, *.png`), odwracanie (⇧⌘I) i wszystkie pliki z tym samym rozszerzeniem.
- **Poza aplikacją**: „Otwórz w OpenCommanderze” w menu Usługi Findera, akcje w Skrótach (otwórz folder, wykonaj kopię serwera), powiadomienia o długich operacjach, błędach i pytaniach, gdy aplikacja jest w tle.
- **Terminal i ścieżki**: ⌥⌘T otwiera Terminal (albo iTerm, Ghostty, Warp…) w folderze; „Kopiuj ścieżkę jako” (w cudzysłowie, z `~`, `file://`, sama nazwa, folder nadrzędny).
- **Wygląd**: wygląd (automatyczny, jasny, ciemny) i kolory akcentu z ustawień macOS (menu Motyw), Liquid Glass na macOS 26+, paski w kolumnie Rozmiar, opcjonalne kolory typów plików i trzy gęstości listy, krótkie animacje (wyłączone przy „Ogranicz ruch”), wykres prędkości kopiowania i postęp na ikonie w Docku, zajętość dysków w pasku bocznym, własny kolor każdego serwera.
- **Klawisze funkcyjne** jak w Total Commanderze: F2 nazwa, F3 podgląd, F4 edycja, F5 kopiuj, F6 przenieś, F7 nowy folder, F8 Kosz — z opcjonalnym paskiem klawiszy.
- Automatyczne odświeżanie po zmianach w otwartym folderze.

**Operacje na plikach**
- Kopiowanie, przenoszenie, zmiana nazwy, nowy folder, Kosz; **schowek plików** (⌘C / ⌘V, także do i z Findera) oraz **przeciąganie** między panelami i z Findera.
- Kolejka operacji z paskiem postępu na żywo (bajty, prędkość, szacowany czas do końca), **wstrzymywanie i wznawianie** kopiowania lokalnego, anulowanie także w środku dużego pliku.
- Dialog konfliktów: pomiń / zachowaj obie / zastąp (zastąpiony element trafia do Kosza), z podglądem obu wersji obok siebie i różnicami linii dla plików tekstowych.
- **Kosz** w pasku bocznym z **„Odłóż z powrotem”** dla elementów wyrzuconych z OpenCommandera.
- **Archiwa**: dwuklik w ZIP / TAR / 7z / RAR… otwiera zawartość jak folder; rozpakowanie i pakowanie do ZIP systemowymi `bsdtar` / `ditto` / `zip` (bez nadpisywania; wpisy nie wyjdą poza cel).

- **Cofnij** (⌘Z): zmiana nazwy lub przeniesienie na tym Macu (ostatnie 20, bieżąca sesja), o ile nic się tam od tego czasu nie zmieniło; nigdy nie nadpisuje.

**Narzędzia**
- **Uprawnienia** (chmod) plików lokalnych oraz na serwerach SFTP i FTP, także całych folderów; **sumy SHA-256** i sprawdzanie z plikiem `.sha256`.
- **Zbiorcza zmiana nazw** (⇧⌘R) z podglądem „przed → po” i blokadą kolizji.
- **Porównanie i synchronizacja folderów** (⇧⌘K) po nazwie, rozmiarze i dacie, z kopiowaniem różnic i synchronizacją (jednokierunkowo, w obie strony, lustro) z podglądem planu — zastępowane i usuwane w trybie lustra elementy trafiają do Kosza, niejednoznaczne konflikty są pomijane.
- **Wyszukiwanie duplikatów** po zawartości (SHA-256) — uruchamiane wyłącznie na żądanie; usuwanie tylko do Kosza i zawsze z zachowaniem jednej kopii.

Pełna lista skrótów: menu **Pomoc → Skróty klawiszowe** (⇧⌘/) oraz tabela poniżej.

## Połączenia sieciowe
Sekcja **Połączenia** w pasku bocznym (⌥⌘K — menedżer połączeń). Każdy panel niezależnie pokazuje folder lokalny albo lokalizację na serwerze; kopiowanie między nimi (F5, przeciąganie, ⌘V) to wysyłanie lub pobieranie przez zwykłą kolejkę operacji.

**Jak dodać połączenie:** pasek boczny → **＋** przy „Połączenia” (albo menu *Połączenia → Nowe połączenie…*) → wybierz protokół, wypełnij pola, **Testuj połączenie**, **Zapisz**. Kliknięcie połączenia w pasku bocznym łączy i otwiera katalog początkowy w aktywnym panelu.

| | SFTP | FTP | FTPS (jawny/niejawny) | WebDAV |
|---|---|---|---|---|
| Szyfrowanie | SSH | **brak** (wymaga jawnej zgody w profilu) | TLS 1.2+, weryfikacja certyfikatu i nazwy hosta | HTTPS (HTTP tylko po jawnej zgodzie, z ostrzeżeniem) |
| Logowanie | hasło, klucz (Ed25519 / RSA / ECDSA, także z hasłem do klucza — zob. ograniczenia) | hasło, anonimowo | hasło, anonimowo | hasło (Basic/Digest), anonimowo |
| Lista, pobieranie, wysyłanie | ✅ | ✅ (MLSD; zapasowo LIST — heurystyka) | ✅ | ✅ |
| Nowy folder, zmiana nazwy, usuwanie | ✅ | ✅ | ✅ | ✅ |
| Uprawnienia (chmod) | ✅ | gdy serwer obsługuje `SITE CHMOD` | gdy serwer obsługuje `SITE CHMOD` | ❌ |
| Wznawianie przerwanych transferów (na żądanie, z weryfikacją) | pobieranie i wysyłanie | pobieranie i wysyłanie | pobieranie i wysyłanie | tylko pobieranie (serwer musi obsługiwać Range) |
| Równoległe transfery w folderze | osobne połączenia | osobne połączenia | osobne połączenia | wspólne połączenie |
| Przenoszenie lokalne ↔ zdalne | ❌ (tylko kopia) | ❌ | ❌ | ❌ |
| Kopiowanie serwer → serwer | ❌ | ❌ | ❌ | ❌ |
| Weryfikacja serwera | odcisk klucza (pytanie przy pierwszym połączeniu, blokada przy zmianie) | — | certyfikat TLS | certyfikat TLS |

Co to oznacza w praktyce:
- **Usuwanie na serwerze nie jest Koszem.** Aplikacja pyta osobno i pokazuje serwer, folder i liczbę elementów; może być nieodwracalne.
- **Nic nie jest nadpisywane domyślnie.** Konflikt: pomiń / zachowaj obie / zastąp (zastąp na serwerze nadpisuje plik bez Kosza — dialog to mówi). Zastąpienie *folderu* na serwerze jest zablokowane.
- Wysyłanie idzie przez nazwę tymczasową `.opencommander-tmp-…` i zmianę nazwy po sprawdzeniu rozmiaru; przerwany lub anulowany transfer nie zostawia pliku, który wyglądałby na kompletny. **Ponów** (przy nieudanej operacji) zaczyna dany element od początku — niczego nie ponawiamy automatycznie.
- **Wznów przerwane** pojawia się tylko po zerwaniu połączenia lub przekroczeniu czasu przy pojedynczym pliku. Transfer jest kontynuowany, gdy źródło ma ten sam rozmiar i datę, a ostatnie do 64 KiB części zgadza się ze źródłem; inaczej część jest usuwana i plik idzie od początku. To nie jest pełna suma kontrolna.
- **Dokańczanie pobierania folderu:** gdy pobieranie folderu się nie uda, to, co dotarło, zostaje w „nazwa (niepełne)”. Prawy klik → *Dokończ pobieranie z serwera* pobiera tylko brakujące pliki (porównywane są nazwa i rozmiar, nie treść). Pliku o innym rozmiarze nie rusza, tylko go zgłasza.
- **Porównanie z serwerem** (⇧⌘K, gdy jeden panel pokazuje serwer) wysyła albo pobiera tylko nowe i zmienione pliki. Porównuje rozmiar i datę, nie treść, i nigdy niczego na serwerze nie usuwa.
- **Kopie serwera** (*Połączenia → Kopie serwera…*): każda trafia do nowego folderu z datą, a pliki bez zmian są brane z poprzedniej, więc pobierane są tylko zmiany. Starych kopii aplikacja nie usuwa.
- **Lista pomijanych i limit prędkości** (*Połączenia → Ustawienia transferów…*): wzorce, np. `node_modules` albo `*.log` (domyślnie wyłączone), i jeden limit wspólny dla wszystkich serwerów.
- **Dwa tory:** długi transfer z serwera nie blokuje kopiowania na Macu, chyba że oba dotyczą tych samych plików.
- Pobrane pliki zachowują datę modyfikacji z serwera, gdy serwer podaje wiarygodną.
- **Równoległe transfery:** pliki z folderu idą po 1–4 naraz (*Połączenia → Równoległe transfery*, domyślnie 3).
- **Otwieranie plików z serwera** (dwuklik, F4) pobiera kopię roboczą. Zmieniona kopia czeka na **Wyślij na serwer…**, które zawsze pyta i ostrzega, gdy plik na serwerze zmienił się od pobrania.
- Źródło lokalne nie jest usuwane po wysłaniu. Dowiązania symboliczne na serwerze nie są rozwijane ani kopiowane.
- Nazwy plików z serwera są niezaufane: nazwy ze `/`, `..` albo znakami sterującymi są odrzucane (ochrona przed path traversal i wstrzykiwaniem poleceń FTP).

### Sekrety i zaufanie
- **Hasła i hasła do kluczy trafiają wyłącznie do Keychain** (rodzaj „generic password”, `ThisDeviceOnly`, bez synchronizacji iCloud). Profil połączeń (UserDefaults, JSON) zawiera tylko konfigurację i anonimowy identyfikator sekretu — nigdy hasło, passphrase ani zawartość klucza (dla klucza prywatnego zapisujemy tylko ścieżkę do pliku).
- Odznacz „Zapamiętaj hasło w Keychain”, a hasło będzie żyło tylko w pamięci do rozłączenia lub zamknięcia aplikacji.
- Usuwając profil, wybierasz, czy usunąć też jego sekrety z Keychain; sekret używany przez inny profil nigdy nie jest usuwany.
- Błędy i komunikaty przechodzą przez maskowanie (hasła, tokeny, nagłówki Authorization/Cookie, adresy z danymi logowania, bloki kluczy PEM). Aplikacja niczego nie loguje na dysk.
- **SFTP:** przy pierwszym połączeniu widzisz host, port, typ klucza i odcisk SHA256; zaufanie jest zapisywane dopiero po Twojej zgodzie. **Zmieniony klucz blokuje połączenie bez pytania.** Lista zaufanych serwerów (podgląd/usuwanie): *Połączenia → Zaufane serwery SSH*. To własny plik aplikacji. *Połączenia → Importuj zaufanie z known_hosts…* wczytuje wybrane klucze (pliku nie zmienia); wiersze zahaszowane, wzorce, `@cert-authority` i `@revoked` są pomijane, a inny, już zaufany klucz nie jest zastępowany.
- **FTPS:** brak „akceptuj wszystko” — niezaufany lub niepasujący certyfikat kończy połączenie, a serwer bez TLS nigdy nie powoduje cichego przejścia na zwykłe FTP (hasło nie jest wtedy wysyłane). **WebDAV:** bez przekierowań na inny host, bez obniżania HTTPS→HTTP, poświadczenia tylko do hosta z adresu bazowego.

### Ograniczenia połączeń
- W środku pliku wznawiane są tylko transfery pojedynczych plików; WebDAV nie wznawia wysyłania. SFTP przesyła dane sekwencyjnie po 32 KiB, więc przy dużym opóźnieniu jest wolniejszy niż klient OpenSSH.
- SFTP: klucze Ed25519 i RSA w formacie OpenSSH (także zaszyfrowane), ECDSA P-256/384/521 w formacie OpenSSH (tylko niezaszyfrowane), PEM / PKCS#8 i PKCS#8 szyfrowany 3DES; zaszyfrowany ECDSA w OpenSSH i PKCS#8 z AES są odrzucane z podpowiedzią. Biblioteka Citadel korzysta z forka `swift-nio-ssh` (zob. [ARCHITECTURE.md](pl/ARCHITECTURE.md)).
- FTP: bez MLSD czasy z `LIST` są przybliżone (brak roku w starszych wpisach), a nietypowe formaty list są pomijane i liczone, nie zgadywane. Jedno połączenie, operacje szeregowo. Kodowanie nazw: UTF-8.
- Serwery FTP bez MLSD nie podają wiarygodnych dat: kopia serwera pobiera wtedy wszystko, a porównanie patrzy na rozmiar.
- WebDAV: bez blokad (LOCK), PROPPATCH i uprawnień; zmieniony limit prędkości działa przy wysyłaniu od następnego pliku; przy Digest treść PUT może zostać wysłana dwukrotnie (po wyzwaniu serwera).
- Pliki zdalne nie mają Quick Look, „Pokaż w Finderze” ani ulubionych; zbiorcza zmiana nazw i duplikaty działają tylko lokalnie. Dwóch serwerów nie można porównać ze sobą.
- Zdalny listing odświeża się ręcznie (⌘R) i po własnych operacjach — nie ma obserwatora zmian na serwerze.
- macOS może zapytać o dostęp do sieci lokalnej przy łączeniu z urządzeniami w LAN.
- Jeśli serwer zerwie połączenie, następna akcja łączy ponownie (z pytaniem o hasło, gdy nie jest zapisane); przerwane operacje trzeba ponowić lub wznowić ręcznie.

### Testy z serwerami (bezpiecznie)
Testy automatyczne łączą się **wyłącznie z serwerami uruchamianymi w procesie testowym na 127.0.0.1** (katalogi tymczasowe, certyfikaty generowane na czas testu) — nigdy z serwerami publicznymi ani Twoimi. `swift test` pokrywa: SFTP (hasło, nieznany/zmieniony klucz hosta, zerwanie, anulowanie, Unicode), WebDAV (odpowiedzi 207, przestrzenie nazw, prefiks ścieżki, przekierowania, uwierzytelnianie, nieprawidłowy certyfikat), FTP (MLSD/LIST, tryb pasywny, zerwanie) i FTPS jawny/niejawny (weryfikacja certyfikatu i hosta, brak obniżania). Testy FTPS jawnego używają `python3` i `openssl` z systemu (pomijane, gdy ich brak).
Do ręcznego sprawdzenia interfejsu możesz uruchomić lokalny serwer SFTP testowy: `OC_SERVE_SECONDS=300 swift test --filter SFTPIntegrationTests/testServeForManualUI` (nasłuch `127.0.0.1:2222`, użytkownik `ola`, hasło z `TestSFTPServer`), a w aplikacji — **kopii z innym identyfikatorem pakietu** (zob. [CLAUDE.md](pl/CLAUDE.md)) — dodać profil SFTP na ten adres.

### Biblioteki i licencje
| Komponent | Do czego | Licencja |
|---|---|---|
| [Citadel](https://github.com/orlandos-nl/Citadel) 0.12.1 | SFTP/SSH | MIT |
| [swift-nio-ssh](https://github.com/Wellz26/swift-nio-ssh) 0.3.7 (fork używany przez Citadel) | SSH | Apache-2.0 |
| swift-nio, swift-log, swift-crypto, swift-asn1, swift-atomics, swift-collections, swift-system (Apple) | zależności tranzytywne | Apache-2.0 |
| [BigInt](https://github.com/attaswift/BigInt) 5.7.0 | zależność tranzytywna | MIT |
| libcurl (systemowa, `libcurl.4.dylib`) | FTP/FTPS (TLS przez SecureTransport) | licencja curl — biblioteka systemu, nie jest dołączana do aplikacji |
| `URLSession`, `XMLParser`, Keychain, Network.framework | WebDAV, XML, sekrety | część macOS |

Wersje są przypięte w `Package.swift` (Citadel `exact`) i `Package.resolved`. SSH, TLS i kryptografia nie są implementowane we własnym zakresie.

## Bezpieczeństwo danych
- Nic nie jest nadpisywane domyślnie; usuwanie lokalne z poziomu UI to zawsze Kosz (na serwerze: osobne, jawne potwierdzenie — zob. wyżej).
- Przy przenoszeniu między woluminami źródło jest usuwane dopiero po udanej kopii; kopiowanie folderu do samego siebie jest blokowane; dowiązania symboliczne są kopiowane jako dowiązania.
- Pliki tymczasowe są rejestrowane w dzienniku — po przerwanej sesji niedokończone kopie są sprzątane, a elementy przerwane w trakcie przenoszenia **przywracane**, nie kasowane.
- Listowanie nie czyta zawartości plików, a skróty zawartości są liczone tylko na żądanie. Rozmiary folderów na żywo czytają wyłącznie metadane, w tle, na woluminach lokalnych; można je wyłączyć w menu Widok.
- Zmiana nazwy i końcowe przeniesienie używają `renamex_np(RENAME_EXCL)`: element, który pojawi się pod nazwą docelową po sprawdzeniu konfliktu, nigdy nie zostanie zastąpiony.
- Każda funkcja zmieniająca pliki jest wymieniona razem z testami w [DESTRUCTIVE_ACTIONS.md](pl/DESTRUCTIVE_ACTIONS.md); brak wpisu psuje test, a testy mutacyjne (`Tools/mutate/mutate.py`) dowodzą, że testy bezpieczeństwa wykrywają złamaną regułę.

Szczegóły i zasady dla współtwórców: [CLAUDE.md](pl/CLAUDE.md#zasady-bezpieczeństwa-operacji).

## Wymagania i budowanie
macOS 14.4+ (Liquid Glass wymaga macOS 26; minimalny rozmiar okna 900 pt), Xcode 15+ (rozwijane na Xcode 27 / Swift 6.4).

```bash
# testy logiki (SwiftPM)
swift test --scratch-path /tmp/oc-spm

# aplikacja
xcodebuild -project OpenCommander.xcodeproj -scheme OpenCommander \
  -destination 'platform=macOS' -derivedDataPath /tmp/oc-dd build
open /tmp/oc-dd/Build/Products/Debug/OpenCommander.app
```
Projekt Xcode jest generowany z `project.yml` ([XcodeGen](https://github.com/yonaskolb/XcodeGen)); `OpenCommander.xcodeproj` jest w repozytorium, więc XcodeGen nie jest potrzebny do zwykłego budowania.
Jeśli repozytorium leży w folderze synchronizowanym z iCloud (np. Documents), podpisywanie może zgłosić „detritus” — buduj z `-derivedDataPath` poza tym folderem, jak wyżej.

## Skróty klawiszowe
| Skrót | Akcja |
|---|---|
| Tab, ⌘` | przełącz panel |
| ⌥⌘← / ⌥⌘→ | ukryj / pokaż lewy / prawy panel (drugi wypełnia okno; jeden zawsze zostaje) |
| Enter, ⌘↓ | otwórz |
| ⌘↑ / ⌘[ / ⌘] | folder nadrzędny / wstecz / dalej |
| ⌘R | odśwież |
| ⇧⌘N / ⇧⌘O | nowy folder / wybierz folder |
| F2 | zmień nazwę |
| F5 / F6 | kopiuj / przenieś do drugiego panelu |
| ⌘C / ⌘V (też ⌥C / ⌥V) | kopiuj / wklej pliki |
| ⌥⌘C | kopiuj ścieżkę |
| ⌘Z | cofnij zmianę nazwy lub przeniesienie |
| ⇧⌘A / ⇧⌘I | zaznacz według wzorca / odwróć zaznaczenie |
| ⌘⌫ | do Kosza (z potwierdzeniem); na serwerze usunięcie po osobnym potwierdzeniu |
| ⌘E | wysuń wolumin aktywnego panelu |
| ⌥⌘R | pokaż w Finderze |
| ⌘F | szukaj w folderze i podfolderach (Esc zamyka) |
| Spacja | szybki podgląd |
| ⌘I | panel informacji |
| ⌘L | wpisz ścieżkę |
| ⌘1 / ⌘2 | widok listy / ikon |
| F3 / F4 | panel podglądu / edycja w edytorze tekstu |
| F7 / F8 | nowy folder / do Kosza |
| ⌥⌘T | otwórz Terminal w folderze |
| ⌘Y | historia operacji |
| ⌘K | paleta poleceń |
| ⌥⌘U | mapa zajętości |
| ⇧⌘. | pliki ukryte |
| ⌘D | dodaj/usuń folder z ulubionych |
| ⌘T / ⌘W | nowa karta / zamknij kartę (ostatnia karta panelu zamyka okno) |
| ⇧⌘] / ⇧⌘[ | następna / poprzednia karta |
| ⌥⌘S | zapisz przestrzeń roboczą |
| ⌥⌘K | menedżer połączeń |
| ⇧⌘R | zbiorcza zmiana nazw |
| ⇧⌘K | porównaj foldery |
| ⇧⌘/ | lista skrótów |

Klawisze F wymagają Fn albo włączonej opcji „Używaj klawiszy F1, F2 itd. jak standardowych”; wszystkie akcje są też w menu.

## Znane ograniczenia
- W wąskich panelach (np. przy otwartym panelu informacji) kolumny „Rodzaj” i „Zmodyfikowano” mogą się ucinać — widoczność kolumn zmienisz prawym kliknięciem na nagłówku tabeli albo poszerz panel przeciągając separator.
- Automatyczne odświeżanie widzi zmiany bezpośrednio w otwartym folderze, nie w podfolderach ani w zawartości plików.
- Zbiorcza zmiana nazw odrzuca zamiany i łańcuchy nazw (a→b, b→a) zamiast je obsługiwać.
- Plan prac i to, czego jeszcze nie ma: [ROADMAP.md](pl/ROADMAP.md).

## Współtworzenie
Zob. [CONTRIBUTING.md](pl/CONTRIBUTING.md). Logika plikowa musi mieć testy na katalogach tymczasowych; testy sieciowe tylko na serwerach lokalnych w procesie testowym.

## Licencja i autorstwo
MIT — zob. [LICENSE](../LICENSE). Kilka pomysłów (listowanie wsadowe przez `getattrlistbulk`, zmiana nazwy z `RENAME_EXCL`, obserwowanie folderu przed odczytem, normalizacja ścieżek bez pytania dysku, mapa operacji niszczących i testy mutacyjne oraz funkcje: wpisywanie ścieżki, paleta poleceń, mapa zajętości, podgląd konfliktu, wstrzymywanie, synchronizacja, archiwa, „Odłóż z powrotem” i tagi) pochodzi ze [Strata Files](https://github.com/cristipufu/strata-files) autorstwa Cristiana Pufu (MIT); kod jest nasz. Ikona aplikacji: [Tools/icon](../Tools/icon/README.md) (zaprojektowana z użyciem skilla [logo-design](https://github.com/kaankiziltug/logo-design-skill), MIT).
