# Ręczne testy (zależne od systemu)

Wykonuj **wyłącznie na kopiach / katalogach testowych**, nie na ważnych danych. Testy automatyczne (`swift test`) pokrywają logikę; ta lista pokrywa to, czego nie da się sprawdzić bez okna i systemu.

## Przygotowanie
Utwórz folder `~/OC-test` z podfolderami `A` i `B`, w `A` kilka plików (w tym `raport.xlsx`, plik ~1 GB, plik z emoji w nazwie, skrót symboliczny `ln -s`), w `B` plik `raport.xlsx` o innej treści.

## Interfejs i klawiatura
- [ ] Oba panele pokazują folder; kliknięcie w panel czyni go aktywnym (pas u góry, nagłówek drugiego przygaszony).
- [ ] **Tab** w tabeli przełącza panel; **⌘`** też; Tab w polu tekstowym arkusza **nie** przełącza paneli.
- [ ] Strzałki, Shift/⌘-klik: zaznaczanie wielokrotne. **Enter** otwiera folder / plik dokładnie raz.
- [ ] Klik w nagłówek kolumny sortuje; strzałka kierunku się zgadza; sortowanie przeżywa restart aplikacji.
- [ ] **⌘↑**, **⌘[**, **⌘]**, **⌘R**, **⇧⌘N**, **⇧⌘.**, **⇧⌘O**, **F2**, **F5**, **F6**, **⌘⌫** — działają; pozycje menu są wyszarzone, gdy akcja niedostępna (np. brak zaznaczenia).
- [ ] **Esc** zamyka arkusze (nowy folder, zmiana nazwy); w konflikcie = „Anuluj operację”.
- [ ] Widoczny fokus; sprawdź jasny i ciemny motyw oraz małe okno (minimum 900 pt) i duże.
- [ ] VoiceOver czyta nazwy plików, „dowiązanie symboliczne”, aktywny panel, postęp.

## Etap 2A
- [ ] **⌘F** pokazuje pasek filtra, wpisanie „zolc” znajduje „Żółć…”; **Esc** zamyka i czyści; zmiana folderu czyści filtr; kopiowanie/Kosz działa tylko na widocznych po filtrze.
- [ ] **Spacja** na zaznaczonym pliku otwiera Quick Look (strzałki przełączają, Spacja zamyka).
- [ ] Prawy klik na elemencie spoza zaznaczenia zaznacza go; menu: Otwórz, **Otwórz za pomocą** (lista aplikacji), Pokaż w Finderze, Kopiuj ścieżkę, Informacje, ulubione, kopiuj/przenieś, zmiana nazwy, Kosz. Prawy klik na pustym miejscu: nowy folder, odśwież, ukryte.
- [ ] **⌘I** otwiera panel informacji (także **przy starcie aplikacji z otwartym panelem — to było źródłem awarii**); pokazuje typ, daty, uprawnienia, cel dowiązania; „Oblicz rozmiar” dla folderu liczy dopiero po kliknięciu i da się anulować.
- [ ] **⌘D** dodaje/usuwa folder z ulubionych; ulubione i „Ostatnie” w pasku bocznym przeżywają restart; usunięty folder ulubiony jest wyszarzony.

## Etap 2B — karty i przestrzenie
- [ ] **⌘T** (lub przycisk ⊞ w nagłówku) dodaje kartę z tą samą lokalizacją; pasek kart pojawia się przy ≥ 2 kartach; klik przełącza; × i **⌘W** zamykają; **⌘W na ostatniej karcie panelu zamyka okno** — sprawdź też, że w menu Plik nie ma drugiego „Zamknij”.
- [ ] Każda karta ma własną historię (wstecz/dalej), zaznaczenie, sortowanie i filtr; po powrocie do karty wszystko na swoim miejscu.
- [ ] „Otwórz w nowej karcie” z menu kontekstowego folderu; **⇧⌘]** / **⇧⌘[** przełączają karty cyklicznie; limit 10 kart pokazuje komunikat.
- [ ] Karty i aktywna karta przeżywają restart aplikacji; karta z usuniętym folderem otwiera najbliższy istniejący.
- [ ] **Przestrzenie:** ⌥⌘S zapisuje (pusta nazwa i **powtórzona nazwa są odrzucane**); wybór z menu „Przestrzenie” lub paska bocznego przywraca karty obu paneli; „Usuń przestrzeń” działa; przestrzenie przeżywają restart.

## Etap 2C — przeciąganie i odświeżanie
- [ ] Przeciągnięcie pliku/zaznaczenia z jednego panelu na drugi: ten sam wolumin → przeniesienie, z ⌥ → kopia; operacja pojawia się w kolejce.
- [ ] Przeciągnięcie zaznaczenia kilku elementów przenosi wszystkie; przeciągnięcie niezaznaczonego wiersza tylko ten wiersz.
- [ ] Upuszczenie na ten sam folder nic nie robi; konflikt nazw pokazuje dialog.
- [ ] Przeciągnięcie z Findera do panelu działa (zwykle kopia/przeniesienie wg woluminu).
- [ ] Plik dodany/usunięty z Findera lub Terminala pojawia się/znika w panelu w ok. 0,5 s, bez utraty zaznaczenia.

- [ ] **⌘C / ⌘V** (oraz ⌥C / ⌥V) w panelu kopiują zaznaczone pliki i foldery do schowka i wklejają je do folderu aktywnego panelu; wklejenie do Findera i z Findera działa; w polu filtra ⌘C/⌘V działają na tekst.
- [ ] Kliknięcie dysku zewnętrznego w pasku bocznym zawsze otwiera go w prawym panelu (i go aktywuje).

- [ ] **⌘F** wpisanie fragmentu nazwy znajduje pliki w podfolderach (z ścieżką względną obok nazwy); Enter/podwójne kliknięcie na wyniku otwiera plik, a folder wchodzi do niego; przycisk obok pola przełącza na sam filtr bieżącej listy; zmiana folderu czyści wyszukiwanie.

## Etap 3 — narzędzia i układ
- [ ] **⇧⌘R** na zaznaczonych plikach: podgląd zmienia się na bieżąco; kolizje są czerwone i blokują przycisk; po wykonaniu nowe nazwy są zaznaczone.
- [ ] **⇧⌘K** przy dwóch różnych folderach pokazuje różnice; „Kopiuj zaznaczone →/←” przenosi je do kolejki; foldery takie same → „Foldery są takie same”.
- [ ] **Duplikaty:** „Szukaj duplikatów” działa dopiero po kliknięciu; „Przerwij” działa; zaznaczenie wszystkich kopii w grupie jest odrzucane; usunięcie trafia do Kosza.
- [ ] **Separator:** przeciągnięcie zmienia szerokość paneli, nie da się zejść poniżej ok. 250 pt, dwuklik przywraca po równo; start z otwartym panelem informacji bez awarii.
- [ ] **Ukrywanie panelu:** przełączniki na pasku narzędzi i Widok → „Lewy panel” / „Prawy panel” (⌥⌘← / ⌥⌘→) ukrywają / pokazują panel, a drugi zajmuje całe okno; ostatniego widocznego panelu nie da się ukryć (przełącznik nieaktywny); przy jednym panelu Tab / ⌘` i porównanie folderów są nieaktywne; kopiowanie i przenoszenie są nieaktywne; otwarcie woluminu z paska bocznego trafia do widocznego panelu; wybór przetrwa restart aplikacji; po ponownym pokazaniu panel ma te same karty i lokalizację.
- [ ] Prawy klik na nagłówku tabeli pozwala ukryć kolumny (np. „Rodzaj”) — sprawdź, czy ustawienie działa i się zapamiętuje.
- [ ] Jasny i ciemny motyw wyglądają poprawnie.

