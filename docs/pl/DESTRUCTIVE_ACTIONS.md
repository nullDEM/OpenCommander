# Operacje niszczące i ich testy

Każdy sposób, w jaki OpenCommander usuwa, przenosi do Kosza, przenosi, zmienia nazwę, nadpisuje, tworzy lub wysuwa coś
na tym Macu, na serwerze albo we własnych plikach, razem z kodem, który to robi, i testami, które go pilnują. Pomysł
(mapa sprawdzana w testach i testy mutacyjne) pochodzi ze [Strata Files](https://github.com/cristipufu/strata-files)
(licencja MIT); kod jest nasz.

**Jak to jest pilnowane** (`Tests/OpenCommanderCoreTests/SourceAuditTests.swift`, część `swift test`):

1. Każda funkcja w `Sources/` i `OpenCommander/` zawierająca wywołanie zmieniające pliki (`removeItem`, `moveItem`,
   `trashItem`, `SafeRename.move`, `copyfile`, `createDirectory`, `write(to:)`, `NSAppleScript`, serwerowe
   `delete`/`rename`/`upload`/`makeDirectory`, wysuwanie…) musi być wymieniona w sekcji **Audyt** (i w pliku
   angielskim). Wymieniona funkcja, która już niczego nie zmienia, też psuje test.
2. Każda wymieniona funkcja musi być objęta mutacją z `Tests/mutations.json` albo opisana w sekcji
   „Not mutated, and why” pliku angielskiego (tu: **Bez mutacji i dlaczego**).
3. Tekst `find` każdej mutacji musi nadal występować w swoim pliku dokładnie raz.

**Dowód** — `python3 Tools/mutate/mutate.py [słowo]` wprowadza każdą mutację (jednolinijkową zmianę łamiącą regułę),
uruchamia wskazane testy i oczekuje ich porażki, po czym przywraca plik. Używa własnego katalogu kompilacji
(`/tmp/oc-spm-mut`) i przywraca pliki z pamięci, więc działa także przy niezatwierdzonych zmianach. Nie uruchamiaj go
równolegle z innym `swift test`. Uruchom po każdej zmianie kodu z listy poniżej; nowy test bezpieczeństwa = nowa mutacja.

## Reguły i miejsca w kodzie

| Reguła | Kod | Testy (id mutacji) |
|---|---|---|
| Domyślnie nic nie jest zastępowane; konflikt pyta: pomiń / zachowaj obie / zastąp | `FileOperationEngine.transfer` | `EngineTests/testConflict*` (`conflict-is-asked`) |
| Zastąpienie przenosi stary element do Kosza, nigdy go nie kasuje | `FileOperationEngine.transfer`, `RemoteTransferEngine.downloadItem` | `testConflictReplaceSendsOldToTrash`, `testReplaceAbortsWhenTrashFails`, `testDownloadConflictSkipKeepBothReplace` (`replace-goes-to-trash`, `download-replace-goes-to-trash`) |
| Folder nie trafi do siebie ani do potomka (także przez dowiązanie) | `FileOperationEngine.transfer` | `testCopyFolderIntoItselfAndDescendantRefused`, `testCopyIntoDescendantViaSymlinkRefused` (`copy-folder-into-itself`) |
| Nieudana kopia nigdy nie usuwa źródła przenoszenia | `FileOperationEngine.transfer` | `testSourceSurvivesFailedCopyAndMove`, `testDestinationReadOnlyDoesNotLoseSource` (`failed-move-keeps-source`) |
| Przeniesienie między woluminami usuwa tylko to, co było w źródle przed kopiowaniem i się nie zmieniło; plik dodany lub zmieniony w trakcie zostawia oryginał na miejscu i trafia do raportu | `FileOperationEngine.transfer`, `SourceSnapshot.removeOriginal` | `FullReviewTests/testCrossVolumeMoveKeepsSourceWhenFileAppearsMeanwhile`, `testRemovingOriginalNeverDeletesWhatWasNotInTheSnapshot` (`move-keeps-changed-source`, `remove-only-what-was-copied`) |
| Przenoszony element, który po błędzie nie może wrócić na miejsce, dostaje wolną, widoczną nazwę, a komunikat mówi, gdzie jest; gdy i to się nie uda, wpis w dzienniku zostaje do następnego startu | `FileOperationEngine.putBack`, używane przez `FileOperationEngine.transfer`, `FileService.rename` | `FullReviewTests/testMovedItemThatCannotGoBackGetsVisibleNameAndIsReported` (`failed-rollback-stays-visible`) |
| Zmiana nazwy i końcowe przeniesienie nigdy nie nadpisują, nawet elementu, który pojawił się po sprawdzeniu (`renamex_np(RENAME_EXCL)`) | `SafeRename.move`, używane przez `FileService.rename`, `FileOperationEngine.transfer`, `RemoteTransferEngine.downloadItem`, `TempJournal.sweep` | `SafeRenameTests` (`rename-never-overwrites`) |
| Nazwy są sprawdzane, zanim cokolwiek się zmieni | `FileService.rename`, `FileService.createFolder` | `FileServiceTests/testInvalidNames` (`rename-validates-name`) |
| Kopia, która pominęłaby jakikolwiek plik (nieczytelny, błąd wejścia/wyjścia), zawodzi w całości; przeniesienie między woluminami zostawia wtedy źródło (naprawiony błąd: `copyfile` pomijał taki plik i zgłaszał sukces) | `FileCopier.copy` | `testCrossVolumeMoveOfFolderWithUnreadableFileKeepsEverything` (`incomplete-copy-is-an-error`) |
| Dowiązania kopiowane jako dowiązania, bez podążania | `FileCopier.copy` | `testCopyPreservesSymlinkAsLink`, `testCopyBrokenSymlinkWorks` (`copy-keeps-links-as-links`) |
| Odzysk po awarii dotyka tylko plików `.opencommander-tmp-*` i przywraca przeniesione źródło zamiast je kasować | `TempJournal.sweep` | `JournalAndBreadcrumbTests/testSweep*` (`journal-touches-only-own-files`) |
| Usuwanie na serwerze: najpierw zawartość, dowiązania jako dowiązania | `RemoteTransferEngine.deleteItem`, `deleteTree` | `testRemoteDeleteRemovesTreeDepthFirstAndMissingIsSkipped`, `testDeleteNeverFollowsSymlinks` (`remote-delete-*`) |
| Zastąpienie na serwerze trzyma stary plik jako zapas, dopóki nowy nie jest na miejscu | `RemoteTransferEngine.uploadFile` | `testReplaceWithFailingFinalRenameKeepsOldRemoteFile` i pokrewne (`remote-replace-keeps-old-until-swap`) |
| Plik zastąpiony na serwerze zachowuje swoje uprawnienia (ustawiane na pliku tymczasowym przed podmianą); odmowa serwera jest liczona w raporcie | `RemoteTransferEngine.uploadFile` | `FullReviewTests/testReplacingServerFileKeepsItsPermissions`, `testLostPermissionsAreReported` (`replace-keeps-server-permissions`) |
| Nazwy z serwera nie wyjdą poza folder pobierania | `RemoteTransferEngine.collectDownloads` (`LocalMapping`) | `testMaliciousNamesFromServerAreBlockedDuringDownload`, `LocalMappingTests` (`download-blocks-traversal-names`) |
| Nieudane pobranie folderu (jeden zły plik, zerwane połączenie) zostawia już pobrane pliki pod osobną nazwą „nazwa (niepełne)”, nigdy pod właściwą; anulowanie i pełny dysk nadal sprzątają | `RemoteTransferEngine.downloadItem`, `RemoteTransferEngine.keepDownloadedPart` | `AuditFixesTests` (`failed-folder-download-keeps-files`) |
| Druga uruchomiona kopia aplikacji nie sprząta plików tymczasowych pierwszej (`flock`) | `TempJournal.exclusive`, `TempJournal.sweep` | `AuditFixesTests/testSecondInstanceDoesNotRemoveFilesOfRunningOne` (`journal-spares-running-instance`) |
| Częściowa kopia zostaje tylko po zerwaniu połączenia lub przekroczeniu czasu; wznawiana jest wyłącznie na jawną prośbę użytkownika i po weryfikacji (rozmiar i data źródła bez zmian, zgodne ostatnie do 64 KiB); inaczej usuwana jest tylko nasza pozostałość `.opencommander-tmp-*`, a plik idzie od początku | `RemoteTransferEngine.downloadItem`, `RemoteTransferEngine.uploadFile`, `PartialTransfers` | `ResumeAndParallelTests`, `ResumeAndKeysTests` (`resume-only-when-asked`, `resume-checks-overlap`, `resume-checks-source-date`, `partial-only-after-interruption`, `partial-upload-only-after-interruption`) |
| Pliki otwarte z serwera to kopie robocze w nowym folderze dla każdego pliku; nic nie wraca na serwer bez potwierdzenia z nazwą serwera, które ostrzega też, gdy plik na serwerze się zmienił; zakończenie przenosi kopię do Kosza | `AppState+RemoteOpen.openRemote`, `RemoteOpenedFile` | `RemoteOpenedFileTests` (`opened-file-server-change`), samotest aplikacji na testowym serwerze SFTP |
| Wysuwane są tylko woluminy z `canEject` | `VolumeEjector.eject` | `EjectPolicyTests/testEjectRefusesNonEjectable` (`eject-only-ejectable`) |

| Rozpakowanie i pakowanie nigdy nie nadpisują: wynik dostaje wolną nazwę | `ArchiveTool.moveToFreeName`, używane przez `ArchiveTool.extract`, `ArchiveTool.compress` | `ArchiveToolTests/testCompressThenExtractRoundTripWithoutOverwriting` (`archive-extract-never-overwrites`) |
| Wpisy archiwum z `..` lub ścieżką absolutną nie zapiszą niczego poza celem | `ArchiveTool.extract` (`bsdtar` bez `-P`, do własnego folderu tymczasowego) | `testTraversalEntriesNeverLeaveTheTarget` (`archive-blocks-traversal`) |
| „Odłóż z powrotem” nie nadpisuje tego, co zajęło pierwotną nazwę | `PutBack.run` | `TrashAndPutBackTests/testPutBackRestoresAndNeverOverwrites` (`put-back-never-overwrites`) |
| Synchronizacja: jednokierunkowa nie zastępuje nowszego pliku docelowego; obcięte porównanie jest odrzucane; zastępowane i usuwane w trybie lustra elementy trafiają do Kosza (`conflictPolicy` operacji to `.replace`, czyli reguła Kosza powyżej) | `FolderSync.plan`, `FolderSync.operations` | `FolderSyncPlanTests`, `PauseAndPolicyTests/testReplacePolicySendsOldVersionToTrashWithoutAsking` (`sync-keeps-newer-target`, `sync-refuses-truncated`) |
| Cofnij wraca tylko do stanu, którego nikt nie ruszył: ten sam plik (urządzenie i i-węzeł), istniejący folder i wolne miejsce; niczego nie nadpisuje | `UndoStep.run`, `SafeRename.move` | `DailyFeaturesTests/testUndo*` (`undo-checks-identity`) |
| Dokończenie pobierania folderu dodaje tylko brakujące pliki; pliku o innym rozmiarze nie rusza, tylko go zgłasza | `RemoteTransferEngine.completeFolder`, `RemoteTransferEngine.collectDownloads` | `TransferFeaturesTests/testFinishing*` (`finish-folder-keeps-different-file`) |
| Szukanie resztek na serwerze pokazuje wyłącznie pliki `.opencommander-tmp-*`; usuwa je osobna, potwierdzana operacja | `RemoteLeftovers.scan`, `RemoteTransferEngine.deleteItem` | `TransferFeaturesTests/testLeftoverScanFindsOnlyOwnTempFiles` (`leftovers-only-own-files`) |
| Zmiana uprawnień pomija dowiązania (na Macu `fchmodat` z `AT_SYMLINK_NOFOLLOW`) | `FilePermissions.setMode`, `SFTPProvider.setPermissions`, `FTPProvider` | `DailyFeaturesTests/testLocalPermissionsRecurseWithoutFollowingLinks`, `testServerPermissionsForTreeSkipLinks` (`permissions-skip-links`) |
| Kopia serwera bierze z poprzedniej tylko pliki o tym samym rozmiarze i dacie; starych kopii nie zmienia | `RemoteTransferEngine.unchangedCopy` | `testSecondBackupDownloadsOnlyChangesAndKeepsTheFirst` (`backup-redownloads-changed`) |
| Zadania z dwóch torów (Mac i serwer), które dotykają tych samych plików, czekają na siebie | `OperationCenter.startWaitingJobs` | `OperationLanesTests` (`lanes-wait-for-overlap`) |

Mutacje reguł niezwiązanych ze zmianą plików (w `Tests/mutations.json` z pustym `covers`): obserwowanie folderu przed
odczytem (`watch-before-read`), flaga ukrycia w listowaniu wsadowym (`bulk-listing-hidden-flag`), upuszczenie na
własny folder elementów (`drop-skips-own-folder`), wstrzymane zadanie nie zaczyna kolejnego elementu
(`pause-holds-the-job`), tekst szukania w treści nie dopisze warunków do zapytania Spotlight (`spotlight-escapes-quotes`),
zmieniony lub usunięty plik na serwerze jest zgłaszany przed wysłaniem otwartej kopii (`opened-file-server-change`),
import `known_hosts` nie zastępuje innego zaufanego klucza (`known-hosts-import-never-replaces`), kontrole wznawiania
z tabeli (`resume-checks-source-date`, `partial-only-after-interruption`, `partial-upload-only-after-interruption`) oraz obie reguły planu synchronizacji (plan to czysta funkcja; wykonanie idzie przez silnik).

## Audyt

Utrzymywane w zgodzie z kodem przez `SourceAuditTests` (nazwa pliku bez `.swift`, potem funkcja członkowska).

- Pliki lokalne: `FileService.rename`, `FileService.createFolder`, `SafeRename.move`, `FileCopier.copy`,
  `FileOperationEngine.transfer`, `FileOperationEngine.trash`, `FileOperationEngine.recycleViaWorkspace`,
  `FileOperationEngine.trashViaFinder`, `FileOperationEngine.putBack`, `SourceSnapshot.removeItems`, `BatchRename.apply`, `UndoStep.run`, `VolumeEjector.eject`
- Akcje aplikacji: `AppState.createFolder`, `AppState.rename`, `RootView.body` (okno zmiany nazwy woła `AppState.rename`)
- Samotest Debug: `UIFeatureSelfTest.shot` (zrzuty okien do `OC_SHOT_DIR`), `UIFeatureSelfTest.remoteSection`, `UIFeatureSelfTest.visualSection`,
  `UIFeatureSelfTest+New.runNew`, `UIFeatureSelfTest+New.newRemote`, `UIFeatureSelfTest+New.put`
- Pliki z serwerów: `AppState+RemoteOpen.openRemote`, `AppState+RemoteOpen.remoteOpenFinished`, `AppState+RemoteOpen.expirePartialTransfers`
- Serwery (silnik): `RemoteTransferEngine.uploadFile`, `RemoteTransferEngine.collectUploads`,
  `RemoteTransferEngine.downloadItem`, `RemoteTransferEngine.keepDownloadedPart`, `RemoteTransferEngine.downloadDirectory`, `RemoteTransferEngine.collectDownloads`,
  `RemoteTransferEngine.completeFolder`, `RemoteTransferEngine.keepServerDate`,
  `RemoteTransferEngine.deleteItem`, `RemoteTransferEngine.deleteTree`
- Serwery (adaptery protokołów): `SFTPProvider.download`, `SFTPProvider.upload`, `SFTPProvider.makeDirectory`,
  `SFTPProvider.rename`, `SFTPProvider.setPermissions`, `SFTPProvider.delete`, `FTPProvider.download`, `FTPProvider.upload`,
  `FTPProvider.makeDirectory`, `FTPProvider.rename`, `FTPProvider.delete`, `WebDAVProvider.download`,
  `WebDAVProvider.upload`, `WebDAVProvider.makeDirectory`, `WebDAVProvider.rename`, `WebDAVProvider.delete`
- Własne pliki: `TempJournal.default`, `TempJournal.save`, `TempJournal.sweep`, `TrustedHosts.load`, `TrustedHosts.save`,
  `TrashLedger.init`, `TrashLedger.save`, `OperationHistory.init`, `OperationHistory.save`, `PartialTransfers.save`,
  `RemoteEdits.save`
- Archiwa, Kosz, tagi: `ArchiveTool.extract`, `ArchiveTool.compress`, `ArchiveTool.moveToFreeName`, `ArchiveTool.run`,
  `PutBack.run`, `FileTags.set`

## Bez mutacji i dlaczego

- `SFTPProvider.setPermissions`: cienki adapter (`setAttributes` w Citadel), zachowuje bity specjalne; sprawdza go `testChmodKeepsSpecialBits`.
- `RemoteEdits.save`: własna lista otwartych kopii w Application Support (zapis atomowy); nie dotyka plików użytkownika.
- `UIFeatureSelfTest+New.runNew`, `UIFeatureSelfTest+New.newRemote`, `UIFeatureSelfTest+New.put`: tylko w kompilacji Debug, w kopii `.test` i z `OC_UI_SELFTEST=new`; pliki w folderze danych samotestu i testowego serwera.
- `FileService.createFolder`: `createDirectory(withIntermediateDirectories: false)` niczego nie zastąpi; sprawdzenie
  nazwy to ta sama funkcja `validate`, którą mutuje `rename-validates-name`.
- `BatchRename.apply`, `AppState.rename`, `AppState.createFolder`, `RootView.body`: pracę lokalną przekazują do
  FileService (rename / createFolder); na serwerze odmawiają, gdy nazwa istnieje, i wołają adapter.
- `FileOperationEngine.trash`, `recycleViaWorkspace`, `trashViaFinder`: prawdziwy Kosz systemu. Testy nigdy go nie
  dotykają (wstrzykują `Trashing`), więc żadna mutacja nie miałaby czym zostać złapana; użycie Kosza przez wywołujących
  jest mutowane (`replace-goes-to-trash`).
- `RemoteTransferEngine.collectUploads`: tworzy foldery na serwerze (`makeDirectory` odmawia przy istniejącej nazwie)
  i tylko zbiera pliki, które wysyła `uploadFile` (mutowane).
- `RemoteTransferEngine.downloadDirectory`: usuwa tylko plik, którego nie udało się pobrać, we własnym tymczasowym
  folderze pobierania; nazwy mapuje `collectDownloads` (mutowane).
- `AppState+RemoteOpen.openRemote`: tworzy nowy, pusty folder o nazwie ze świeżego UUID w folderze Application Support aplikacji
  (nie może z niczym kolidować); samo pobranie idzie przez silnik.
- `AppState+RemoteOpen.remoteOpenFinished`: po anulowanym pobraniu tylko `rmdir` na własnym folderze kopii, który nie usunie folderu z jakąkolwiek zawartością; sprawdza to samotest interfejsu (`OC_UI_SELFTEST=new`).
- `AppState+RemoteOpen.expirePartialTransfers`: usuwa tylko niewznowione części pobrań starsze niż 7 dni, z nazwą
  zaczynającą się od `.opencommander-tmp-`; rejestr sprawdzają `PartialTransfersTests`.
- `UIFeatureSelfTest.remoteSection`, `UIFeatureSelfTest.visualSection`: tylko w kompilacji Debug, tylko z `OC_UI_SELFTEST=features` i `OC_SFTP_ROOT`;
  zapisuje pliki testowe w tymczasowym folderze testowego serwera i we własnym folderze danych samotestu.
- Adaptery `SFTPProvider`, `FTPProvider`, `WebDAVProvider`: cienkie warstwy nad Citadel, libcurl i URLSession, pokryte
  testami integracyjnymi z lokalnymi serwerami (`OpenCommanderRemoteTests`); reguły bezpieczeństwa (nazwy tymczasowe,
  zapas, brak nadpisywania, brak podążania za dowiązaniami) są w `RemoteTransferEngine`, który jest mutowany.
- `TempJournal.default`, `TempJournal.save`, `TrustedHosts.load`, `TrustedHosts.save`, `TrashLedger.init`, `OperationHistory.init`, `OperationHistory.save`, `PartialTransfers.save`,
  `TrashLedger.save`: własne pliki OpenCommandera w Application Support (zapis atomowy); nie dotykają plików
  użytkownika.
- `UIFeatureSelfTest.shot`: tylko w buildach Debug i tylko z `OC_UI_SELFTEST=features`; zapisuje nowe zrzuty PNG do
  katalogu tymczasowego z `OC_SHOT_DIR`; nigdy w Release.
- `FileTags.set`: zmienia wyłącznie metadane tagów Findera (nigdy zawartość), na wyraźny wybór z menu;
  `FileTagsTests` sprawdza, że przełączenie dodaje i zdejmuje tylko ten jeden tag.
