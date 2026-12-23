# OpenCommander

A native, dual-pane file manager for macOS. Local folders and **SFTP**, **FTP**, **FTPS** and
**WebDAV** servers side by side in the same two panels. Written in Swift with SwiftUI and AppKit.
No Electron, no account, no telemetry: the app only connects to servers you add yourself.

<p align="center">
  <img src="docs/screenshots/dark.png" alt="OpenCommander, graphite theme: a local folder on the left, an SFTP server on the right, a download with a speed chart" width="900"><br>
  <sub>A local folder next to an SFTP server, with a download running (graphite theme).</sub><br><br>
  <img src="docs/screenshots/light.png" alt="OpenCommander, light theme, two local folders with size bars" width="900"><br>
  <sub>Live folder sizes and size bars (light theme).</sub>
</p>

> The user interface is in Polish and English (View → Language, or your macOS language). A Polish version of this README is in
> [docs/README.pl.md](docs/README.pl.md).

## Status
Early version **0.1**. The file logic is covered by automated tests (SwiftPM, temporary
directories only; network protocols are tested against local servers started inside the test
process), but **the interface is checked by hand**: the checklist is in
[MANUAL_TESTS.md](MANUAL_TESTS.md). Expect bugs and report them through Issues.

The app is **not notarized** or signed with a developer certificate, so build it from source
(below). It runs without the App Sandbox and without Full Disk Access (rationale in
[ARCHITECTURE.md](ARCHITECTURE.md)).

Some files are protected by macOS (for example ones received in Messages or AirDrop) and cannot be
moved to the Trash by an app without Full Disk Access. In that case OpenCommander asks Finder to do it
(Automation consent, local volumes only); you can also grant Full Disk Access yourself.

## What's new (December 2026)
- **More for servers:** compare a folder with a server and send only the changes, one-click server backups, finishing
  an interrupted folder download, a skip list, a speed limit, permissions (chmod), cleaning up leftovers, import from
  FileZilla and `~/.ssh/config`, dragging files from a server to Finder.
- **Every day:** undo for renames and moves (⌘Z), selecting by pattern, SHA-256 checksums, notifications, file type
  colors, list density, a Finder service, Shortcuts actions and an English interface.
- **Servers:** open and edit files straight from a server and send them back after a confirmation, parallel
  transfers, resuming interrupted files, ECDSA keys, trust import from `known_hosts`.
- **Looking at files:** icon view with thumbnails, live preview pane (F3), live folder sizes, disk usage map.
- **Working with files:** archives, folder synchronization, conflict preview with text differences, pausing copies,
  Put Back from the Trash, Finder tags, operation history.
- **Getting around:** typed paths with suggestions (⌘L), command palette (⌘K), content and metadata search,
  function keys F2–F8, Terminal in the folder.
- **Look:** themes that follow the macOS appearance settings (light/dark and the accent color) and **Liquid Glass** (macOS 26 and later), size bars, short animations, a transfer speed chart, Dock progress, volume usage,
  server colors.

## Screenshots
<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/screenshots/icons-preview.png" alt="Icon view with photo thumbnails and the preview pane"><br><sub><b>Icon view and live preview</b> (⌘2, F3), purple accent</sub></td>
    <td width="50%" valign="top"><img src="docs/screenshots/code-preview.png" alt="Swift file shown with syntax colors in the preview pane"><br><sub><b>Code preview</b> with syntax colors, size bars in the list</sub></td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/screenshots/disk-usage.png" alt="Disk usage treemap with a list of the largest files"><br><sub><b>Disk usage map</b> (⌥⌘U) with the largest files</sub></td>
    <td width="50%" valign="top"><img src="docs/screenshots/compare-sync.png" alt="Folder comparison with the synchronization plan"><br><sub><b>Compare and sync folders</b> (⇧⌘K) with a plan before anything changes</sub></td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/screenshots/conflict.png" alt="Conflict sheet with both versions side by side"><br><sub><b>Conflicts</b>: both versions side by side, text differences, nothing overwritten by default</sub></td>
    <td width="50%" valign="top"><img src="docs/screenshots/archive.png" alt="Contents of a ZIP archive"><br><sub><b>Archives</b> open like folders</sub></td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/screenshots/palette.png" alt="Command palette with commands and shortcuts"><br><sub><b>Command palette</b> (⌘K) for commands and folders</sub></td>
    <td width="50%" valign="top"><img src="docs/screenshots/connection.png" alt="Connection form with a color picker"><br><sub><b>Connections</b> with a color for every server</sub></td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/screenshots/theme-pink.png" alt="Pink accent color, dark appearance, during a download"><br><sub>Dark appearance with the <b>pink</b> accent</sub></td>
    <td width="50%" valign="top"><img src="docs/screenshots/theme-green.png" alt="Green accent color, light appearance, during a download"><br><sub>Light appearance with the <b>green</b> accent</sub></td>
  </tr>