- [ ] **Pomoc → Skróty klawiszowe** (⇧⌘/) otwiera okno z listą; sprawdź, czy skróty z listy faktycznie działają.

## Etap 3 optymalizacji — szybka lista plików (NSTableView, macOS 15+)
Automatycznie sprawdza autotest interfejsu (`OC_UI_SELFTEST=1`): Tab, strzałki, zaznaczanie z Shift/⌘, kliknięcia, powiązanie sortowania, dwuklik, Return, filtr, ukrywanie paneli, menu kolumn, zawartość menu kontekstowego. Ręcznie:
- [ ] Przeciąganie plików między panelami (kopiowanie; z ⌥ — przeniesienie) oraz z Findera do panelu; przeciąganie na zewnątrz (Finder, inne programy) nie jest oferowane.
- [ ] Klik w nagłówki kolumn sortuje (pierwszy rosnąco, drugi malejąco); foldery zostają na górze.
- [ ] Prawy klik na wierszu, na wierszu spoza zaznaczenia i w pustym miejscu: właściwe menu; każda akcja działa (Otwórz za pomocą, Szybki podgląd, Kopiuj ścieżkę, Informacje, zmiana nazwy, Kosz).
- [ ] Spacja otwiera/zamyka Szybki podgląd; ⌥C / ⌥V kopiuje i wkleja pliki.
- [ ] Szerokość, kolejność i widoczność kolumn (prawy klik na nagłówku) zostają po ponownym uruchomieniu, osobno dla każdego panelu.
- [ ] Wybieranie przez pisanie (wpisanie nazwy przeskakuje do elementu); VoiceOver czyta wiersze.
- [ ] Widok → „Szybka lista plików” wyłączona przywraca tabelę SwiftUI; włączona — szybką listę.
- [ ] Folder z 50 000 elementów: bez zawieszeń przy wejściu, przewijaniu i zaznaczaniu.

