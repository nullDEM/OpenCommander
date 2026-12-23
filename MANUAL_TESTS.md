# Manual tests (system dependent)

*(Polish original: [docs/pl/MANUAL_TESTS.md](docs/pl/MANUAL_TESTS.md). Menu and button names are in the Polish UI; English glosses are in parentheses.)*

Run these **only on copies / test folders**, never on important data. The automated tests (`swift test`) cover the logic; this list covers what cannot be checked without a window and the system.

## Preparation
Create a folder `~/OC-test` with subfolders `A` and `B`. Put a few files in `A` (including `raport.xlsx`, a ~1 GB file, a file with an emoji in its name, and a symbolic link made with `ln -s`), and in `B` a file `raport.xlsx` with different content.

## Interface and keyboard
- [ ] Both panels show a folder; clicking a panel makes it active (a bar at the top, the other panel's header dimmed).
- [ ] **Tab** in the table switches the panel; **⌘`** too; Tab in a sheet's text field does **not** switch panels.
- [ ] Arrows, Shift/⌘-click: multi-selection. **Enter** opens a folder / file exactly once.
- [ ] Clicking a column header sorts; the direction arrow is right; the sort order survives an app restart.
- [ ] **⌘↑**, **⌘[**, **⌘]**, **⌘R**, **⇧⌘N**, **⇧⌘.**, **⇧⌘O**, **F2**, **F5**, **F6**, **⌘⌫** work; menu items are greyed out when the action is unavailable (for example with no selection).
- [ ] **Esc** closes sheets (new folder, rename); in a conflict it means "Anuluj operację" (cancel the operation).
- [ ] Focus is visible; check the light and dark theme, a small window (minimum 900 pt) and a large one.
- [ ] VoiceOver reads file names, "symbolic link", the active panel, progress.

## Stage 2A
- [ ] **⌘F** shows the filter bar, typing "zolc" finds "Żółć…"; **Esc** closes and clears it; changing folder clears the filter; copying / Trash acts only on the items visible after the filter.
- [ ] **Space** on a selected file opens Quick Look (arrows switch, Space closes).
- [ ] Right-click on an item outside the selection selects it; menu: Open, **Open with** (list of apps), Reveal in Finder, Copy path, Info, favorites, copy / move, rename, Trash. Right-click on empty space: new folder, refresh, hidden files.
- [ ] **⌘I** opens the info panel (also **when the app starts with the panel open, which used to be a crash source**); it shows type, dates, permissions, the symlink target; "Oblicz rozmiar" (Compute size) for a folder only counts after the click and can be cancelled.
- [ ] **⌘D** adds / removes a folder from favorites; favorites and "Ostatnie" (Recent) in the sidebar survive a restart; a removed favorite folder is greyed out.

## Stage 2B: tabs and workspaces
- [ ] **⌘T** (or the ⊞ button in the header) adds a tab with the same location; the tab bar appears with ≥ 2 tabs; clicking switches; × and **⌘W** close; **⌘W on the last tab of a panel closes the window**; also check that the File menu has no second "Close".
- [ ] Each tab has its own history (back / forward), selection, sort order and filter; after returning to a tab everything is in place.
- [ ] "Open in a new tab" from a folder's context menu; **⇧⌘]** / **⇧⌘[** switch tabs cyclically; the limit of 10 tabs shows a message.
- [ ] Tabs and the active tab survive an app restart; a tab with a deleted folder opens the nearest existing one.
- [ ] **Workspaces:** ⌥⌘S saves (an empty name and **a repeated name are rejected**); choosing from the "Przestrzenie" menu or the sidebar restores both panels' tabs; "Usuń przestrzeń" (delete workspace) works; workspaces survive a restart.

## Stage 2C: dragging and refreshing
- [ ] Dragging a file / selection from one panel to the other: same volume → move, with ⌥ → copy; the operation appears in the queue.
- [ ] Dragging a multi-item selection moves all of them; dragging an unselected row moves only that row.
- [ ] Dropping onto the same folder does nothing; a name conflict shows the dialog.
- [ ] Dragging from Finder into a panel works (usually a copy / move depending on the volume).
- [ ] A file added / removed from Finder or Terminal appears / disappears in the panel within about 0.5 s, without losing the selection.
- [ ] **⌘C / ⌘V** (and ⌥C / ⌥V) in a panel copy the selected files and folders to the clipboard and paste them into the active panel's folder; pasting to and from Finder works; in the filter field ⌘C / ⌘V act on text.
- [ ] Clicking an external drive in the sidebar always opens it in the right panel (and activates it).
- [ ] **⌘F** typing part of a name finds files in subfolders (with the relative path next to the name); Enter / double-click on a result opens the file, and a folder enters it; the button next to the field switches to a plain filter of the current list; changing folder clears the search.

## Stage 3: tools and layout
- [ ] **⇧⌘R** on selected files: the preview updates live; collisions are red and block the button; after running, the new names are selected.
- [ ] **⇧⌘K** with two different folders shows the differences; "Kopiuj zaznaczone →/←" (copy selected) puts them in the queue; identical folders → "Foldery są takie same" (the folders are the same).
- [ ] **Duplicates:** "Szukaj duplikatów" (find duplicates) only works after the click; "Przerwij" (stop) works; selecting all copies in a group is rejected; deleting goes to the Trash.
- [ ] **Divider:** dragging changes the panel widths, you cannot go below about 250 pt, a double-click restores equal widths; start with the info panel open without a crash.
- [ ] **Hiding a panel:** the toolbar toggles and View → "Lewy panel" / "Prawy panel" (⌥⌘← / ⌥⌘→) hide / show a panel and the other one fills the window; the last visible panel cannot be hidden (the toggle is disabled); Tab / ⌘` and compare folders are disabled with one panel; copy / move are disabled; opening a volume from the sidebar goes to the visible panel; the choice survives restarting the app; showing the panel again keeps its tabs and location.
- [ ] Right-click on the table header lets you hide columns (for example "Rodzaj" / Kind): check that the setting works and is remembered.
- [ ] Light and dark themes look right.
- [ ] **Pomoc → Skróty klawiszowe** (Help → Keyboard Shortcuts, ⇧⌘/) opens the list window; check that the listed shortcuts really work.

## Stage 3 of optimisation: fast file list (NSTableView, macOS 15+)
Covered automatically by the UI self-test (`OC_UI_SELFTEST=1`): Tab, arrows, Shift/⌘ selection, clicks, sorting binding, double-click, Return, filter, hiding panels, column menu, context-menu contents. Check by hand:
- [ ] Drag files from one panel to the other (copy; with ⌥ — move), and from Finder into a panel; dragging out to Finder/other apps is not offered.
- [ ] Clicking column headers sorts (first click ascending, second descending); folders stay on top.
- [ ] Right-click on a row, on a row outside the selection and on empty space: the right menu; every action works (Open with, Quick Look, Copy path, Info, rename, Trash).
- [ ] Space opens/closes Quick Look; ⌥C / ⌥V copy and paste files.
- [ ] Column widths, order and visibility (right-click on the header) survive a restart, separately per panel.
- [ ] Type-to-select (typing a name jumps to it); VoiceOver reads rows.
- [ ] View → "Fast file list" off brings back the SwiftUI table; on — the fast list.
- [ ] A 50 000-item folder: no freeze when entering, scrolling or selecting.

## Operations
- [ ] New folder (including a name with `/`, empty, existing → a readable error, no change on disk).
- [ ] Rename; change **only the letter case** (`raport.xlsx` → `Raport.xlsx`).
- [ ] Copy `A→B` with a conflict: **Pomiń** (skip), **Zachowaj obie** (keep both, `… kopia.xlsx`), **Zastąp** (replace; the old one lands in the Trash, check the Trash and "Put Back").
- [ ] "Zastosuj do wszystkich" (apply to all) asks only once. **Esc** / "Anuluj operację" stops everything.
- [ ] Copying within the same folder (both panels on `A`) creates "… kopia"; Move is disabled.
- [ ] Move to the Trash with a confirmation; the item comes back with "Put Back". The app does not empty the Trash.
- [ ] A large file **to another volume** (an external drive / disk image): the byte bar, speed, time and ETA grow smoothly; **Cancel in the middle** → no destination or temporary file, the source untouched.
- [ ] Same volume (APFS): copying is instant (a clone); the bar jumps to the end, which is expected.

## Failures and environment
- [ ] **Force Quit the app in the middle of copying a large file** → after restart a cleanup message; no `.opencommander-tmp-*` is left in the destination folder.
- [ ] Unplug a volume during copying → a readable error, the source untouched.
- [ ] A read-only volume / no permissions (`chmod 000`) → a permissions error, no leftovers.
- [ ] A full disk (a small disk image) → a "Brak miejsca" (no space) message, the source untouched, no temporary file.
- [ ] A folder into its own descendant → refused with a message.
- [ ] Volumes in the sidebar: plug / unplug → the list refreshes; breadcrumbs for `/Volumes/X` start with "X".
- [ ] **Ejecting:** the ⏏ button in the sidebar next to a USB drive / disk image ejects it; Macintosh HD has no button. After ejecting, panels that showed it return to the home folder. ⌘E ejects the active panel's volume.
- [ ] Ejecting a busy volume (a file open in another app) → a message with the reason, the volume stays.
- [ ] Ejecting a volume with a queued copy in progress → refused with a message (cancel the operation first).
- [ ] Desktop / Documents: the system asks for consent (TCC); the app does not require Full Disk Access.

## Stage 4: network connections (on your own test server or the local server from the tests)
Use a server you do not use for anything important (for example `OC_SERVE_SECONDS=600 swift test --filter SFTPIntegrationTests/testServeForManualUI` → `127.0.0.1:2222`, user `ola`). Run the app in a copy with a different bundle identifier.
- [ ] Sidebar → "Połączenia" (Connections) → **＋**: the form shows protocol-dependent fields; FTP and WebDAV over HTTP show a warning and need consent; **Testuj połączenie** (test connection) returns a readable result; a wrong address / port / password gives the right message (DNS, refused, authentication) without the password in the text.
- [ ] The first SFTP connection shows the server, port, key type and fingerprint; "Nie ufaj" (don't trust) aborts and saves nothing; "Zaufaj i połącz" (trust and connect) saves (visible in *Połączenia → Zaufane serwery SSH*); after removing the trust the question comes back.
- [ ] Password: with "Zapamiętaj w Keychain" ticked the next connection does not ask; unticked, it asks after a disconnect; editing a profile with an empty password field does not change the saved password.
- [ ] Clicking a connection opens the start folder in the active panel; breadcrumbs start with the connection name; "up" stops at the server root; back / forward work across local and remote.
- [ ] Both panels on different servers: F5 server→server refuses with a message; local→remote is an upload, remote→local a download; **F6 (move) is disabled** when either panel is remote.
- [ ] Uploading / downloading a folder with files whose names contain spaces, `#`, `%`, Polish characters and emoji; byte progress, speed; **cancelling** in the middle of a large file leaves neither a file nor `.opencommander-tmp-*` on the server.
- [ ] A name conflict during upload: skip / keep both / replace; the "replace" dialog says the server has no Trash; replacing a folder is rejected.
- [ ] **⌘⌫** in a remote panel: a question with the server name, folder and number of items and a note that it is irreversible; after confirming, the items disappear from the server and do not go to the Trash.
- [ ] Disconnecting the server (switching it off, Wi-Fi) during a transfer: the operation ends with an error and a "Ponów nieudane od początku" (retry failed from the beginning) button; after the server is back, retrying works and the next action reconnects.
- [ ] The context menu of a remote item has no "Pokaż w Finderze", Quick Look or favorites; Space does nothing; double-clicking a file explains that it has to be copied.
- [ ] Deleting a profile: a question whether to delete the secrets from the Keychain; after "only the profile" the password stays in the Keychain (Keychain Access → items of the service `org.opencommander.OpenCommander.connections`).

## Features from Strata Files (path, palette, sizes, archives, sync, Trash, tags)
- [ ] **⌘L** or double-click on the path: the field shows the current path; typing gives folder suggestions; ↓ / Tab / Return / Esc behave as described; a wrong path beeps and stays red.
- [ ] **⌘K**: the palette finds commands and folders by a few letters; disabled commands are dimmed; Return runs, Esc closes.
- [ ] **Widok → Rozmiary folderów na żywo** (View → live folder sizes): folder sizes appear in the Size column after a moment; sorting by size includes folders; switching it off clears them; a server panel never measures.
- [ ] **⌥⌘U** disk usage map: clicking a folder goes deeper, "W górę" (up) goes back; the largest-files list reveals a file in the panel.
- [ ] Conflict between two text files: both previews are shown and the diff lists changed lines; images show thumbnails.
- [ ] Copying a large folder: the pause button stops progress (also in the middle of a big file), resume continues; cancel while paused leaves the source intact.
- [ ] ⇧⌘K → sync: the plan shows → / ← / Trash / skipped; mirror mode sends extra items to the Trash, never deletes.
- [ ] Double-click a ZIP: contents are listed; "Rozpakuj tutaj" (extract here) creates a new item with a free name; context menu "Spakuj do ZIP" (compress) creates `name.zip` / `Archiwum.zip`.
- [ ] Sidebar **Kosz** (Trash): an item trashed in OpenCommander can be put back; if the name is taken, nothing is overwritten (needs Full Disk Access to list the Trash).
- [ ] Context menu **Tagi**: a colored dot appears in the list and in Finder; `tag:` in the filter shows tagged items.

## List / icon view, preview, history, search, Terminal, function keys
- [ ] ⌘2 shows thumbnails in the active panel (photos, PDF); click, ⌘-click, ⇧-click, arrows, Return, Space and the context menu work; ⌘1 goes back; the choice survives a restart.
- [ ] F3: the preview pane follows the selection — code is colored, Markdown formatted, photos and PDF shown; F3 again closes it.
- [ ] F4 opens a text file in the default text editor; F7 asks for a new folder name; F8 asks before moving to the Trash (need fn on many Mac keyboards).
- [ ] Filter bar → the document icon searches file contents through Spotlight (only indexed volumes); the sliders menu filters by kind, date and size.
- [ ] ⌘Y lists recent operations with their result; "Show source / target" opens the folder; clearing removes only the history.
- [ ] ⌥⌘T opens the chosen terminal in the folder; "Copy path as" puts the expected text on the clipboard.

## Files from servers, parallel transfers, resume, keys (on your own test server)
Checked automatically only against the in-process SFTP test server (UI self-test) and the protocol tests; these need a real server.
- [ ] Double-click a file on a server: it downloads and opens; after saving, the bar shows "Zmieniono kopię"; **Wyślij na serwer…** names the server and path; the server file changes only after confirming.
- [ ] Change the file on the server in the meantime: sending back warns that the server copy changed; Cancel leaves it untouched.
- [ ] Closing a copy with unsent changes asks first; a closed copy goes to the Trash.
- [ ] Download a folder with many files with *Równoległe transfery* = 3: the server sees up to 3 sessions during the transfer and none after it; with 1 the files go one by one.
- [ ] Unplug the network (or stop the server) in the middle of a large file: the job reports an interruption and offers **Wznów przerwane**; after reconnecting it continues from where it stopped and the result matches the source (compare a checksum by hand).
- [ ] Change the source file before resuming: the transfer starts over instead of continuing.
- [ ] Cancel a transfer: no **Wznów przerwane**, no `.opencommander-tmp-*` left on the server or locally.
- [ ] Log in with an ECDSA key (`ssh-keygen -t ecdsa -b 256/384/521`); an encrypted OpenSSH ECDSA key is refused with a hint.
- [ ] *Importuj zaufanie z known_hosts…* on a copy of your `known_hosts`: hashed lines are listed as skipped; after importing, the first connection to that host does not ask about the key.

## Appearance: themes, size bars, server colors, Dock
- [ ] Menu Motyw (menu bar and toolbar): Automatycznie / Jasny / Ciemny change the whole app, sheets and menus included; Automatycznie follows System Settings; the choice survives a restart.
- [ ] Each accent color (and "as in System Settings" after changing it there) is readable in light and dark: selected row under white text, tabs, active panel ring, progress bars.
- [ ] macOS 26+: Motyw → Szkło (Liquid Glass) switches between glass and flat bars without losing tabs, selection or scroll position; with one panel hidden the other fills the window with the same margins.
- [ ] macOS 26+: with System Settings → Accessibility → Display → Reduce transparency on, the headers and bars stay legible; with Increase contrast on, edges are visible.
- [ ] macOS 14.4–25 (if available): no glass anywhere, bars are solid, and the Szkło item is missing from the Motyw menu.
- [ ] Size bars follow the largest visible item; Widok → Paski rozmiaru turns them off.
- [ ] A long copy shows the speed chart and progress on the Dock icon; the icon returns to normal afterwards.
- [ ] Volumes show used space; below 10% free the bar is orange with "Mało miejsca", below 5% red.
- [ ] Each connection has its color in the sidebar, panel header and tab; it can be changed in the connection form.
- [ ] With System Settings → Accessibility → Reduce motion on, panels and bars appear without animation.

## New features (December 2026)
- [ ] Drag a file and a folder from a server to a Finder window: they are downloaded; cancelling leaves nothing behind.
- [ ] Finder → right-click a folder → Services → *Otwórz w OpenCommanderze* (*Open in OpenCommander*); drop a folder on the Dock icon.
- [ ] Shortcuts app: *Otwórz folder w OpenCommanderze* and *Wykonaj kopię serwera* are listed and work.
- [ ] Notifications: macOS asks for permission once; with the app in the background a long operation, an error and a waiting question each notify.
- [ ] View → Language → English, restart: menus, sheets, file kinds and dates are in English; back to Polish the same way.
- [ ] Permissions on a real SFTP and FTP server; a server without `SITE CHMOD` gives a clear message.
- [ ] Server backup twice on a real server: the second one downloads only changed files, the first stays unchanged.
- [ ] Finish an interrupted folder download from a real server after turning Wi-Fi off and on.
- [ ] Import from FileZilla and from `~/.ssh/config`: no password is imported; duplicates are marked.