</table>

## Themes and Liquid Glass
The theme is what you already know from **System Settings → Appearance**, with its own menu (**Motyw**, in the menu bar and the toolbar):
- **Appearance:** *Automatycznie* (follows macOS, including the switch at night), *Jasny* or *Ciemny*.
- **Accent color:** the same ones macOS offers: blue, purple, pink, red, orange, yellow, green and graphite, or "as in System Settings".

Everything else (windows, sidebar, toolbar, cards, sheets, menus) uses system colors, so the app looks like any native one.

<p align="center">
  <img src="docs/screenshots/themes.png" alt="The eight accent colors, alternating light and dark" width="900">
</p>

On **macOS 26 and later** the interface uses **Liquid Glass** (Motyw → Szkło (Liquid Glass), on by default): the sidebar and toolbar are
glass, every panel has a floating glass header with tabs, navigation and the path, the status bar and the function keys are glass, and the file list
sits on an opaque card, so text keeps full contrast. The active panel is marked by an accent ring and a tinted header. With Reduce
Transparency on, macOS makes the glass opaque by itself. On macOS 14.4–25, or with the glass switched off, you get the same look with solid bars.

<sub>The files and servers are made up; the pictures are generated by
[Tools/screenshots](Tools/screenshots/run.sh) from a separate test copy of the app.</sub>

## Features