## Operacje
- [ ] Nowy folder (w tym nazwa z `/`, pusta, istniejąca → czytelny błąd, brak zmian na dysku).
- [ ] Zmiana nazwy; zmiana **samej wielkości liter** (`raport.xlsx` → `Raport.xlsx`).
- [ ] Kopiuj `A→B` z konfliktem: **Pomiń**, **Zachowaj obie** (`… kopia.xlsx`), **Zastąp** (stary ląduje w Koszu — sprawdź w Koszu i „Przywróć”).
- [ ] „Zastosuj do wszystkich” pyta tylko raz. **Esc** / „Anuluj operację” zatrzymuje całość.
- [ ] Kopiowanie w obrębie tego samego folderu (oba panele na `A`) tworzy „… kopia”; Przenieś jest wyłączone.
- [ ] Przenieś do Kosza z potwierdzeniem; element wraca z „Przywróć”. Kosz nie jest opróżniany przez aplikację.
- [ ] Duży plik **na inny wolumin** (dysk zewnętrzny/obraz dysku): pasek bajtów, prędkość, czas, ETA rosną płynnie; **Anuluj w środku** → brak pliku docelowego i tymczasowego, źródło nietknięte.
- [ ] Ten sam wolumin (APFS): kopiowanie jest natychmiastowe (klon) — pasek przeskakuje do końca, to oczekiwane.

## Awarie i środowisko
- [ ] **Zamknij aplikację (Force Quit) w trakcie kopiowania dużego pliku** → po ponownym uruchomieniu komunikat o sprzątaniu; w folderze docelowym nie zostaje `.opencommander-tmp-*`.
- [ ] Odłącz wolumin podczas kopiowania → czytelny błąd, źródło nietknięte.
- [ ] Wolumin tylko do odczytu / brak uprawnień (`chmod 000`) → błąd uprawnień, bez śmieci.
- [ ] Pełny dysk (mały obraz dysku) → komunikat „Brak miejsca”, źródło nietknięte, brak pliku tymczasowego.
- [ ] Folder do własnego potomka → odmowa z komunikatem.
- [ ] Wolumin w pasku bocznym: podłącz/odłącz → lista się odświeża; okruszki dla `/Volumes/X` zaczynają się od „X”.
- [ ] **Wysuwanie:** przycisk ⏏ w pasku bocznym przy pendrive/obrazie dysku wysuwa go; Macintosh HD nie ma przycisku. Po wysunięciu panele, które go pokazywały, wracają do katalogu domowego. ⌘E wysuwa wolumin aktywnego panelu.
- [ ] Wysuwanie woluminu zajętego (plik otwarty w innej aplikacji) → komunikat z powodem, wolumin zostaje.
- [ ] Wysuwanie woluminu, na którym trwa kopiowanie z kolejki → odmowa z komunikatem (najpierw anuluj operację).
- [ ] Pulpit/Dokumenty: system zapyta o zgodę (TCC) — aplikacja nie wymaga Full Disk Access.

