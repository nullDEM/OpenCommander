# Destructive actions and their tests

*(Polish original: [docs/pl/DESTRUCTIVE_ACTIONS.md](docs/pl/DESTRUCTIVE_ACTIONS.md).)*

Every way OpenCommander deletes, trashes, moves, renames, overwrites, creates or ejects something, on this Mac, on a
server or in its own stores, with the code that does it and the tests that guard it. The idea (a map checked by CI,
plus mutation tests) comes from [Strata Files](https://github.com/cristipufu/strata-files) (MIT); the code here is our own.

**How it is enforced** (`Tests/OpenCommanderCoreTests/SourceAuditTests.swift`, part of `swift test`):

1. Every function in `Sources/` and `OpenCommander/` that holds a file-changing call (`removeItem`, `moveItem`,
   `trashItem`, `SafeRename.move`, `copyfile`, `createDirectory`, `write(to:)`, `NSAppleScript`, a server's
   `delete`/`rename`/`upload`/`makeDirectory`, ejecting…) must be listed under **Audit** below (and in the Polish file).
   A listed function that no longer changes anything fails the test too.
2. Every listed function must be reached by a mutation in `Tests/mutations.json` or explained under
   **Not mutated, and why**.
3. Every mutation's `find` text must still occur exactly once in its file.

**The proof** — `python3 Tools/mutate/mutate.py [word]` applies each mutation (a one-line change that breaks its rule),
runs the named tests and expects them to fail, then restores the file. It runs on its own build folder
(`/tmp/oc-spm-mut`) and restores files from memory, so it is safe with uncommitted changes. Do not run it alongside
another `swift test`. Run it after changing any code below, and add a mutation with every new safety test.

## Rules and where they live

| Rule | Code | Tests (mutation id) |
|---|---|---|
| Nothing is replaced by default; a conflict asks skip / keep both / replace | `FileOperationEngine.transfer` | `EngineTests/testConflict*` (`conflict-is-asked`) |
| Replace sends the old item to the Trash, never deletes it | `FileOperationEngine.transfer`, `RemoteTransferEngine.downloadItem` | `testConflictReplaceSendsOldToTrash`, `testReplaceAbortsWhenTrashFails`, `testDownloadConflictSkipKeepBothReplace` (`replace-goes-to-trash`, `download-replace-goes-to-trash`) |
| No folder into itself or a descendant (also through links) | `FileOperationEngine.transfer` | `testCopyFolderIntoItselfAndDescendantRefused`, `testCopyIntoDescendantViaSymlinkRefused` (`copy-folder-into-itself`) |
| A failed copy never removes the source of a move | `FileOperationEngine.transfer` | `testSourceSurvivesFailedCopyAndMove`, `testDestinationReadOnlyDoesNotLoseSource` (`failed-move-keeps-source`) |
| A move between volumes removes only what was in the source before the copy and has not changed since; a file added or changed meanwhile keeps the original in place and is reported | `FileOperationEngine.transfer`, `SourceSnapshot.removeOriginal` | `FullReviewTests/testCrossVolumeMoveKeepsSourceWhenFileAppearsMeanwhile`, `testRemovingOriginalNeverDeletesWhatWasNotInTheSnapshot` (`move-keeps-changed-source`, `remove-only-what-was-copied`) |
| A moved item that cannot go back to its place after a failure gets a free, visible name and the message says where it is; if even that fails, the journal entry stays for the next start | `FileOperationEngine.putBack`, used by `FileOperationEngine.transfer`, `FileService.rename` | `FullReviewTests/testMovedItemThatCannotGoBackGetsVisibleNameAndIsReported` (`failed-rollback-stays-visible`) |
| Renames and final moves never overwrite, even something that appeared after the check (`renamex_np(RENAME_EXCL)`) | `SafeRename.move`, used by `FileService.rename`, `FileOperationEngine.transfer`, `RemoteTransferEngine.downloadItem`, `TempJournal.sweep` | `SafeRenameTests` (`rename-never-overwrites`) |
| Names are validated before anything changes | `FileService.rename`, `FileService.createFolder` | `FileServiceTests/testInvalidNames` (`rename-validates-name`) |
| A copy that skips any file (unreadable, I/O error) fails as a whole; a move between volumes then keeps its source (fixed bug: `copyfile` used to skip such a file and report success) | `FileCopier.copy` | `testCrossVolumeMoveOfFolderWithUnreadableFileKeepsEverything` (`incomplete-copy-is-an-error`) |
| Links are copied as links, never followed | `FileCopier.copy` | `testCopyPreservesSymlinkAsLink`, `testCopyBrokenSymlinkWorks` (`copy-keeps-links-as-links`) |
| Crash recovery touches only `.opencommander-tmp-*` files and restores a moved source instead of deleting it | `TempJournal.sweep` | `JournalAndBreadcrumbTests/testSweep*` (`journal-touches-only-own-files`) |
| Remote delete: depth first, links deleted as links | `RemoteTransferEngine.deleteItem`, `deleteTree` | `testRemoteDeleteRemovesTreeDepthFirstAndMissingIsSkipped`, `testDeleteNeverFollowsSymlinks` (`remote-delete-*`) |
| Remote replace keeps the old file as a backup until the new one is in place | `RemoteTransferEngine.uploadFile` | `testReplaceWithFailingFinalRenameKeepsOldRemoteFile` and siblings (`remote-replace-keeps-old-until-swap`) |
| A replaced server file keeps its permissions (set on the temporary file before the swap); a refusal is counted in the report | `RemoteTransferEngine.uploadFile` | `FullReviewTests/testReplacingServerFileKeepsItsPermissions`, `testLostPermissionsAreReported` (`replace-keeps-server-permissions`) |
| Server names cannot leave the download folder | `RemoteTransferEngine.collectDownloads` (`LocalMapping`) | `testMaliciousNamesFromServerAreBlockedDuringDownload`, `LocalMappingTests` (`download-blocks-traversal-names`) |
| A failed folder download (one bad file, a lost connection) keeps the files already fetched under a separate name, “name (niepełne)”, never the real one; cancelling and a full disk still clean up | `RemoteTransferEngine.downloadItem`, `RemoteTransferEngine.keepDownloadedPart` | `AuditFixesTests` (`failed-folder-download-keeps-files`) |
| A second running copy of the app never sweeps the temporary files of the first (`flock`) | `TempJournal.exclusive`, `TempJournal.sweep` | `AuditFixesTests/testSecondInstanceDoesNotRemoveFilesOfRunningOne` (`journal-spares-running-instance`) |
| A partial copy is kept only after a lost connection or timeout; it is resumed only on the user's explicit request and only after verification (source size and date unchanged, the last up to 64 KiB match); otherwise only our own `.opencommander-tmp-*` leftover is removed and the file starts over | `RemoteTransferEngine.downloadItem`, `RemoteTransferEngine.uploadFile`, `PartialTransfers` | `ResumeAndParallelTests`, `ResumeAndKeysTests` (`resume-only-when-asked`, `resume-checks-overlap`, `resume-checks-source-date`, `partial-only-after-interruption`, `partial-upload-only-after-interruption`) |
| Files opened from a server are working copies in a new folder per file; nothing is sent back without a confirmation naming the server, which also warns when the server copy changed; finishing moves the copy to the Trash | `AppState+RemoteOpen.openRemote`, `RemoteOpenedFile` | `RemoteOpenedFileTests` (`opened-file-server-change`), UI self-test against the test SFTP server |
| Only volumes with `canEject` are ejected | `VolumeEjector.eject` | `EjectPolicyTests/testEjectRefusesNonEjectable` (`eject-only-ejectable`) |
| Extracting or compressing never overwrites: the result gets a free name | `ArchiveTool.moveToFreeName`, used by `ArchiveTool.extract`, `ArchiveTool.compress` | `ArchiveToolTests/testCompressThenExtractRoundTripWithoutOverwriting` (`archive-extract-never-overwrites`) |
| Archive entries with `..` or absolute paths cannot write outside the target | `ArchiveTool.extract` (`bsdtar` without `-P`, into an own temporary folder) | `testTraversalEntriesNeverLeaveTheTarget` (`archive-blocks-traversal`) |
| Put Back never overwrites what took the original name | `PutBack.run` | `TrashAndPutBackTests/testPutBackRestoresAndNeverOverwrites` (`put-back-never-overwrites`) |
| Folder sync: one-way never replaces a newer target file; a truncated comparison is refused; replaced and mirrored-away items go to the Trash (the operation's `conflictPolicy` is `.replace`, which is the Trash rule above) | `FolderSync.plan`, `FolderSync.operations` | `FolderSyncPlanTests`, `PauseAndPolicyTests/testReplacePolicySendsOldVersionToTrashWithoutAsking` (`sync-keeps-newer-target`, `sync-refuses-truncated`) |
| Undo goes back only when nobody touched the item: the same file (device and inode), an existing folder and a free place; it overwrites nothing | `UndoStep.run`, `SafeRename.move` | `DailyFeaturesTests/testUndo*` (`undo-checks-identity`) |
| Finishing a folder download adds only missing files; a file of a different size is reported, not touched | `RemoteTransferEngine.completeFolder`, `RemoteTransferEngine.collectDownloads` | `TransferFeaturesTests/testFinishing*` (`finish-folder-keeps-different-file`) |
| The leftover search lists only `.opencommander-tmp-*` files; a separate, confirmed operation deletes them | `RemoteLeftovers.scan`, `RemoteTransferEngine.deleteItem` | `TransferFeaturesTests/testLeftoverScanFindsOnlyOwnTempFiles` (`leftovers-only-own-files`) |
| Changing permissions skips links (on the Mac `fchmodat` with `AT_SYMLINK_NOFOLLOW`) | `FilePermissions.setMode`, `SFTPProvider.setPermissions`, `FTPProvider` | `DailyFeaturesTests/testLocalPermissionsRecurseWithoutFollowingLinks`, `testServerPermissionsForTreeSkipLinks` (`permissions-skip-links`) |
| A server backup takes from the previous one only files with the same size and date; old backups are never changed | `RemoteTransferEngine.unchangedCopy` | `testSecondBackupDownloadsOnlyChangesAndKeepsTheFirst` (`backup-redownloads-changed`) |
| Jobs in the two lanes (Mac and server) that touch the same files wait for each other | `OperationCenter.startWaitingJobs` | `OperationLanesTests` (`lanes-wait-for-overlap`) |

Mutations that guard non-destructive rules (listed in `Tests/mutations.json` with empty `covers`): watching a folder
before reading it (`watch-before-read`), the bulk listing's hidden flag (`bulk-listing-hidden-flag`), dropping onto
the items' own folder (`drop-skips-own-folder`), a paused job does not start its next item (`pause-holds-the-job`), content-search text cannot add Spotlight query conditions (`spotlight-escapes-quotes`),
a changed or deleted server copy is reported before sending an opened file back (`opened-file-server-change`), importing
`known_hosts` never replaces a different trusted key (`known-hosts-import-never-replaces`), the resume checks above
(`resume-checks-source-date`, `partial-only-after-interruption`, `partial-upload-only-after-interruption`),
and the two sync-plan rules above (the plan is a pure function; execution goes through the engine).

## Audit

Kept in sync by `SourceAuditTests` (file name without `.swift`, then the member function).

- Local files: `FileService.rename`, `FileService.createFolder`, `SafeRename.move`, `FileCopier.copy`,
  `FileOperationEngine.transfer`, `FileOperationEngine.trash`, `FileOperationEngine.recycleViaWorkspace`,
  `FileOperationEngine.trashViaFinder`, `FileOperationEngine.putBack`, `SourceSnapshot.removeItems`, `BatchRename.apply`, `UndoStep.run`, `VolumeEjector.eject`
- App actions: `AppState.createFolder`, `AppState.rename`, `RootView.body` (the rename sheet calls `AppState.rename`)
- Debug self-test: `UIFeatureSelfTest.shot` (window screenshots into `OC_SHOT_DIR`), `UIFeatureSelfTest.remoteSection`, `UIFeatureSelfTest.visualSection`,
  `UIFeatureSelfTest+New.runNew`, `UIFeatureSelfTest+New.newRemote`, `UIFeatureSelfTest+New.put`
- Files from servers: `AppState+RemoteOpen.openRemote`, `AppState+RemoteOpen.remoteOpenFinished`, `AppState+RemoteOpen.expirePartialTransfers`
- Servers (engine): `RemoteTransferEngine.uploadFile`, `RemoteTransferEngine.collectUploads`,
  `RemoteTransferEngine.downloadItem`, `RemoteTransferEngine.keepDownloadedPart`, `RemoteTransferEngine.downloadDirectory`, `RemoteTransferEngine.collectDownloads`,
  `RemoteTransferEngine.completeFolder`, `RemoteTransferEngine.keepServerDate`,
  `RemoteTransferEngine.deleteItem`, `RemoteTransferEngine.deleteTree`
- Servers (protocol adapters): `SFTPProvider.download`, `SFTPProvider.upload`, `SFTPProvider.makeDirectory`,
  `SFTPProvider.rename`, `SFTPProvider.setPermissions`, `SFTPProvider.delete`, `FTPProvider.download`, `FTPProvider.upload`,
  `FTPProvider.makeDirectory`, `FTPProvider.rename`, `FTPProvider.delete`, `WebDAVProvider.download`,
  `WebDAVProvider.upload`, `WebDAVProvider.makeDirectory`, `WebDAVProvider.rename`, `WebDAVProvider.delete`
- Own stores: `TempJournal.default`, `TempJournal.save`, `TempJournal.sweep`, `TrustedHosts.load`, `TrustedHosts.save`,
  `TrashLedger.init`, `TrashLedger.save`, `OperationHistory.init`, `OperationHistory.save`, `PartialTransfers.save`,
  `RemoteEdits.save`
- Archives, Trash, tags: `ArchiveTool.extract`, `ArchiveTool.compress`, `ArchiveTool.moveToFreeName`, `ArchiveTool.run`,
  `PutBack.run`, `FileTags.set`

## Not mutated, and why

- `SFTPProvider.setPermissions`: thin adapter (Citadel `setAttributes`) that keeps the special bits; covered by `testChmodKeepsSpecialBits`.
- `RemoteEdits.save`: the app's own list of opened copies in Application Support (atomic write); it never touches user files.
- `UIFeatureSelfTest+New.runNew`, `UIFeatureSelfTest+New.newRemote`, `UIFeatureSelfTest+New.put`: Debug builds only, in a `.test` copy with `OC_UI_SELFTEST=new`; files only in the self-test's data folder and the test server's folder.
- `FileService.createFolder`: `createDirectory(withIntermediateDirectories: false)` cannot replace anything; the name
  check is the same `validate` that `rename-validates-name` mutates.
- `BatchRename.apply`, `AppState.rename`, `AppState.createFolder`, `RootView.body`: hand local work to FileService
  rename / createFolder (mutated or explained above); for servers they refuse an existing name, then call the adapter.
- `FileOperationEngine.trash`, `FileOperationEngine.recycleViaWorkspace`, `FileOperationEngine.trashViaFinder`: the
  real system Trash. Tests never touch it (they inject `Trashing`), so there is nothing a mutation could be caught by;
  callers' use of the Trash is mutated (`replace-goes-to-trash`).
- `RemoteTransferEngine.collectUploads`: creates the remote folders (`makeDirectory` refuses an existing name) and only
  collects the files that `uploadFile` (mutated) then sends.
- `RemoteTransferEngine.downloadDirectory`: removes only a file that failed to download, inside its own temporary
  download folder; the names are mapped by `collectDownloads` (mutated).
- `AppState+RemoteOpen.openRemote`: creates a new, empty folder named after a fresh UUID in the app's Application Support folder (it
  cannot collide with anything); the download itself goes through the engine.
- `AppState+RemoteOpen.remoteOpenFinished`: after a cancelled download only `rmdir` on the copy's own folder, which cannot remove a folder that holds anything; checked by the UI self-test (`OC_UI_SELFTEST=new`).
- `AppState+RemoteOpen.expirePartialTransfers`: removes only unresumed partial downloads older than 7 days whose name
  starts with `.opencommander-tmp-`; the registry is covered by `PartialTransfersTests`.
- `UIFeatureSelfTest.remoteSection`, `UIFeatureSelfTest.visualSection`: Debug builds only, runs only with `OC_UI_SELFTEST=features` and `OC_SFTP_ROOT`;
  writes test files into the test server's temporary folder and the self-test's own data folder.
- `SFTPProvider.download`, `SFTPProvider.upload`, `SFTPProvider.makeDirectory`, `SFTPProvider.rename`,
  `SFTPProvider.delete`, `FTPProvider.download`, `FTPProvider.upload`, `FTPProvider.makeDirectory`,
  `FTPProvider.rename`, `FTPProvider.delete`, `WebDAVProvider.download`, `WebDAVProvider.upload`,
  `WebDAVProvider.makeDirectory`, `WebDAVProvider.rename`, `WebDAVProvider.delete`: thin adapters to Citadel, libcurl
  and URLSession, covered by the integration tests against in-process servers (`OpenCommanderRemoteTests`); the
  safety rules (temporary names, backups, no overwrite, no links) live in `RemoteTransferEngine`, which is mutated.
- `TempJournal.default`, `TempJournal.save`, `TrustedHosts.load`, `TrustedHosts.save`, `TrashLedger.init`, `OperationHistory.init`, `OperationHistory.save`, `PartialTransfers.save`,
  `TrashLedger.save`: OpenCommander's own files in Application Support (atomic writes); they never touch user files.
- `UIFeatureSelfTest.shot`: Debug builds only, runs only with `OC_UI_SELFTEST=features`, writes new PNG screenshots
  into the temporary folder named by `OC_SHOT_DIR`; never part of Release.
- `FileTags.set`: changes only Finder tag metadata (never content), on the user's explicit menu choice;
  `FileTagsTests` checks that toggling adds and removes only that tag.