| Feature | How |
|---|---|
| Two independent panels | Tabs in each panel (⌘T, up to 10), workspaces that save and restore both panels' tabs; either panel can be hidden (⌥⌘← / ⌥⌘→) so the other fills the window |
| Browsing | Multi-select table with sorting, breadcrumbs, history, draggable divider, configurable columns, automatic refresh of the open folder |
| Sidebar | Favorites, places, volumes (with an **eject** button for USB drives, cards and disk images, never the system disk), recent locations, **connections** |
| Search | ⌘F by name in the folder and subfolders (case and diacritics insensitive; `tag:name` filters by Finder tag), Quick Look on Space, info panel (⌘I) with an image / document preview and pixel size |
| List and icon view | ⌘1 / ⌘2 per panel; the icon grid shows Quick Look thumbnails (photos, PDF, video), sizes and tags |
| Live preview | F3: a preview pane next to the panels — text and code with syntax colors, Markdown, photos, PDF, and everything else Quick Look can show |
| Path bar and command palette | ⌘L (or double-click the path) to type a path with folder suggestions (`~/…`, relative, or a favorite's name); ⌘K palette with fuzzy search over menu commands and folders |
| Sizes | Live folder sizes in local panels (View menu, on by default; computed in the background, cancellable, never on servers or network volumes); disk usage map (treemap) with the largest files (⌥⌘U) |
| Copy, move, rename, trash | Operation queue with live progress (bytes, speed, estimated time), pausing and resuming local copies, cancelling even in the middle of a large file; Trash in the sidebar with **Put Back** for items trashed by OpenCommander |
| Conflicts | Skip / keep both / replace; nothing is overwritten by default and replaced local items go to the Trash; the sheet shows both versions side by side and a line diff for text files |
| Archives | Double-click a ZIP / TAR / 7z / RAR… to browse it like a folder; extract or compress to ZIP with the system's `bsdtar` / `ditto` / `zip` (never overwriting, entries cannot escape the target) |
| Finder tags | Colored dots in the list, a Tags menu, `tag:` filter |
| Content and metadata search | In the filter bar: search file contents through the Spotlight index (the app does not read the files itself), and quick filters by kind, modification date and size |
| Undo | ⌘Z takes back a rename or a move on this Mac (last 20, current session) if nothing changed there since; it never overwrites |
| Selecting | By pattern (⇧⌘A, `*.jpg, *.png`), invert (⇧⌘I), all files with the same extension |
| Permissions and checksums | chmod for local files and SFTP / FTP servers, also for whole folders; SHA-256 of selected files and checking against a `.sha256` file |
| Outside the app | "Open in OpenCommander" in Finder's Services menu, Shortcuts actions (open a folder, run a server backup), notifications for long operations, errors and questions when the app is in the background |
| Operation history | ⌘Y: what was copied, moved, trashed, extracted, put back — from where to where, with the result; a record only (undo is ⌘Z, above) |
| Terminal and paths | ⌥⌘T opens Terminal (or iTerm, Ghostty, Warp…) in the folder; "Copy path as" (quoted, `~`, `file://`, name, parent) |
| Appearance | Appearance (automatic, light, dark) and the macOS accent colors (menu Motyw), Liquid Glass on macOS 26+, size bars in the Size column, optional file type colors and three list densities, short animations (off with Reduce Motion), a transfer speed chart, progress on the Dock icon, volume usage in the sidebar, a color for every server |
| Function keys | Total Commander style: F2 rename, F3 preview, F4 edit, F5 copy, F6 move, F7 new folder, F8 Trash, with an optional key bar |
| Clipboard and drag and drop | ⌘C / ⌘V (also with Finder), dragging between panels and from Finder |
| Batch rename | ⇧⌘R with a before → after preview and collision blocking |
| Compare and sync folders | ⇧⌘K by name, size and date, with copying of the differences; synchronization (one-way, both ways, mirror) with a plan preview — replaced or mirrored-away items go to the Trash, ambiguous conflicts are skipped |
| Duplicate finder | By content (SHA-256), only on demand; removal goes to the Trash and always keeps one copy |
| Network connections | SFTP, FTP, FTPS (explicit and implicit TLS) and WebDAV; each panel can show a local folder or a server location |
| Secrets | Passwords and key passphrases only in the Keychain (or in memory for the session), never in settings files or logs |

Full list of shortcuts: **Help → Keyboard Shortcuts** (⇧⌘/) and the table below.

## Network connections
Use the **Connections** section in the sidebar (⌥⌘K opens the connection manager). Copying between a
local panel and a server panel (F5, dragging, ⌘V) is an upload or a download through the normal
operation queue.

**Adding a connection:** sidebar → **＋** next to "Connections" (or the *Połączenia → Nowe połączenie…* menu)
→ pick a protocol, fill in the fields, **Test connection**, **Save**. Clicking a connection in the
sidebar connects and opens its start folder in the active panel.

| | SFTP | FTP | FTPS (explicit / implicit) | WebDAV |
|---|---|---|---|---|
| Encryption | SSH | **none** (needs explicit consent in the profile) | TLS 1.2, certificate and host name verified | HTTPS (HTTP only after explicit consent, with a warning) |
| Login | password, key (Ed25519 / RSA / ECDSA, also with a passphrase — see limitations) | password, anonymous | password, anonymous | password (Basic / Digest), anonymous |
| List, download, upload | ✅ | ✅ (MLSD, LIST as a heuristic fallback) | ✅ | ✅ |
| New folder, rename, delete | ✅ | ✅ | ✅ | ✅ |
| Permissions (chmod) | ✅ | if the server supports `SITE CHMOD` | if the server supports `SITE CHMOD` | ❌ |
| Resuming interrupted transfers (on request, verified) | download + upload | download + upload | download + upload | download only (server must support Range) |
| Parallel transfers inside a folder | separate connections | separate connections | separate connections | shared connection |
| Moving between local and remote | ❌ (copy only) | ❌ | ❌ | ❌ |
| Server to server copy | ❌ | ❌ | ❌ | ❌ |
| Server verification | key fingerprint (asked on first connect, blocked when it changes) | n/a | TLS certificate | TLS certificate |

What this means in practice:
- **Deleting on a server is not the Trash.** The app asks separately and shows the server, folder and
  number of items; it may be irreversible.
- **Nothing is overwritten by default.** Conflicts: skip / keep both / replace (replacing on a server
  overwrites the file without a Trash, and the dialog says so). Replacing a *folder* on a server is blocked.
- Uploads go through a temporary name `.opencommander-tmp-…` and a rename after the size check, so an
  interrupted or cancelled transfer never leaves a file that looks complete. **Retry** restarts the failed
  item from the beginning; nothing is retried automatically.
- **Resume** (*Wznów przerwane* in the operations bar) appears only after a single file was cut off by a lost
  connection or a timeout (not after cancelling or a data error). It continues only if the source still has the
  same size and date and the last up to 64 KiB of the partial copy match the source; otherwise the leftover (our own
  `.opencommander-tmp-…` file) is removed and the file starts over. This is not a full checksum. Unresumed partial
  downloads are removed after 7 days.
- **Finishing a folder download:** when a folder download fails, what arrived stays in "name (niepełne)" ("(incomplete)"
  in English). Right-click it → *Dokończ pobieranie z serwera* fetches only the missing files (name and size are
  compared, not the contents). A file of a different size is left alone and reported.
- **Comparing with a server** (⇧⌘K with a server in one panel) sends or fetches only new and changed files. It compares
  size and date, not contents, and never deletes anything on the server.
- **Server backups** (*Połączenia → Kopie serwera…*): each run makes a new dated folder; unchanged files come from the
  previous backup, so only changes are downloaded. Old backups are never deleted by the app.
- **Skip list and speed limit** (*Połączenia → Ustawienia transferów…*): patterns such as `node_modules` or `*.log` (off by
  default), and one limit shared by all server connections.
- **Two lanes:** a long server transfer does not hold up copying on this Mac, unless both touch the same files.
- Downloaded files keep the server's modification date when the server gives a reliable one.
- **Parallel transfers:** files inside a folder go 1–4 at a time (*Połączenia → Równoległe transfery*, default 3).
  SFTP and FTP open extra connections with the same credentials and close them afterwards; if one cannot connect
  the transfer continues with fewer.
- **Opening a file from a server** (double-click, *Otwórz (pobierz kopię)*, F4 to edit) downloads a working copy
  into a new folder in the app's Application Support and opens it. The list survives a restart. A bar shows changed copies; **Wyślij na serwer…** asks
  first (server, path, a warning when the file on the server changed since the download, no Trash on servers) and
  replaces the server file through the same temporary-name upload. Nothing is sent automatically. Closing a copy
  with unsent changes asks; closed copies go to the Trash.
- The local source is never deleted after an upload. Symbolic links on a server are neither followed nor copied.
- File names coming from a server are untrusted: names with `/`, `..` or control characters are rejected
  (protection against path traversal and FTP command injection).

### Secrets and trust
- **Passwords and key passphrases go only to the Keychain** (generic password, `ThisDeviceOnly`, no iCloud
  sync). The profile store (UserDefaults, JSON) holds configuration and an anonymous secret identifier, never a
  password, passphrase or key contents (for a private key only the file path is stored).
- Untick "remember password in Keychain" and the password lives only in memory until you disconnect or quit.
- When you delete a profile you choose whether to delete its secrets too; a secret shared with another profile
  is never deleted.
- Errors and messages are redacted (passwords, tokens, Authorization/Cookie headers, URLs with credentials,
  PEM key blocks). The app does not write logs to disk.
- **SFTP:** on first connect you see the host, port, key type and SHA256 fingerprint; trust is saved only after
  you accept. **A changed key blocks the connection without asking.** The trusted list (view / remove) is under
  *Połączenia → Zaufane serwery SSH*. It is the app's own file. *Połączenia → Importuj zaufanie z known_hosts…*
  reads a `known_hosts` file (never changes it) and imports chosen keys for concrete host names (Ed25519, RSA,
  ECDSA); hashed names, patterns, `@cert-authority` and `@revoked` lines are skipped and listed. An imported key
  never replaces a different trusted key of the same type.
- **FTPS:** there is no "accept everything": an untrusted or mismatching certificate ends the connection, and a
  server without TLS never makes the app silently fall back to plain FTP (the password is not sent). **WebDAV:**
  no redirects to another host, no HTTPS to HTTP downgrade, credentials only to the host of the base address.

### Limitations
- Resume inside a file works for single files and is verified by size, date and a 64 KiB overlap, not a full
  checksum. WebDAV cannot resume uploads. SFTP sends data sequentially in 32 KiB chunks per connection, so on
  high-latency links a single file is slower than with the OpenSSH client.
- SFTP keys: Ed25519 and RSA in OpenSSH format (also encrypted), ECDSA P-256/384/521 in OpenSSH format
  (unencrypted only), PEM (SEC1 / PKCS#8) and encrypted PKCS#8 with 3DES. Encrypted OpenSSH ECDSA keys and AES
  PKCS#8 are refused with a hint (macOS cannot decrypt them; convert the key or use Ed25519). The Citadel library
  supports only Ed25519 / ECDSA **host** keys, so servers that offer only RSA/DSA host keys cannot be reached over
  SFTP (use FTPS there). It builds on a fork of `swift-nio-ssh` (see [ARCHITECTURE.md](ARCHITECTURE.md)).
- FTP: without MLSD the times from `LIST` are approximate and unusual list formats are skipped and counted, not
  guessed. One connection, operations run one at a time. File names are UTF-8. FTPS is capped at TLS 1.2
  because many servers (for example ProFTPD) require TLS session reuse on the data channel.
- FTP servers without MLSD give no reliable dates: a server backup then downloads everything, and a comparison goes by size.
- WebDAV: no locking (LOCK), no PROPPATCH and no permissions; a changed speed limit applies to uploads from the next file; with Digest authentication an upload body may be sent twice.
- Remote items have no Quick Look, no "Reveal in Finder" and no favorites; batch rename and
  duplicates work on local folders only. Two servers cannot be compared with each other.
- A remote listing refreshes manually (⌘R) and after the app's own operations; there is no change watcher.
- macOS may ask for local network access when you connect to devices on your LAN.
- If a server drops the connection, the next action reconnects (asking for the password when it is not saved);
  interrupted operations have to be retried by hand.

### Testing with servers (safely)
The automated tests connect **only to servers started inside the test process on 127.0.0.1** (temporary
directories, certificates generated for the test), never to public servers or yours. `swift test` covers SFTP
(password, unknown / changed host key, dropped connection, cancelling, Unicode), WebDAV (207 responses,
namespaces, path prefix, redirects, authentication, invalid certificate), FTP (MLSD / LIST, passive mode,
dropped connection) and explicit / implicit FTPS (certificate and host verification, no downgrade). The explicit
FTPS tests use `python3` and `openssl` from the system and are skipped when they are missing.

To check the interface by hand you can start a local test SFTP server:
`OC_SERVE_SECONDS=300 swift test --filter SFTPIntegrationTests/testServeForManualUI` (listens on
`127.0.0.1:2222`, user `ola`, password from `TestSFTPServer`), and add an SFTP profile for that address in **a copy
of the app with a different bundle identifier** (see [CLAUDE.md](CLAUDE.md)).

### Libraries and licenses
| Component | Used for | License |
|---|---|---|
| [Citadel](https://github.com/orlandos-nl/Citadel) 0.12.1 | SFTP / SSH | MIT |
| [swift-nio-ssh](https://github.com/Wellz26/swift-nio-ssh) 0.3.7 (fork used by Citadel) | SSH | Apache-2.0 |
| swift-nio, swift-log, swift-crypto, swift-asn1, swift-atomics, swift-collections, swift-system (Apple) | transitive dependencies | Apache-2.0 |
| [BigInt](https://github.com/attaswift/BigInt) 5.7.0 | transitive dependency | MIT |
| libcurl (system, `libcurl.4.dylib`) | FTP / FTPS | curl license; a macOS system library, not bundled with the app |
| `URLSession`, `XMLParser`, Keychain, Network.framework | WebDAV, XML, secrets | part of macOS |

Versions are pinned in `Package.swift` (Citadel with `exact`) and `Package.resolved`. SSH, TLS and
cryptography are not implemented in this project.

## Data safety
- Nothing is overwritten by default; deleting a local item from the UI always means the Trash (on a server there
  is a separate, explicit confirmation, see above).
- When moving between volumes the source is removed only after a successful copy; copying a folder into itself is
  blocked; symbolic links are copied as links.
- Temporary files are recorded in a journal: after an interrupted session unfinished copies are cleaned up and
  items interrupted in the middle of a move are **restored**, not deleted.
- Listing never reads file contents, and content hashes are computed only on demand. Live folder sizes read only
  metadata, in the background, on local volumes, and can be turned off in the View menu.
- Renames and final moves use `renamex_np(RENAME_EXCL)`: an item that appears under the target name after the conflict
  check is never replaced.
- Every function that changes files is listed with its tests in [DESTRUCTIVE_ACTIONS.md](DESTRUCTIVE_ACTIONS.md); a test
  fails when one is missing, and mutation tests (`Tools/mutate/mutate.py`) prove the safety tests catch a broken rule.

Details and rules for contributors: [CLAUDE.md](CLAUDE.md).

## Requirements and building
macOS 14.4 or later (Liquid Glass needs macOS 26; minimum window width 900 pt), Xcode 15 or later (developed on Xcode 27 / Swift 6.4).

```bash
# logic tests (SwiftPM)
swift test --scratch-path /tmp/oc-spm

# the app
xcodebuild -project OpenCommander.xcodeproj -scheme OpenCommander \
  -destination 'platform=macOS' -derivedDataPath /tmp/oc-dd build
open /tmp/oc-dd/Build/Products/Debug/OpenCommander.app
```
The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen);
`OpenCommander.xcodeproj` is in the repository, so XcodeGen is not needed for an ordinary build.
If the repository lives in an iCloud-synced folder (for example Documents), code signing may complain about
"detritus": build with `-derivedDataPath` outside that folder, as above.

## Keyboard shortcuts
| Shortcut | Action |
|---|---|
| Tab, ⌘` | switch panel |
| ⌥⌘← / ⌥⌘→ | hide / show the left / right panel (the other one fills the window; one always stays visible) |
| Enter, ⌘↓ | open |
| ⌘↑ / ⌘[ / ⌘] | parent folder / back / forward |
| ⌘R | refresh |
| ⇧⌘N / ⇧⌘O | new folder / choose folder |
| F2 | rename |
| F5 / F6 | copy / move to the other panel |
| ⌘C / ⌘V (also ⌥C / ⌥V) | copy / paste files |
| ⌥⌘C | copy path |
| ⌘Z | undo a rename or move |
| ⇧⌘A / ⇧⌘I | select by pattern / invert the selection |
| ⌘⌫ | move to Trash (with confirmation); on a server, delete after a separate confirmation |
| ⌘E | eject the volume of the active panel |
| ⌥⌘R | reveal in Finder |
| ⌘F | search in the folder and subfolders (Esc closes) |
| Space | Quick Look |
| ⌘I | info panel |
| ⌘L | type a path |
| ⌘1 / ⌘2 | list / icon view |
| F3 / F4 | preview pane / edit in the text editor |
| F7 / F8 | new folder / move to Trash |
| ⌥⌘T | open Terminal in the folder |
| ⌘Y | operation history |
| ⌘K | command palette |
| ⌥⌘U | disk usage map |
| ⇧⌘. | hidden files |
| ⌘D | add / remove the folder from favorites |
| ⌘T / ⌘W | new tab / close tab (the last tab of a panel closes the window) |
| ⇧⌘] / ⇧⌘[ | next / previous tab |
| ⌥⌘S | save workspace |
| ⌥⌘K | connection manager |
| ⇧⌘R | batch rename |
| ⇧⌘K | compare folders |
| ⇧⌘/ | shortcut list |

F keys need Fn or the "Use F1, F2, etc. keys as standard function keys" option; every action is also in the menus.

## Known limitations
- In narrow panels (for example with the info panel open) the "Kind" and "Modified" columns may be clipped:
  change the column visibility with a right click on the table header, or widen the panel by dragging the divider.
- Automatic refresh sees changes directly in the open folder, not in subfolders or file contents.
- Batch rename rejects swaps and chains of names (a→b, b→a) instead of handling them.
- The plan and what is still missing: [ROADMAP.md](ROADMAP.md).

## Contributing
See [CONTRIBUTING.md](CONTRIBUTING.md). File logic must have tests on temporary directories; network
tests only against local servers inside the test process.

## License and credits
MIT, see [LICENSE](LICENSE). Several ideas (bulk listing with `getattrlistbulk`, `RENAME_EXCL` renames, watching a
folder before reading it, path normalization without disk access, the destructive-actions map and mutation tests,
and the features path typing, command palette, disk usage map, conflict preview, pause, sync, archives, Put Back and
tags) come from [Strata Files](https://github.com/cristipufu/strata-files) by Cristian Pufu (MIT); the code is our own.
App icon: [Tools/icon](Tools/icon/README.md) (designed with the
[logo-design](https://github.com/kaankiziltug/logo-design-skill) skill, MIT).