## Etap 4 — połączenia sieciowe (na własnym serwerze testowym lub lokalnym serwerze z testów)
Użyj serwera, którego nie używasz do niczego ważnego (np. `OC_SERVE_SECONDS=600 swift test --filter SFTPIntegrationTests/testServeForManualUI` → `127.0.0.1:2222`, użytkownik `ola`). Aplikację uruchamiaj w kopii z innym identyfikatorem pakietu.
- [ ] Pasek boczny → „Połączenia” → **＋**: formularz pokazuje pola zależne od protokołu; FTP i WebDAV po HTTP pokazują ostrzeżenie i wymagają zgody; **Testuj połączenie** zwraca czytelny wynik; zły adres/port/hasło dają odpowiedni komunikat (DNS, odmowa, uwierzytelnianie), bez hasła w treści.
- [ ] Pierwsze połączenie SFTP pokazuje serwer, port, typ klucza i odcisk; „Nie ufaj” przerywa i niczego nie zapisuje; „Zaufaj i połącz” zapisuje (widać w *Połączenia → Zaufane serwery SSH*); po usunięciu zaufania pytanie wraca.
- [ ] Hasło: z zaznaczonym „Zapamiętaj w Keychain” następne połączenie nie pyta; bez zaznaczenia pyta po rozłączeniu; edycja profilu z pustym polem hasła nie zmienia zapisanego hasła.
- [ ] Kliknięcie połączenia otwiera katalog początkowy w aktywnym panelu; okruszki zaczynają się od nazwy połączenia; „w górę” zatrzymuje się na korzeniu serwera; wstecz/dalej działają między lokalnym a zdalnym.
- [ ] Oba panele na różnych serwerach: F5 serwer→serwer odmawia z komunikatem; lokalny→zdalny to wysyłanie, zdalny→lokalny to pobieranie; **F6 (przenieś) jest wyłączone**, gdy któryś panel jest zdalny.
- [ ] Wysyłanie/pobieranie folderu z plikami o nazwach ze spacjami, `#`, `%`, polskimi znakami i emoji; postęp w bajtach, prędkość; **anulowanie** w środku dużego pliku nie zostawia na serwerze pliku ani `.opencommander-tmp-*`.
- [ ] Konflikt nazw przy wysyłaniu: pomiń / zachowaj obie / zastąp — dialog przy „zastąp” mówi, że na serwerze nie ma Kosza; zastąpienie folderu jest odrzucone.
- [ ] **⌘⌫** w panelu zdalnym: pytanie z nazwą serwera, folderem i liczbą elementów oraz informacją o nieodwracalności; po zatwierdzeniu elementy znikają z serwera, a nie trafiają do Kosza.
- [ ] Odłączenie serwera (wyłączenie, Wi-Fi) w trakcie transferu: operacja kończy się błędem z przyciskiem „Ponów nieudane od początku”; po przywróceniu serwera ponowienie działa i następna akcja łączy ponownie.
- [ ] Menu kontekstowe zdalnego elementu nie ma „Pokaż w Finderze”, Quick Look ani ulubionych; Spacja nic nie robi; dwuklik pliku wyjaśnia, że trzeba go skopiować.
- [ ] Usunięcie profilu: pytanie, czy usunąć sekrety z Keychain; po „tylko profil” hasło zostaje w Keychain (Dostęp do pęku kluczy → wpisy usługi `org.opencommander.OpenCommander.connections`).

## Funkcje ze Strata Files (ścieżka, paleta, rozmiary, archiwa, synchronizacja, Kosz, tagi)
- [ ] **⌘L** lub dwuklik w ścieżkę: pole pokazuje bieżącą ścieżkę; pisanie daje podpowiedzi folderów; ↓ / Tab / Return / Esc działają jak opisano; zła ścieżka — dźwięk i czerwona ramka.
- [ ] **⌘K**: paleta znajduje polecenia i foldery po kilku literach; niedostępne polecenia są przygaszone; Return wykonuje, Esc zamyka.
- [ ] **Widok → Rozmiary folderów na żywo**: po chwili rozmiary folderów pojawiają się w kolumnie Rozmiar; sortowanie po rozmiarze uwzględnia foldery; wyłączenie je czyści; panel serwera nigdy nie liczy.
- [ ] **⌥⌘U** mapa zajętości: klik w folder wchodzi głębiej, „W górę” wraca; lista największych plików pokazuje plik w panelu.
- [ ] Konflikt dwóch plików tekstowych: widać oba podglądy i listę zmienionych linii; obrazy mają miniatury.
- [ ] Kopiowanie dużego folderu: przycisk pauzy zatrzymuje postęp (także w środku dużego pliku), wznowienie kontynuuje; anulowanie podczas pauzy zostawia źródło nietknięte.
- [ ] ⇧⌘K → synchronizacja: plan pokazuje → / ← / Kosz / pominięte; tryb lustra wysyła nadmiarowe elementy do Kosza, nigdy nie usuwa.
- [ ] Dwuklik w ZIP: widać zawartość; „Rozpakuj tutaj” tworzy nowy element o wolnej nazwie; menu „Spakuj do ZIP” tworzy `nazwa.zip` / `Archiwum.zip`.
- [ ] **Kosz** w pasku bocznym: element wyrzucony z OpenCommandera da się odłożyć z powrotem; gdy nazwa jest zajęta, nic nie jest nadpisywane (lista Kosza wymaga pełnego dostępu do dysku).
- [ ] Menu **Tagi**: kolorowa kropka pojawia się na liście i w Finderze; `tag:` w filtrze pokazuje otagowane.

## Widok listy / ikon, podgląd, historia, szukanie, Terminal, klawisze F
- [ ] ⌘2 pokazuje miniatury w aktywnym panelu (zdjęcia, PDF); działają klik, ⌘-klik, ⇧-klik, strzałki, Return, Spacja i menu podręczne; ⌘1 wraca; wybór przetrwa ponowne uruchomienie.
- [ ] F3: panel podglądu podąża za zaznaczeniem — kod jest kolorowany, Markdown sformatowany, zdjęcia i PDF widoczne; ponowne F3 zamyka.
- [ ] F4 otwiera plik tekstowy w domyślnym edytorze; F7 pyta o nazwę nowego folderu; F8 pyta przed przeniesieniem do Kosza (na wielu klawiaturach Maca z fn).
- [ ] Pasek filtra → ikona dokumentu szuka w treści przez Spotlight (tylko zindeksowane woluminy); menu suwaków filtruje po rodzaju, dacie i rozmiarze.
- [ ] ⌘Y pokazuje ostatnie operacje z wynikiem; „Pokaż źródło / cel” otwiera folder; wyczyszczenie usuwa tylko historię.
- [ ] ⌥⌘T otwiera wybrany terminal w folderze; „Kopiuj ścieżkę jako” wstawia do schowka oczekiwany tekst.

## Pliki z serwerów, transfery równoległe, wznawianie, klucze (na własnym serwerze testowym)
Automatycznie sprawdzone tylko na testowym serwerze SFTP w procesie testów (samotest UI) i w testach protokołów; to wymaga prawdziwego serwera.
- [ ] Dwuklik w pliku na serwerze: pobiera się i otwiera; po zapisaniu pasek pokazuje „Zmieniono kopię”; **Wyślij na serwer…** podaje serwer i ścieżkę; plik na serwerze zmienia się dopiero po potwierdzeniu.
- [ ] Zmień w międzyczasie plik na serwerze: wysłanie ostrzega, że plik na serwerze się zmienił; Anuluj zostawia go nietkniętym.
- [ ] Zamknięcie kopii z niewysłanymi zmianami pyta najpierw; zamknięta kopia trafia do Kosza.
- [ ] Pobierz folder z wieloma plikami przy *Równoległe transfery* = 3: serwer widzi do 3 sesji w trakcie i żadnej po; przy 1 pliki idą po kolei.
- [ ] Odłącz sieć (albo zatrzymaj serwer) w środku dużego pliku: zadanie zgłasza przerwanie i proponuje **Wznów przerwane**; po ponownym połączeniu kontynuuje od miejsca przerwania, a wynik zgadza się ze źródłem (porównaj sumę kontrolną ręcznie).
- [ ] Zmień plik źródłowy przed wznowieniem: transfer zaczyna się od początku zamiast kontynuować.
- [ ] Anuluj transfer: brak **Wznów przerwane**, brak `.opencommander-tmp-*` na serwerze i lokalnie.
- [ ] Zaloguj się kluczem ECDSA (`ssh-keygen -t ecdsa -b 256/384/521`); zaszyfrowany klucz ECDSA w formacie OpenSSH jest odrzucany z podpowiedzią.
- [ ] *Importuj zaufanie z known_hosts…* na kopii własnego `known_hosts`: zahaszowane wiersze są wypisane jako pominięte; po imporcie pierwsze połączenie z tym hostem nie pyta o klucz.

## Wygląd: motywy, paski rozmiaru, kolory serwerów, Dock
- [ ] Menu Motyw (pasek menu i pasek narzędzi): Automatycznie / Jasny / Ciemny zmieniają całą aplikację, także arkusze i menu; Automatycznie idzie za Ustawieniami systemowymi; wybór zostaje po ponownym uruchomieniu.
- [ ] Każdy kolor akcentu (i „jak w ustawieniach systemu” po zmianie tam) jest czytelny w jasnym i ciemnym wyglądzie: zaznaczony wiersz pod białym tekstem, karty, obwódka aktywnego panelu, paski postępu.
- [ ] macOS 26+: Motyw → Szkło (Liquid Glass) przełącza szkło i płaskie paski bez utraty kart, zaznaczenia i przewinięcia; przy ukrytym jednym panelu drugi wypełnia okno z tymi samymi marginesami.
- [ ] macOS 26+: przy włączonym Ustawienia → Dostępność → Ekran → Zmniejsz przezroczystość nagłówki i paski zostają czytelne; przy „Zwiększ kontrast” widać krawędzie.
- [ ] macOS 14.4–25 (jeśli jest): nigdzie nie ma szkła, paski są jednolite, a w menu Motyw nie ma pozycji „Szkło”.
- [ ] Paski rozmiaru odnoszą się do największego widocznego elementu; Widok → Paski rozmiaru je wyłącza.
- [ ] Długie kopiowanie pokazuje wykres prędkości i postęp na ikonie w Docku; potem ikona wraca do normy.
- [ ] Woluminy pokazują zajętość; poniżej 10% wolnego pasek jest pomarańczowy z napisem „Mało miejsca”, poniżej 5% czerwony.
- [ ] Każde połączenie ma swój kolor w pasku bocznym, nagłówku panelu i karcie; można go zmienić w formularzu połączenia.
- [ ] Przy włączonym „Ogranicz ruch” (Ustawienia → Dostępność) panele i paski pojawiają się bez animacji.

## Nowe funkcje (grudzień 2026)
- [ ] Przeciągnij plik i folder z serwera do okna Findera: zostają pobrane; po anulowaniu nic nie zostaje.
- [ ] Finder → prawy klik na folderze → Usługi → *Otwórz w OpenCommanderze*; upuszczenie folderu na ikonę w Docku.
- [ ] Aplikacja Skróty: *Otwórz folder w OpenCommanderze* i *Wykonaj kopię serwera* są na liście i działają.
- [ ] Powiadomienia: macOS pyta o zgodę raz; gdy aplikacja jest w tle, powiadamia o długiej operacji, błędzie i czekającym pytaniu.
- [ ] Widok → Język → English i ponowne uruchomienie: menu, okna, rodzaje plików i daty są po angielsku; powrót do polskiego tak samo.
- [ ] Uprawnienia na prawdziwym serwerze SFTP i FTP; serwer bez `SITE CHMOD` daje zrozumiały komunikat.
- [ ] Kopia serwera dwa razy na prawdziwym serwerze: druga pobiera tylko zmienione pliki, pierwsza zostaje bez zmian.
- [ ] Dokończenie przerwanego pobierania folderu z prawdziwego serwera po wyłączeniu i włączeniu Wi-Fi.
- [ ] Import z FileZilli i z `~/.ssh/config`: hasła nie są importowane, duplikaty są oznaczone.
