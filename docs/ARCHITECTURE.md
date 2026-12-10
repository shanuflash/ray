# Architecture

How Ray is built, area by area: what each feature is, which files and types implement it, and the invariants
that are easy to break. `CLAUDE.md` holds the working rules, the build and test commands, the gotchas and the
security checklist. `PLAN.md` holds the roadmap and open decisions. `docs/MISSING.md` lists the gaps against Arc and
Chrome. `docs/RELEASING.md` covers updates, signing and shipping.

Code sections are cited as `` `TypeName` (MARK Section Name) ``, meaning the `// MARK: Section Name` block in the file
that defines the type. Every feature ends with a "Tests:" line: test commands (`RAY_TEST_COMMANDS=1` stdin lines),
state-log keys and `tests/checks.mjs` check names, in that order. "Design" lines name the owner's pick among the
mocks in `docs/mocks/`. Sizes are in points.

## Overview

Ray is two pieces in one process: a native host in Swift and AppKit (`Host/`), and Chromium as an engine framework
(`RayCore`, from Ardia's engine). The host draws all of Ray's UI with AppKit and Core Animation. Chromium draws the
page into views the host places on screen. Hot paths (sidebar, tab rows, window chrome) and Settings are AppKit and
Core Animation, never SwiftUI, and animations run on layers rather than main-thread timers.

- `Bridging.h` exposes the engine's Objective-C API (`engine/raycore/src/ray/core/public/RayCore.h`) to Swift.
- `EngineCalls` calls the engine's exported `ac_*` C functions through `dlsym`: JSON in, JSON out. For example
  `ac_history_query`. Their arguments are in
  `third_party/ardia/engine/chromium/src/chrome/browser/ardia/ac_*.cc`. Secrets go in through
  `EngineCalls.callWithSecret`, which wipes the bytes as soon as the engine has parsed them.
- `EngineEvents` is the one sink for engine events (`downloads.changed` and so on), handed out by topic.
- `BrowserWindowController` owns one window: its tabs, its sidebar state and every overlay. It is the largest file,
  split into `// MARK:` sections that this document cites.
- `PageContainerView` shows one page at a time. Other pages stay attached but hidden, and the container tells Chrome
  about the change with `noteShown(byHost:)`.
- `MainMenu` and `Shortcuts` do key routing. `main.swift` starts the engine and passes its switches.
- `Resources/page_script.js` runs in every frame, and iframes return on its first line. It only says `hello` today.
- The engine delegate's methods are required except the six that fixup 0005 keeps optional. Tab and window delegate
  methods are `@optional`, so a Swift name that is slightly off compiles with a "nearly matches" warning and is
  never called. Ray leaves `tab:shareFromContextMenu:` out for now, so the page menu has no Share items.
- Small shared helpers: `HoverIconButton.make(symbol, label:, size:)` makes every icon button (sidebar, toolbar,
  find bar, downloads) with a tooltip and VoiceOver name. Back and forward are `arrow.left` and `arrow.right` in
  both bars. `Spring` is a `CADisplayLink` spring (see Window and layout).

## Window and layout

### Tab switching

A tab switch never shows a blank frame. The page being left stays on screen until the new page's first frame
arrives. `PageFrameWatch` detects that: Chrome adds a new content layer under the render view when the page's new
compositor delivers one. The new page goes on top (`sortSubviews`) at alpha 0 and turns opaque in the same commit.
The old page is hidden one display frame later. If no frame comes within 0.3 s, the switch completes anyway, and
there is no hold when the window is not on screen.

A page hidden in Ray is hidden to Chrome: `BrowserCompositorMac` drops its compositor at once and builds a new one
on show, so the page shows only its background colour until a new `CALayerHost` arrives. So never hide the page
on screen before its replacement has drawn, and never move a page view out of the tree to reorder it. Use
`sortSubviews`.

Cost: a switch re-shows the sidebar's rows, so symbol images come from `RowSymbols` (one `NSImage` per symbol;
`NSImageView.setImage` sets only a different one). While the dock spring, the width spring or a drag of the
sidebar's edge moves the page card, `PageContainerView.defersHiddenPages` leaves hidden pages at their old size,
because Chrome resizes each page's views in step otherwise. They take the settled size in the next layout, or in
`show` before Chrome is told. Numbers are in `docs/PERFORMANCE.md`.

Tests: `pages.switches` in the state log records each display frame of a switch (`o` old page, `n` new page drawn,
`b` both, `-` blank); checks `switch-no-blank`, `sidebar-motion-cheap`; state log `sidebar.iconSets`,
`pages.hiddenResizes`, `hiddenPagesFit`.

### Springs and layout

`Spring` is a `CADisplayLink` spring. `dockSpring` (⌘S) and `peekSpring` drive `layout()` every frame. Anything that
moves with the sidebar reads `dockSpring.value` in `layout()`. Never switch on `state.sidebarHidden`, which flips
before the animation starts. `Spring.response` and `dampingRatio` (0.26 s, 0.86) are the sidebar's spring, shared by
notes, panels, prompts, the find bar and the command bar. `Spring.caAnimation(keyPath:from:to:)` gives the same
spring as a `CASpringAnimation` for a layer.

Chrome's content layer follows the page by CALayer autoresizing, which rounds each step. Keep page frames on whole
points or the page creeps a little on every ⌘S.

Subview order in the window's root, bottom to top: pages, toolbar, sidebar and floating peek, then panels and
notes. New UI over the page goes below `floating`, so a peeking sidebar covers it.

### Sidebar visibility and peek

A hidden sidebar peeks only at the window's edge: its first 5 pt, or up to 24 pt past it on the same screen while Ray
is active. It stays out until the pointer is 24 pt past its own edge. ⌘S on a peeking sidebar docks it in place
(`dockingFromPeek`, MARK Sidebar visibility). It stays in `floating`, whose card flattens (`FloatingSidebarFrame.flatten`:
inset, corners, edge and shadow go with the dock spring) while the page makes room. It moves into the root when the
spring settles. When the page address bar is beside it, the sidebar's own goes at once and the rows slide up
(`animateNextChange`).

Tests: state log `sidebar.dockFromPeek` (`docking`, `frames`, `leftmost`); checks `peek-dock`, `peek-zones`.

### Sidebar width

Files: `Host/SidebarResize.swift`, `BrowserWindowController+SidebarLayout.swift` (MARK Sidebar width). Design: `docs/mocks/sidebar-resize.html`
(2026-11-12), Arc's look with nothing drawn and Ardia's rubber band.

`SidebarResizeHandle` is an 8 pt strip, 6 pt of the sidebar's gutter and 2 pt of the page's edge, right above the
sidebar in the root. `layoutResizeHandle` keeps it there, under the panels and notes that go over the sidebar. It
is hidden while the sidebar is hidden or sliding. The cursor comes from a cursor rect and a tracking area, since the
page under the outer 2 pt sets its own. Scrolling over it scrolls the list.

`SidebarWidth` allows 240 to 480, with 267 as standard (`SidebarView.width`), always in whole points. The minimum is
240 because the top row's buttons need 234. The page keeps 400, so a narrow window lowers the maximum without
changing the remembered width. Past a limit a drag stretches up to 36 and springs back on `widthSpring`. A double
click goes back to 267. `layout()` reads `sidebarWidth`, and the peeking sidebar and its hold zone read it too.
A peeking sidebar's edge drags as well: the page stays put, and the sidebar stays out while its edge is held
(`isResizingSidebar` in `schedulePeekEnd`). There is no keyboard or VoiceOver resize.

One width serves every window: `RaySettings.sidebarWidth` (Settings.json state `sidebarWidth`, omitted at 267; out of
range is clamped, a non-number is 267). `rememberSidebarWidth` posts `sidebarWidthDidChange` and other windows
follow. Private windows follow and drag but never save.

Tests: `sidebarwidth <n>|drag <dx> [hold]|release|double|sweep <dx> <frames>` (sweep takes a step per display frame
and times each layout); state log `sidebarResize` (`width`, `remembered`, `min`, `max`, `dragging`, `settling`,
`handle`, `steps`, `longestStepMs`, `offGrid`, `sweep`); check `sidebar-resize` (own instances, relaunched).

### Page full screen

`BrowserWindowController` (MARK Page full screen) follows the engine's `window:tab:didChangeFullscreen:` (a video's
button, YouTube's F). While that tab shows, the page fills the window (`pageFillsWindow`): no sidebar, address bar,
resize strip or peek. The window goes full screen if it was not (`fullScreenForPage`) and comes back when the page
leaves. Escape (`preHandleKeyEvent`), a tab switch or leaving the window's full screen ends it. `AppController`'s
key monitor also sends Escape to `exitPageFullscreen(on:)` whatever has focus. Test instances never take the window
full screen.

Tests: state log `pageFullscreen`; check `page-fullscreen`.

### Key routing

`preHandleKeyEvent` runs only Chrome's reserved set (`Shortcuts.isReserved`) before the page: by default ⌘T ⌘W ⌘N ⌘Q
⌘, ⇧⌘T ⇧⌘W ⇧⌘N ⇧⌘[ ⇧⌘] ⌃Tab. It uses the reserved commands' keys as the menu has them now
(`MenuShortcuts.isReserved`), so a key changed in Settings moves with its command. Everything else reaches the page
first. `handleKeyEvent`, called when the page did not use a key, sends it to the main menu. Chrome's window swallows
reserved shortcuts (⌘W with no tab) before the menu sees them, so `AppController` routes `Shortcuts.isReserved` keys
to the main menu from an app-local keyDown monitor. A menu item that `validateMenuItem` disables never fires its
shortcut either. Shifted key equivalents must be uppercase ("C" for ⇧⌘C).

## Sidebar

### Model and persistence

`Host/SidebarModel.swift` holds `SidebarEntry`, `SidebarState` and `SidebarStore`, which saves Sidebar.json.

**Never losing a saved file** (`Host/SavedFile.swift`, check `saved-files`). Sidebar.json and Settings.json are read
once at launch and written whole with `.atomic`, Sidebar.json 0.4 s after a change (and at once on quit or a window
close), Settings.json 0.2 s after. Every list in Sidebar.json decodes one row at a time (`LossyList`): a damaged
entry, a Space without an id or an entry kind a newer version wrote is left out, never the file; when anything is left
out, the whole original is kept as `Sidebar.unreadable-<time>.json`. A file that won't read at all (bad JSON, or no
Space reads) is moved aside under that name and `<name>.backup.json` loads instead, the copy written at each launch
whose file read. If the damaged file can't be moved, that store doesn't save for the session rather than write over
it. The same goes for Settings.json (its keys are already read one by one). A crash loses at most the last 0.4 s.
Folders are `SidebarEntry`s of kind `.folder` in `state.pinned` (nested) or `state.today` (one level). They are kept
in tree order with `parentID` links. `normalizePinned()` and `normalizeToday()` rebuild a valid tree after every
change and on load: a Today folder with no tab goes, as Chrome's group does. Each entry has `color`
(`FolderLook.colors`, Chrome's eight; nil is none, Chrome's grey) and `icon` (`"sf:<symbol>"` or an emoji).

### Row menus

Built at right-click through the rows' and tiles' `menuProvider` (`SidebarView+RowMenus.swift`, MARK Row menus). Actions live in
`BrowserWindowController+SidebarRows.swift` (MARK Row actions, MARK Row menus). Order and words follow Arc.

- Tab: Copy Link (Copy URL's live key, ⇧⌘C by default), Share (`standardShareMenuItem`) | Change Icon…, Rename…,
  Use Page Title (once named), Mute or Unmute (`tab.muted`, greyed while silent), Edit Pinned Page (for favorites,
  Edit Favorite Page: Back to Pinned URL when away, Replace Pinned URL with Current, Edit…) | Duplicate, Add to
  Favorites, Move to | Remove Pin and Close Tab (pinned), Remove from Favorites and Close Tab (favorite), Close Tab
  (Today).
- Folder: Share Folder… (macOS's share picker at the icon) | New Nested Folder… or New Tab in Folder (Today), Copy All
  Links | Change Icon…, Rename…, Colour | Duplicate, Move to | Close Tabs (Today), Delete.
- Move to lists Pinned and Today (unless already at that top level), New Folder (tabs), then each folder it can go
  into. Today's folders take only tabs.
- Change Icon… on a tab or favorite reuses `FolderIconPicker`. The entry's `icon` (`FolderLook.tabIcon`, a template
  symbol or an emoji) replaces its favicon, and the trash button brings the favicon back.
- Duplicate of a live tab goes through the engine's `duplicate(_:profile:foreground:)`, which keeps history. The copy
  sits right after the original and is active. Unloaded tabs and folders (with everything inside,
  `SidebarEntry.duplicate()`) duplicate as unloaded copies.
- Edit… edits the pinned address in the row's rename field. What is typed goes through `AddressInput.url(for:)`, and
  only http(s), chrome and about addresses pin (`isPinnable`). A tab on its pinned page follows the new address.

The row's hover button is Arc's (owner's pick A of `docs/mocks/pinned-row-button.html`, 2026-12-02; Open Arc and Circa
agree): − on a loaded pinned tab or favorite closes it and keeps it, × on a Today tab closes it, × on an unloaded pinned
tab (in a folder too) removes the pin (`.removePinned`, a sidebar edit: ⌘Z brings it back). An unloaded favorite has
none, and a middle click never removes a pin (`SidebarRowView.closeAction(for:)`). Test command `closeclick <id>`
(answers the mark pressed); check `pinned-row-button`.

Leftovers are in `docs/MISSING.md`.

Tests: `rowmenu <id>` (titles: `~` greyed, `[shift+cmd+c]` keys, `a > b|c` submenus), `rowmenu <id> press <title>`
(for example `Move to > Today`), `rowaction mute|topinned|totoday|pinurl <id> [url]`; state log `muted` per entry and
`sharedLinks` (test builds never show the picker); check `row-menus`.

### Tab names

`SidebarEntry.customTitle` (Sidebar.json `customTitle`, optional) is Arc's Rename. `name(from:)` makes it one plain
line of at most 200 characters. `displayTitle` prefers it over `pageTitle`, and page title updates only write
`title`. Rows' and tiles' menus have Rename… (the `.renameFolder` action, for tabs too) and, once named, Use Page
Title. A double click on a tab's title renames it. A favorite's field sits in a lifted row under its tile
(`SidebarView.beginRename`). `BrowserWindowController.setName` (MARK Tab names) commits: empty text, or the page's
own title, clears the name. The command bar, Recently Closed and ⇧⌘T use the custom name, and the bar also finds
tabs by it and by the page's title. Imports keep Arc's and Zen's names as names (`ArcImport.Node.tab`'s `name`).
Never logged in normal runs.

Tests: `rowaction rename <id>`, `rename <id> [text]`, `rowmenu <id>`; state log `customTitle` and `pageTitle` per
entry; check `tab-rename` (restore compares every name after the relaunch).

### Folders and Chrome tab groups

`TabGroupSync` (`Host/TabGroups.swift`) makes Today folders Chrome tab groups, so `chrome.tabGroups` and extensions
(Claude's) drive the same groups. `ac_tabs_watch` starts the engine's `tabs.strip` events: each window's tabs with
their group, and each group's title, colour and collapsed state. They are merged three ways against the last one
seen, so only Chrome's own changes are adopted and a stale event never undoes Ray's. Then `push()` sends what still
differs through `ac_tabs_group` after every `changed()`, on the next run-loop turn. The deferral matters: a change
made from inside Chrome's tab-strip notification, with a tab just inserted, cannot touch the strip, and
`TabStripModel`'s reentrancy CHECK crashed there.

Group ids live per run (`groupToken`) and are never saved. A folder's group holds its open tabs and is made when
one opens. Pin Folder ends the group (`release`), since Chrome never groups a pinned tab. Unpin Folder makes one
again, folding in nested folders. A tab opened from a tab in a Today folder joins it. Today folders are Chrome
groups only on the default profile (`TabGroupSync.today(of:)`).

`FolderIconView` (`Host/FolderIcon.swift`) is the folder icon in layers, 20 × 18 with a 9.5 bold glyph: a back with
its tab, two sheets, and a front flap carrying the glyph. The sheets rise and the flap leans on springs on open,
hover and drop-target states. `FolderIconPicker` (`Host/FolderIconPicker.swift`) is Change Icon…, a `Panels` panel
under the folder's icon (over the sidebar, no arrow): "Icon" with a trash button and 24 filled symbols. A pick
applies and closes it, as do a click elsewhere, Escape and a tab switch. New folders start in the row's rename field
with Done, as tabs do. Delete moves the tabs up a level.

Moves that reshape the list (`SidebarView+FolderMotion.swift`, MARK Folder motion; `animateNextChange`) slide rows from where they
were and drop new ones in. A closed folder takes a drop on most of its row and springs open after 0.6 s of a tab held
over it.

Tests: `rowaction changeicon|pinfolder|unpinfolder|closetabs <id>`, `rowaction color <id> <name|none>`,
`iconpicker pick <sf:name>|clear|close`, `sidebarsnap <path>` (the sidebar from its layers, the panel too); state log
`sidebar.tabGroups` (Chrome's groups as last seen), `sidebar.folderIcons`, `sidebar.iconPicker`,
`sidebar.iconPickerAnimations`, `sidebar.changesAnimated`, and `color`, `icon`, `group` per entry; checks `folders`
(an unpacked extension's service worker drives `chrome.tabGroups`), `folders-relaunch`.

### Multi-select

`SidebarView+RowMenus.swift` (MARK Selection), as Arc's. ⌘-click picks or drops a tab (the active one counts). ⇧-click picks the
shown tabs from the anchor (the last ⌘-click, else the active tab), and ⌘⇧ adds a range. Neither switches tabs.
A plain click ends the selection, but on a selected tab only at the release so the selection can be dragged. Picked
rows take the active highlight. Right-click gives Copy N Links | New Folder with N Tabs, Duplicate N Tabs, Move to |
Close N Tabs (`sidebar(_:perform:onAll:)`). ⌘W closes them all (MARK Closing). ⇧⌘C copies every link, one per line
(`copyLinks`). Dragging one moves them all, the rest right after the held one (`sidebar(_:move:to:)` with a list).
While it's lifted (owner's pick 1 of `docs/mocks/pinned-row-button.html`, Phi's look): the other selected rows leave
the list (`SidebarDrag.followers`; `visibleTree(_:without:hiding:)` skips them but still counts them, so drop indexes
keep meaning the section without the held tab), the gap holds all of them (`gapRows`), and the ghost is a `DragStack`
(`SidebarView+Drag.swift`): the held row, up to two of the others as cards 4 pt apart behind it, and a
`DragCountBadge` in the profile's colour at its top right. On the drop they come out of the stack into their places.
The selection is never saved.

Tests: `rowclick <id> cmd|shift|cmdshift|plain`, `selaction newfolder <id>`, `press|move|release x y`; state log
`sidebar.selection`, `sidebar.drag` (`held`, `followers`, `followersShown`, `cards`, `count`, `gapRows`, `ghost`);
checks `multi-select`, `multi-drag-stack` (a photo with `SNAP_DIR`).

### Sidebar list

A change of active tab scrolls its row into view when it is out of it (`SidebarView`, MARK Active tab in view; 0.22 s,
none with Reduce Motion). A double click on the list's empty space opens a new tab. Follows Arc.

Tests: `sidebarlist scroll <y>|doubleclick`; state log `sidebar.activeInView`, `sidebar.emptyDoubleClicks`; check
`sidebar-follows-active`. Tabs a check opens with `Target.createTarget` land below the active one (the engine names it
the opener), so the newest is the bottom row and already active: the check switches to the top row first.

### Drops from elsewhere

A link dragged from a page, a file from Finder or text from anywhere opens as a tab where it lands, with the gap a
dragged tab opens (a placeholder `SidebarDrag`). `SidebarView+Drag.swift` (MARK Drops from elsewhere) and `BrowserWindowController+SidebarRows.swift`
(MARK Sidebar drops) handle it. Links must be http(s) (`AddressInput.link(fromOtherApp:)`), files go through
`document(fromOtherApp:)`, and text goes through `url(for:)` but only to an http(s) page or a search. At most 20
items. ⌥-drag on a row leaves it and drops a copy with its history (`sidebar(_:duplicate:to:)`).

Drag to peek (`BrowserWindowController+SidebarLayout.swift`, MARK Drag to peek; `SidebarView+Drag.swift`, MARK Drop edge): Ray gets no pointer moves
during a drag. So with the sidebar hidden, `SidebarDropEdge` (the window's left 8 pt, a drop target, only while
hidden and not peeking) brings the sidebar out when such a drag reaches it. The peek stays while the drag is over
the sidebar (`hasExternalDrag`), and the pointer decides after.

Tests: `sidebarlist drop <x> <y> link|text|file <value>`, `release x y opt`, `sidebarlist dragedge`,
`sidebarlist dragto <x> <y>` (the view AppKit's `_hitTest:dragTypes:` gives a drag there, test builds only); state log
`dragPeek`; checks `sidebar-drops`, `drag-to-peek`.

### Sidebar undo

⌘Z, after Circa's `SidebarUndoRouter`. Files: `Host/SidebarUndo.swift`, `BrowserWindowController+TabHistory.swift` (MARK Sidebar undo).
Each organisation edit (pin and unpin, favorites, moves and drags, Move to including a Space, new, nested and
deleted folders, tab and folder names, icons, colours) runs in `sidebarUndo.edit(name, state:)`. It keeps a
`SidebarSnapshot` before and after: every Space's pinned and Today and each profile's favorites, by key, with each
row's place, kind, parent, pinned URL, name, icon and colour. Never the page. Nested calls fold into the outermost,
an edit that changes nothing records nothing, and a new edit clears redo. Names come from `undoName(_:_:)`.

Undo restores the before shape (`SidebarSnapshot.restore`). Rows the edit made go unless live. Rows opened since stay
in place. A pinned row, favorite or folder gone since comes back unloaded with its id (`SidebarEntry.init(…id:)`).
A closed Today tab does not come back, since Recently Closed has it. A Today folder leaving Today is released from
its Chrome group. A list whose Space was deleted since is left as it is. The history is per window, in memory, 100
deep. Closing, Clear Today and duplicates are not edits.

Tests: `sidebarundo clear`; state log `sidebarUndo` (`undo`, `redo`, `steps`) and `undo` (`title`, `enabled`,
`redoTitle`, `redoEnabled`); checks `sidebar-undo`, `spaces` (Move to a Space).

### Closing, Back and recently closed

`BrowserWindowController` (MARK Closing), `BrowserWindowController+TabHistory.swift` (MARK Back and forward). The tab shown after the active one closes is the
one used before it (Ardia PR #416). `successor(closing:)` takes Back's opener first, else the most recently used
awake tab. It never takes a tab closing with it (`closingTogether`). A tab opened behind and never shown
(`SidebarEntry.unseen`, which `lastUsed` ranks last for the command bar) is taken only if nothing else is open. Ties
go to the nearest tab. With no awake tab left (after a relaunch most sleep) it takes a sleeping Today tab, which loads;
with only pinned tabs left nothing is shown (Arc's empty card). `closeByUser` selects the successor before `tab.close()`, because Chrome activates its own
pick (opener or next in its strip) and reports it before `didRemove`. A tab its page or an extension closes keeps
Chrome's pick.

`SidebarEntry.openerID` (never saved) is the tab whose page opened it. Back on such a Today tab with no history of
its own closes it and shows the opener (Ardia's "Close Tab and Go Back", the Back buttons' tooltip, `backCloses`).
Typing an address into it drops the opener. ⌘-click or a middle click on Back or Forward (`HistoryButton.onNewTab`)
opens that page in a background tab. Clear Today (⇧⌘K) keeps the active tab and tabs playing sound. Its tabs share
a `ClosedTab.batch`, which ⇧⌘T and ⌘Z bring back at once; so does a closed selection (`selectionCloseBatches` names
its ⌘Z "Close Tabs"). A Today tab reopens into its folder while that folder is still there. Arc's keys: ⌥⌘↓ and ⌥⌘↑ (hidden aliases of Show Next and
Previous Tab), ⌥⌘V Paste URL as New Tab, ⇧⌥⌘C Copy URL as Markdown.

`ClosedTabs` backs ⇧⌘T and History › Recently Closed (`ClosedTabsMenu.shared` is their menu target, which `BarActions`
also accepts). It records ⌘W, row Close and Clear Today. Normal tabs are tagged with `ac_tab_restore_tag` so
Chrome's tab restore keeps their history, and `ac_tab_restore_take` plus `coreWindow.restoreTab` put them back in
their sidebar place. Private windows keep their own in-memory list.

**Saved history** (`BrowserWindowController+TabHistory.swift` MARK Saved history). `bind` tags every normal tab with
`ac_tab_restore_tag` under its sidebar row's id, so the engine writes its back/forward list to
`<profile>/Ray Tab History/<hex of the key>` 2.5 s after each navigation and at quit, and deletes it when the page or
an extension closes the tab (Ardia's `ArdiaWebView+Transfer.mm`). `load` reads it for a sleeping row
(`savedHistory`: version 1, the saved `url` or `virtualUrl` is the row's page without its fragment, the `generation`
matches `Ray Tab History Cleared`, which clearing history changes) and opens it with `restoreTab`, else `openTab`.
⌘W retags for ⇧⌘T and deletes the row's file, so an unloaded pinned row doesn't wake into old history. Check
`restore-tab-history`.

`UndoCloseTab` (`ClosedTabs.swift`, MARK Undo close tab) is always Edit › Undo's and Redo's target. Outside text, ⌘Z takes the newest of
the window's last sidebar edit, a Clear Today batch and, with Settings › Reopen closed tabs with ⌘Z on, any closed
tab (`ClosedTab.closedAt`, `nextUndo(reopeningClosedTabs:)`), reopening through `ClosedTabsMenu`. ⇧⌘Z redoes edits.
In Ray's text fields, in an editable page element (the page view's `textInputType`, as Ardia reads it), or with
nothing of Ray's to undo, it sends `undo:` or `redo:` down the responder chain. The items' titles name the step
("Undo Pin Tab", "Undo Clear Today", "Redo Move Tab").

Tests: `navhistory press back|forward toolbar|sidebar command|middle`, `key up|down|v`; state log `back` (`enabled`,
`tooltip`, `lastPress`); checks `close-shows-last-used`, `back-closes-link-tab`, `clear-today-keeps-current`,
`arc-keys`, `reopen-closed-tab`, `settings-undo-reopens`, `arc-daily-edges` (a closed selection back with one ⇧⌘T).

### Sound marks

`tabDidChangeAudio` refreshes the entry (MARK Tab sound). A row shows Ardia's 12 pt `speaker.wave.2` or
`speaker.slash` button right after the favicon while the tab is audible (the engine holds it 2 s after sound stops)
or muted. The title and slash move over 18 pt, and a click is the row menu's Mute. A favorite shows an 8 pt filled
speaker in its bottom right, with no click (`SidebarView.sound(for:)`).

Tests: `soundclick <id>`; state log `sidebarFrames.sounds`, `audible` per entry; check `tab-sound` (muting only: test
instances run with `--mute-audio`, so no page is ever audible there).

### Tile selection and pixel alignment

`Host/TileSelection.swift`, from Ardia's `DockSelection` (Apache-2.0): a selected favorite gets a 3 pt ring and a
22 % wash, both the tile's favicon blurred (`BlurredIcon`, cached per image; `TileSelectionLayer`). The globe gets
none. Favorite icons are 16.

Sidebar icons (rows, tiles, folder icons, drop hints) go through `PixelGrid.align`: whole device pixels for the
window's scale. A 41 pt row's half-point middle smeared favicons on a 1x monitor. They lay out again when the
backing changes.

Tests: `pixelscale 1|2|off`; state log `sidebarFrames.tileRing`, `sidebarFrames.iconsOffGrid`; checks `tile-hover`,
`icons-on-pixels`.

### Tab switcher

Arc's ⌃Tab switcher (`Host/TabSwitcher.swift`, `BrowserWindowController+TabHistory.swift` MARK Tab switcher). Sizes are from Cra's
measurements of Arc 1.170 and the owner's recording. Design: look B of the mocks (2026-11-04).

With `recentTabCycling` on, ⌃Tab opens a walk over the 5 most recent tabs (current first, as many as fit the
window), starting on card 1 (⌃⇧Tab: the last). `switcherOrder` follows Ardia's `recentTabIds`: a tab opened behind
and never shown comes right after its opener, newest first, so one ⌃Tab after a ⌘-click goes to it. The panel
(`TabSwitcherView`, on `SurfaceBackdrop`) has 22 pt corners and 180×158 cards on a 182 pitch, with 158×105 pictures.
The selected card takes `SelectedRow`'s wash. It shows after 0.15 s, centred on the whole window, below `floating`,
with no animation. A quick tap switches with no panel.

Tab, ⇧Tab and the arrows move and wrap. The pointer picks a card once it has moved since the panel showed.
Releasing Control (the `flagsChanged` monitor's `endTabCycle`), Return or a click switch through `select`. Escape,
a click outside, any other key, another switch or the window resigning cancel. ⌃W (Arc's, after Circa's) closes the
chosen card's tab through `closeByUser`, so it lands in Recently Closed. Its card leaves and the walk goes on from
the next one. With no card left the walk ends, and it ends at once if Control is no longer down
(`TabSwitcher.controlIsHeld`, read from the keyboard; test builds' synthetic keys hold it until `key ctrlup`). A tab
closed otherwise leaves its card (`removed`). The page never changes during the walk.

One press can arrive by the switcher's key monitor, the menu's ⌃Tab and Chrome's redispatch of an unused key, so
`tabPressed` moves once per event timestamp. With the setting off, ⌃Tab walks the sidebar at once (`cycleTab`).

`TabPictures`: the tab being left is pictured in `select`, and the current one when a walk starts (engine
`copyPicture`; only a shown page has a surface). Pictures are scaled to 316×210 px from the top of the page. Tabs
never shown this run get Arc's empty card. A tab is copied once however many callers ask (a switch from Ray's own
command reaches `select` twice; it waits 2 s before asking again). The page's bitmap is fitted to the card off the
main thread, on a utility queue, in the page's own colour space: converting every pixel to sRGB was two thirds of
10 ms, and the full-size picture on the main thread was half of a tab switch's CPU. A picture lives only while its
tab is open (`drop` in `didRemove`, and a copy that arrives after the tab closed is refused).

Tests: `key ctrltap`, `key left|right|return`, `key w ctrl keywin` (⌃W), `tabswitcher hover|click <n>`; state log
`tabSwitcher` (`open`, `shown`, `items`, `titles`, `pictures`, `index`, `style`, `closed`, `last` with `how`,
`chosen`, `closed`), `tabSwitcher.pictureCopies`, `tabPictures`, `recentOrder`; checks `tab-switcher` (photos with
`SNAP_DIR`), `settings-recent-tab-cycling`, `tab-pictures-dropped`.

## Spaces and profiles

### Spaces

Files: `Host/Spaces.swift`, `Host/SpaceSlide.swift`, `Host/SpaceCreate.swift`, `Host/SpaceEditor.swift`,
`BrowserWindowController+Spaces.swift` (MARK Spaces and the sections after it), `SidebarView+Spaces.swift` (MARK Spaces). Design: picks 1A, 2C,
4B and 5A of `docs/mocks/spaces.html` (2026-11-24), and `docs/mocks/spaces-create.html`.

**Model.** `SidebarState.spaces` is never empty (Sidebar.json `spaces`; a file from before Spaces loads as one
"Personal") and `currentSpaceID` names the shown one. `state.pinned`, `today` and `activeEntryID` are the shown
Space's, so code that edits "the sidebar" edits the Space on screen. `allEntries`, `todayFolders`, `allToday` and
`space(of:)` span all of them. Favorites belong to a profile (`defaultFavorites`, `profileFavorites` by directory),
and `state.favorites` is the shown Space's profile's.

A `Space` has a name, an icon (emoji or `sf:`), a `color` (the Window colour: `SpaceLook` washes it over Ray's sidebar
colour and the window's `ThemeBackdropView` cross-fades to it), an `accent` (`ProfileColor.override`, over the
setting's colour while the Space shows; app-wide, so one normal window) and a `profile`. The profile is an engine
profile directory "Space <uuid>", loaded with `loadProfile`. The controller's `profile` is the shown Space's, and
`coreProfile(for:)` opens each entry in its own. `ClosedTab.spaceID` reopens a tab into its Space.

**Switching.** `select` of a tab in another Space enters that Space first (`enterSpace`). Chrome's own activation of
another Space's tab is ignored. A close's successor stays in the Space. ⌘1–9 and ⇧⌘]/[ stay in the Space on screen
(`state.shownEntries`). ⌘W in an empty Space closes nothing while the window has more. A Space with no tab to come
back to shows nothing, never its first pin. Today rows whose tab closes to change profile stay (`keepOnRemove`). A
switch ends a rename (Done) and puts a dragged row back (`endInteractionsForSpaceSwitch`). A tab a page in another
Space opens stays there, unseen, with an "Opened in ‹Space›" note.

**Sidebar.** The Space's name heads its list (`SpaceHeaderView`); with no favorites, a tab dragged over it opens the Add to
Favorites slot (`dropTarget`), since the name took the strip that used to lead there. Its icons sit in the footer (`SpaceDockView`: 26 pt
cells, dots past what fits, hidden with one Space) with a + for New Space. The + is a menu: New Space…, New Folder,
New Tab. Menus: the footer icon's and the name's (Edit Space…, Move Left and Right, New Space…, Delete Space…), Move
to in row menus, and the Spaces menu (⌃1–9, ⌥⌘→ and ⌥⌘←). The command bar's tab rows of another Space say
"Switch to Tab · ‹Space›" (`Suggestions.spaceName`). Each Space keeps its list's scroll for the run
(`SidebarView.spaceScroll`, `SidebarView+Spaces.swift` MARK Scroll per Space), on a switch and a swipe.

**The slide.** A switch, or a two-finger swipe (`SpaceSwipeScrollView` hands a sideways gesture to `spaceSwipe`,
decided at its start), slides two pages side by side: favorites, name and rows together. The leaving page is a
picture cut per row, and the incoming list's own rows move by their frames. A picture of rows made for the switch
came out blank, and AppKit undoes layer transforms. `SpaceSlide.page` pictures the old page from the favorites' and
the list's own layers, with layers added and removed with no implicit fade. The incoming favorites move with the
rows, and the sidebar clips to its bounds so nothing shows over the page. The owner's recording (2026-12-01) shows no
trail and no fade. The motion is `SpaceSlide.response` and `damping`: 0.3 s, critically damped, with the window
colour changing in 0.1 s. A switch during a slide lands it first (`settleSlideNow`), so each switch animates. A
swipe's colour takes each Space's strength and the incoming one's Light or Dark.

**Create and edit.** New Space makes the Space and goes there, and its sidebar shows Arc's "Create a Space" form in
Ray's look (`SpaceCreateView` in `SidebarView.spaceForm`, `Host/SpaceCreate.swift`). Edit Space… is the same form
with Done and Delete Space…. The form has a name with an icon button (`SpaceIconPicker`, a `Panels` panel: Emoji and
Icon, search by Unicode name, category tabs, trash), the Profile pop-up (New Profile… opens `NewProfileCard`), and
Theme (`SpaceThemePanel` beside the sidebar: Light, Auto or Dark as `Space.mode`, applied by `applySpaceMode`; the
Window colour and its `strength`; the Accent), with a live preview. Cancel or Escape removes a new Space, and tabs
opened meanwhile go to Recently Closed. Leaving the Space or deleting it ends the form as Done. Create pops its icon
(`SpacePop`). Settings › Spaces edits with Settings rows (below).

**Delete.** Delete Space… asks (`PanelQuestion`, Delete dead for 0.5 s) and sends its tabs to Recently Closed in one
batch. Live tabs are tagged so ⇧⌘T keeps their history, and the window lands on a loaded neighbour first. Delete is a
sidebar edit: ⌘Z brings the Space back with its pinned and Today rows, unloaded (`SidebarSnapshot.spaces`), and ⇧⌘Z
deletes it again.

**Import.** Each Arc or Zen Space becomes a Space (`ImportedSpace`). Arc's first gradient colour (else its mid tone)
is the Window, the Accent stays the profile's colour, and named icons map through `ArcIconNames` (Open Arc's table).
A Space of the same name is joined, and a fresh Ray's empty Personal takes the first. Little Ray's ▾ has Open in
‹Space›.

Tests: `space switch|click|next|previous|new|delete|deletenow|swipe <dx> [steps] [hold]|state`,
`space editor name|icon|window|accent|custom|profile|iconpicker|theme|newprofile|closepanel|confirm|question|move`,
`littleray openinspace <n>`; state log `sidebar.spaces`, `blankBands`, `settledEarly`, `offSpaceOpens`,
`littleRays[].openInSpaces`; checks `spaces`, `spaces-migrate`, `space-background-open`.

### Profiles

Files: `ProfileInfo` in `Host/Spaces.swift`, `BrowserWindowController+Spaces.swift` (MARK Profiles, MARK Spaces in Settings),
`Host/SettingsSpaces.swift`, `Host/SettingsProfiles.swift`. Design: picks from `docs/mocks/profiles.html` and
pick C of `docs/mocks/settings-spaces.html` (2026-11-25).

`SidebarState.profiles` (Sidebar.json `profiles`, Default first) holds each profile's name, colour and `source`
(`"arc:Profile 1"`, so a re-import finds it). `tidyProfiles` keeps one per directory a Space uses.

Settings › Spaces (`SpacesPaneContent`, pane `spaces`; `ray://settings/spaces`, Chrome's `/people`, `/profiles` and
`/manageProfile`; pick B of `docs/mocks/settings-spaces.html`) is `ProfileGroupsView`. Each profile is a group with a
header carrying New Space… (`addSpaceFromSettings(profile:)`) and a ⋯ menu: Rename… (a field at the top of its card),
Colour (presets, and Custom… on the colour pad), Copy to Another Profile… and Delete Profile…. Its Spaces are
`SettingsItemRow`s. A click opens `SpaceSettingsEditor` after the row: name, icon, Window, Accent, Profile (moves
the Space) and Delete Space…, every change through `applyFromSettings`. New Profile… at the end
(`addProfileFromSettings`) makes a profile with a Space.

`deleteProfile` (pick 2A): its Spaces move to Default (`changeProfile`), its favorites go, and the engine deletes its
data (`RayCoreEngine.delete`).

Copy to Another Profile… (`Host/ProfileCopy.swift`, pick A) is a `PanelQuestion` over Settings with To and boxes.
Passwords go through Chrome's export (one re-auth, a 0700 temp file that is overwritten and deleted), then
`ac_passwords_add`. History goes `ac_history_query` then `ac_history_import`. Addresses go through
`ac_autofill_save_address`. Extensions arrive as Web Store pages opened in a Space on the target. Cookies and cards
never copy.

The data panes' profile (pick 3B) is `SettingsDataProfile`: the shown Space's profile until a `ProfileChooserView`
pop-up, the section `<pane>.profile` at each pane's top (hidden with one profile), picks another. `SettingsPages.profile`
and `settingsDataProfile` read it, and each pane reloads on `SettingsDataProfile.didChange`.

Import (pick 4A): an Arc profile other than Default gets a Ray profile of its own (`importProfile`), and `ImportRun`
writes everything into it (`profileDirectory`; its Spaces and favorites in `addImported`). Little Ray opens in the
normal window's current profile. Open in Ray into a Space on another profile opens the page there afresh. The
command bar shows other Spaces' tabs only when typing, one at most, after this Space's tabs, unless it is the
inline-completed lead (`Suggestions.fewerFromOtherSpaces`).

Tests: `spacespane state|pick|new|name|profile|delete|confirm|profileopen|profilerename|profiledelete|dataprofile <n>`
(1-based), `spacespane copy|copyform|copygo`; state log `sidebar.spaces.profiles`, `deletedProfiles`,
`littleRays[].profile`, `commandBar.rows[].space`; checks `profiles`, `import-browser` (Arc's Profile 1).

### Colour pad

`Host/ColorPad.swift` (pick A, 2026-11-25) is Ray's own colour picker: a saturation and brightness pad over a hue
bar, with the hex, in a borderless child window under the + it came from (`ColorPadPopup.show(from:hex:onChange:)`).
A click elsewhere, Escape or Return closes it. Every `SwatchRow` with `onCustomHex` uses it (Space theme, Settings ›
Spaces, Appearance, profile colours, the welcome). Ray never uses macOS's colour window.

Tests: `colorpad hue <h>|pick <s> <b>|close`; state log `sidebar.spaces.colorPad`.

## Command bar and search

### Command bar

Files: `Host/CommandBarView.swift`, `Host/Suggestions.swift`, `Host/BarActions.swift`. Arc's command bar on
`SurfaceBackdrop`, growing in on the panels' spring. ⌘T opens a new tab, and ⌘L or a click on the sidebar's address
opens the current tab's. A second ⌘T or ⌘L closes the bar it opened (`toggles`). The sidebar takes clicks through
the bar (`commandBar(_:passesClickAt:)`), and a tab switch closes it. The bar shows 5 rows and scrolls to 10, with an
overlay scroller. This window's active tab is never offered, nor its page as history. Another tab on the same address
is.

**Rows.**
- The site whose host you typed the start of. The field completes the host inline with the rest selected
  (`CommandBarView.complete`). The site leads as its open tab, else its root page. A whole host completes only for a
  site you use (a tab, or frecency of at least 1.5), else only its registrable domain. That site's other pages step
  aside, and other sites matched by host show once each.
- The typed URL or search: just what you typed, with no engine name.
- Open tabs ("Switch to Tab") and history. The tabs are every sidebar tab (`barTabs`, `BarTab`), sleeping ones
  too, so a pinned tab or one asleep since the relaunch is found as its row and woken by Return, never opened again
  as a Today tab beside it.
- `BarActions`: menu commands read from the main menu (Ray's own items, validated as the menu does). They match by
  word starts of their title or synonyms and show the live key equivalent. An exact name leads unless a host
  autocompletes.
- "Settings: …" rows (`SettingsSearch.barMatches`, matched the same way: each shown setting, section and pane, at
  most 2). They open the Settings window at that row and flash it. One leads only when named in full after
  "settings" with no host, command or page matching.
- Search suggestions last.

**Ranking.** When nothing else leads, a page you go to leads over the typed search, and Enter opens it. That holds
only for a search, from 3 characters, with every word at a word start of its title or address, frecency of at least
1.5, and never a search results page. Frecency is Chromium's HistoryQuick: the last 10 visits, each worth its
recency, plus 1 for an open tab. After that come the typed row, actions, settings, the other pages by match and
frecency, and search suggestions, which fill what is left of the 5 shown rows (2 at most once your rows and the
typed one take 3). When nothing of yours matches they fill all 10.

**Page rows** show the title, then `Suggestions.shortAddress`: the host, "…", and the path's last 16 or so
characters. A long host loses its start instead.

**Keys.** ↑, ↓ and Tab put the row in the field (Chrome's temporary text, `Suggestion.fieldText`): a search puts its
query, a page puts its address (`AddressInput.display`, http(s), chrome and about only). Menu commands, settings and
"Search …" keep what you typed. Back on the first row, or Escape, brings back what you typed, inline completion
too. A second Escape closes. Typing goes on from the field. The pointer picking a row puts the typed text back, and
`typed` stays what you typed meanwhile.

**Empty bar.** With nothing typed, the other tabs come most recently used first (`SidebarEntry.lastUsed`), so ⌘T and
Return goes back to the tab before. ⌘L's bar on the unchanged address shows no rows, and Return reloads
(`commandBarReturnWithoutRow`). ⌘↩ opens the chosen page, or ⌘L's address, in a new tab. ⌥↩ is Return
(`returnPressed`; ⌘↩ reaches the field as `noop:`).

**Per-key cost.** A letter matches most of 20,000 history entries, so `Suggestions.build` does little per key. It
makes a page's row (address shortened, icon) only for the few that are shown (`Page.source`, `Page.row`). It reads
each entry's host, domain and front-page flag once (`HistoryItem.site`, `Suggestions.facts`, cached by address). It
searches plain-ASCII titles and addresses as bytes (`gradeASCII`). It looks up a site's front page only when a host
starts with the typed word. `BarActions.BarName` keeps every command's, setting's and keyword's words once. Numbers
are in `docs/PERFORMANCE.md`.

**Site searches** (Chrome's keyword mode, Arc's Tab to Search). Typing the start of a site search's keyword, its
name or a word of its name ("y", "maps"), or a built-in engine's exact host, shows "Search <site>" and a Tab key at
the field's end (`SearchEngines.offer`, the site you use most first, by `HistoryCache.use(ofHost:)`). `ScopeHint`
draws it, and a click works too. It is hidden while arrowing. Tab, or the exact keyword and a space, scopes the bar
(`CommandBarView.scope`). After the search icon comes Arc's pill in the site's colour, one row filled with it, and no
suggestions are sent. Text on the pill is white unless that is under 3:1 (`CommandBarView.brandInk`). Entering
pulses the bar in that colour: a glow under the panel and a tint over it, 100 ms up and gone in 1.1 s, none with
Reduce Motion. The colour (`scopeFill`) is `SearchScope.brand` (Arc's table), else the site's favicon's main hue
(`IconAccent`, `FaviconCache.accent`), else the profile's, moved by `ProfileColor.legible` to show on the card.
Delete with nothing typed leaves the scope with what you typed back. The field is one line tall, centred on the
icon, as are the chip and hint.

**Preconnect** (`BrowserWindowController+CommandBar.swift`, MARK Preconnect). The top row, when it is a search (the engine's site; Chrome
preconnects only search matches by default), a page, a bookmark or a typed http(s) address, gets `ac_preconnect`
(fixup 0006) once per origin per bar session, never in a private window. DNS, connect and TLS are then done by
Enter. It is off with Preload pages off (fixup 0007 makes that on by default), and the engine replies `started`
false.

Tests: test command `enter cmd`; state log `commandBar.work` (`builds`, `scanned`, `matched`, `rowsMade`, `parses`,
`ms`), `commandBar.lineOffsets`, `commandBar.rows`, `preconnects`; checks `bar-sites`, `settings-bar`,
`bar-fills-rows`, `bar-arrow-fill`, `bar-ranking`, `bar-key-work`, `bar-address-return`, `bar-preconnect`,
`tab-to-search`, `site-search`, `search-engine`, `search-suggestions-off`. The command bar's state has its `scope`
and each search row's `url`.

### Search engines

`Host/SearchEngines.swift` is what the bar searches with. It is Ray's own list: Google, DuckDuckGo, Bing, Brave
Search, Ecosia, Kagi, Startpage and Perplexity (Ardia's minus its regional and AI-chat extras). It is not Chrome's
`TemplateURLService`, which `ac_search_engines_list` only reads, and the bar searches by itself. Pages that search
through Chrome ("Search Google for …") therefore still use Chrome's default.

`siteSearches` are Arc's built-in site searches (YouTube, Wikipedia, GitHub, Google Maps, Drive, Docs and Calendar,
Amazon, Reddit, X, Spotify, Figma and more, from Arc's app) with their brand colours. The user's own with the same
keyword win. `install()` points `AddressInput.searchTemplate` (and so `isSearch`) at the chosen engine. `suggestURL`
is nil with suggestions off, or for an engine without them (Kagi, Perplexity), and `SearchSuggestions` then sends
nothing. `SiteSearch` and `SiteSearchList` are the user's site searches as a setting value (a JSON list;
Settings.json drops bad entries and the text input refuses them). Templates go through
`AddressInput.siteSearchTemplate`: http(s), a host, `%s` outside the host, no credentials, at most 2,048 characters.
Test builds send every engine's suggestions to `RAY_SUGGEST_URL` (`%e` is the engine's id), never the network.

`SettingsSearchPane` (`Host/SettingsSearchPane.swift`; not `SettingsSearch`, the window's search box) is Settings ›
Search, `ray://settings/search`, and Chrome's `/search` and `/searchEngines`. Its catalog entries (`searchEngine`,
`searchSuggestions`, `siteSearches`, with `customTests` samples for `settings-catalog`) live there. The engines are
a list with Make Default, the suggestions are a switch, and the site searches have an editor in the list ("Add…" in
the group header; no sheet or popover). Lists are `.custom` controls that adopt `SettingsWideControl` and sit under
their row's text at full width.

Tests: `searchpane state|default <id>|add|edit <kw>|remove <kw>|fill <json>|save|cancel`; checks `search-engine`,
`site-search`.

## Page toolbar and address display

### Page toolbar

`PageToolbar` is Dia's address bar above the page. The setting is Settings › Show the address bar above the page
(`pageAddressBar`, one value for every window), and View › Show Address Bar on Page flips it. An older Sidebar.json's
`pageToolbar` moves in once. Without the sidebar button (`showSidebarButton` off), back, forward and reload take
its place. Geometry is Ardia's (`third_party/ardia/apps/browser/src/components/ui/theme.ts` `layout`,
`components/toolbar/Toolbar.tsx`): 41 pt tall, buttons centred at 21, 56, 92 and 127, the address from 145. The host
is in medium weight, then path and query in grey (View › Show Full Address, the same setting as Settings › Minimal
URL, inverted; minimal shows them on hover). The sidebar, back, forward and reload buttons ride the sidebar's dock
spring in while the sidebar is hidden.

Its sliders button opens `SiteControls` (a `Panels` panel): quick actions, extension tiles, the site's permissions
(`ac_site_settings_*`, keyed by the tab's `committedOrigin`), the connection state and a "…" page (Site Settings,
Reset Permissions, Clear Site Data, Developer Tools; `PanelKit` rows, back to the first page) in the same panel.
The sliders button is in the sidebar's address field too while the page address bar is off.

Performance: the page address field's label is as wide as its text when that fits, and its host width is measured
once per address, not per frame (CoreText was a quarter of a ⌘S frame). The label is 4 pt past its own size,
which fixes the medium host's last glyph being cut ("beam.shanu.d…"). `LoadingWash` draws its bitmap only for a
sweep that shows (`washPictures`).

Tests: `toolbarfit <url>`; state log `toolbar.field.clipped`, `siteControls.clearReady`; checks `address-not-clipped`,
`sidebar-motion-cheap`.

### Address display and connection icon

`AddressInput.addressParts(for:)` gives lead, host and trail, with the fragment kept and the path percent-encoded.
`unwrapped` and `innerURL(of:)` handle `view-source:`, `blob:` and `filesystem:` one level deep, like Chrome, and the
security icon judges the inner URL. Hosts show as punycode until Ray has an IDN spoof checker (Ardia's `idn.ts`).

`ConnectionLook` (in `AddressInput.swift`) is the security icon for both address fields and the panel's footer. Read
a tab's level with `ConnectionLook.level(tab.securityInfo)`, never `securityInfo["level"]`: the engine calls a
pending https page (no certificate yet) a certificate error, which flashed the broken lock on every new tab
(MISSING #35). The icon shows nothing on dev hosts (localhost, 127/8, ::1, `*.localhost`, `*.test`), a grey open lock
for plain http, and red only for a certificate error on a real site.

Tests: check `address-fragment`, and `pending-security` for the pending state.

### Loading sweep

`LoadSweep` and `LoadingWash` (in `PageToolbar`) draw the address field's loading glow, in Dia's measured shape, one
sweep per main-frame navigation the user started or the page committed (Chrome's frame-level loading and progress
would restart it). A tab the engine hands over already loading (a new tab on an address, a pinned or sleeping tab's
first visit) never reports its load starting, so `catchUp` starts the sweep at its first progress or commit. The
engine reports a URL change only when a navigation finishes, so `showPendingAddress` (after the sweep update) shows a
starting navigation's address, as Chrome's omnibox does. `LoadingTint` uses Dia's measured lilac-to-lavender ramp for
the default colour and builds the same shape around any other.

Tests: checks `load-sweep-once`, `new-tab-sweep`, `pending-address`, `pending-security`.

### Link preview

`Host/LinkPreview.swift`, `BrowserWindowController+Overlays.swift` (MARK Link preview). The hovered link's address
(`tab:didChangeStatusText:`, active tab only) shows in a pill at the page's bottom left. Design: `docs/mocks/tab-details.html`.
Ardia's size: 6 pt in, 22 pt tall, 12 pt text, 8 pt corners and the surfaces' shadow, on `SurfaceBackdrop`.

Timing is Chrome's, as layer animations. It shows after 80 ms (120 ms fade), waits 250 ms after the link is left and
fades over 200 ms, and swaps text in place. It is a third of the page wide, grown to the page's width after 1.6 s on
one link (at once). Moving over a note rides the notes' spring. Text comes from `LinkPreview.parts`
(`AddressInput.addressParts`): the host leads in medium, `user:pass@` is hidden, the path is percent-encoded, and
mailto, tel and sms show whole. `javascript:` and the like show their scheme only. It is cut at 2,048 characters.

The pointer within 20 pt of it (a local mouse-moved monitor, only while it shows) sends it to the bottom right. It
sits on a bottom corner note (`Notes.settledFrame`, the downloads note) instead of under it. It never takes a click,
and a tab switch hides it (`Panels.onTabSwitch`).

Tests: `linkpreview status <url>|clear|pointer <x> <y>|hide`; state log `linkPreview`; check `link-preview` (a real
hover through DevTools).

### Swipe indicator

`Host/SwipeIndicator.swift`, `BrowserWindowController+Overlays.swift` (MARK Swipe indicator). It is the back and forward swipe's
chip, Dia's. Design: pick A of `docs/mocks/swipe-indicator.html`; sizes from Ardia's `SwipeOverlay.tsx`.

It is the panels' frosted surface as a 72 pt circle with a bold chevron at half strength. It slides in from the
page's edge with Chrome's progress and stops 14 pt in. Armed (letting go navigates), it grows to 82 pt on the
sidebar's spring, the chevron goes solid, a white wash appears in light mode, and a `.levelChange` haptic fires.
On release it shrinks and fades if Chrome navigated, else slides back out (1 s deadline). Reduce Motion fades in
place. It sits in a clip view on the page's rect, below `floating`, and a tab switch hides it.

Chrome still recognises the gesture (`HistorySwiper`). `ChromeSwipeHook` wraps `HistoryOverlayController`'s
`showPanelForView:`, `setProgress:finished:` and `dismiss`, and `ChromeRenderWidgetHostViewMacDelegate`'s
`navigateInDirection:onWindow:`, through the Objective-C runtime. It is installed with the first window's indicator
and hides Chrome's half-circle view. If an engine bump renames these methods, Chrome's overlay comes back and
`swipe-indicator` fails.

Tests: `swipe start back|forward|progress <n> [finished]|navigate|dismiss` (Chrome's real overlay on the active tab,
its real delegate navigating), `swipe reducemotion on|off|system`; state log `swipeIndicator` (`target` is the
settled frame, `steps`, `haptics`, `chromeHidden`); check `swipe-indicator`.

### Back and forward lists

`Host/HistoryList.swift`, `BrowserWindowController+TabHistory.swift` (MARK History list). Design: owner's pick of a `Panels` panel.
`HistoryButton.onHistory` (page bar and sidebar back and forward) opens it by right-click, ⌃-click, a 0.5 s hold (its
own tracking loop; a quick click still goes) or a drag down 5 pt. `HistoryButton` is its own class because overriding
`mouseDown` on every `HoverIconButton` changed AppKit's tracking and hung synthetic presses.

The list is the engine's `navigationEntries`, nearest first, at most 12, each a title or the address, with favicons
through `ac_favicons_get`. Then Show Full History with its live key (not in private windows). It is 300 pt wide with
32 pt rows and the profile colour's wash on the lit row. A click goes (`userGoToOffset`, only if the entry still has
that URL), ⌘-click opens an http(s) page in a background tab, and ↑ ↓ ⏎ Escape work. The same button again closes it.

Tests: `navhistory open|press back|forward toolbar|sidebar [click|hold|drag|right|control]`, `navhistory pick <n> [cmd]`,
`navhistory key up|down|return`; state log `historyList`; check `back-forward-list`.

## Overlays

### Surface

`SurfaceBackdrop` (`Host/Surface.swift`) is the look that notes, panels, permission prompts and the downloads panel
share. Settings › Appearance › Panels and notes (`surfaceStyle`, Glass by default; 0.6.0's `noteStyle` loads into it
through `aliases`) picks it. Glass is an `NSVisualEffectView` (`.popover`, within the window) under a wash. Solid is
the card colour (`SurfaceBackdrop.solidFill`, also what accents are measured against). It has a 0.5 pt edge. The
owner view's layer carries the shadow (`SurfaceBackdrop.shadow(on:radius:)`, in its `layout`). It follows the
setting itself.

### Panels

`Panels` (`Host/Panels.swift`) is for anything that opens from a button over the page. There is one per window, and
opening another closes the open one. Open one with
`panels.open(PanelSpec(name:, content:, anchor: PanelAnchor(rect:, below:, trailing:, button:, hold:), closesOn:, origin:, asks:, onClose:))`,
which returns a `PanelHandle` (`show(newContent)`, `contentChanged()`, `close()`).

The content sizes itself (its frame). The panel hangs 6 pt from the anchor rect, which is asked again on every
layout, with its trailing or leading edge on the button's, kept 8 pt inside the window and below `floating`.
`PanelAnchor.align` is leading, centre or trailing. `overSidebar` puts the panel above a peeking sidebar and keeps
the peek out. `onReturn` is Return's answer.

Motion: it grows out of the button (8 pt, 97 % scale about the button's corner) on the sidebar's spring with a
140 ms fade. It reshapes on the spring when its content changes: old content out in 110 ms, new in over 170 ms,
held at the button's corner. It closes in 140 ms toward the button, or in 90 ms when another takes its place.

It closes on a click outside (not on its button), Escape, a tab switch, the window resigning key, or `.otherSite`
(the active tab committing another origin). `asks` never closes on an outside click. Notes under a panel that opens
leave (`Panels.onOpen` calls `notes.dismiss(overlapping:)`).

**Return and waiting, one rule.** A prompt a page brought (permission, extension install, password save, held
download) has no `onReturn`, so Return does nothing to it. A question before something destructive, or that gives
something away, cancels on Return, and its action takes no click for 0.5 s (`SettingsConfirm`, site controls'
Clear). Only the quit and close warnings confirm on Return.

`PanelKit` has `stack`, `header`, `row` (`SettingRow`), `choice` (a ticked list row), `back` and `separator`.
`PanelButton` is 28 pt, primary in the profile colour, destructive in red. `ButtonLook` is the look every button of
Ray's own shares (`PanelButton`, `NoteButton`, `AccentButton`, the welcome's 30 pt `OnboardingButton`): 8 pt corners,
a grey wash or filled, darker under the pointer and pressed, 0.45 when disabled. `PanelQuestion` has a title, an
optional site (full origin), a wrapping message, an optional icon (`tile` puts a symbol on a tile), a
`PanelQuestionAccessory` at full width (the save prompts' well) and "Don't ask again". Its buttons wait each time it
appears. Site controls' pages are "…", a permission's choices (`choices:<type>`) and Clear Site Data's question
(`clearData`). Permission prompts keep their per-tab queue and top-left spot (`PermissionPrompts`) on the same
surface, with `PanelButton`s and the spring.

Tests: state log `panels` (`open` with name, frame, anchor, target size, style; `steps` opened, reshaped, closed;
`lastClosedBy`); check `panels`.

### Notes

`Host/Notes.swift`. Notes are short messages on the page at one of six `NoteSpot`s (corners, top and bottom centre).
There is one note per spot and notes never stack, but notes in different spots show together. Any feature shows one
with `controller.notes.show(Note(text, detail:, icon:, figure:, actions:, spot:, lasts:, key:, asks:))`, which
returns a `NoteHandle` (`update`, `dismiss`). Also `notes.update(key:)`, `dismiss(spot:)` and `dismiss(key:)`. A key
lives in one spot.

A new note in a taken spot reshapes the one there: the box moves on the spring and the words crossfade (120 and
180 ms). A same-shaped update (a download's bytes) changes in place. A `figure` ("110%") rolls only the digits that
changed. A centre note that would meet a corner note moves one row in. Motion is the sidebar's spring (response
0.26, damping 0.86; no bounce, scale or blur): 8 pt in from the spot's edge with a 160 ms fade, and 160 ms out.
Reduce Motion fades only.

`lasts` is `.auto` (2.4 to 6 s by length, 6 s with a button, 1.4 s for a figure), `.seconds` or `.held`. Hovering
holds. `asks` makes the buttons ignore clicks for 0.5 s, and the last one is the primary (profile colour).

Copy: a label of what just happened is Title Case, as in Arc ("Copied Current URL", "Password Saved"). Anything longer
is a sentence in sentence case with no full stop.

Spots in use: top right holds ⇧⌘C's "Copied Current URL" (3 s, Share; the link without tracking parameters,
`AddressInput.withoutTrackers`, Ardia's list, as is Copy URL as Markdown's and Copy Links'), "Opened in Background Tab" (a link the page
opened behind it, key `backgroundTab`) and the zoom level (never when Ray applies the default zoom). It sits below the
find bar while that is open. Bottom left has downloads (progress, then "Downloaded", Show). Bottom has Cast errors.
Top has Cleared Site Data and JumpCloud (key `jumpcloud`, each replacing the last).

Tests: `note show|ask|press|dismiss|hover|progress <spot> …`; state log `notes` (`spots` with text, frame, target
size, style, truncated; `steps` entered, reshaped, rolled, madeWay, left; `pressed`, `tooEarly`, `shift`) and
`noteText` (every shown note's text); check `notes`.

### Permission, password and autofill prompts

`PermissionPrompt` handles site permissions, only over their own tab.

`PasswordPrompts` (`Host/PasswordPrompt.swift`, `BrowserWindowController+Overlays.swift` MARK Password prompts) shows the engine's
`passwordPrompt` as a `Panels` panel at the page's top right (Ardia's spot). There is one per tab. It is put away on
a tab switch or another panel and shown again on return. Escape or a click outside is "not now", the buttons are dead
for 0.5 s, and Return does nothing. "Saved" is a note. The fill dropdown and password generation are Chrome's own
popups. `PromptCardView` in that file is what all the save prompts share: a `PanelQuestion` (icon tile, title over
the full origin, answers) whose accessory is a line, a well or a footnote.

`AutofillPrompts` (`Host/AutofillPrompt.swift`, `BrowserWindowController+Overlays.swift` MARK Autofill prompts) shows the engine's
`autofillPrompt` (`saveAddress`, `updateAddress`, `saveCard`) as the same card in the same spot. It handles local
cards only: the engine skips Payments upload, IBAN and offers. The title, lines and accept label are Chrome's. "Not
Now" is `decline`, and Escape or a click outside is `dismiss`. Chrome closes the prompt when its tab is hidden
(`closed`) and asks again on return. No card number reaches Ray.

Tests: `pwprompt press save|never|notnow|update|nope|close`, `afprompt press accept|decline|close`,
`afprompt has <text>`; state log `passwordPrompt` and `autofillPrompt` (shape only), `autofillSuggestions`; checks
`password-prompt`, `autofill-prompt` (its card form is on the HTTPS fixture).

### Page prompts

`Host/PagePrompts.swift`, `Host/CrashedPage.swift`, `BrowserWindowController+Overlays.swift` (MARK Page prompts). Design: look A of
`docs/mocks/page-prompts.html`.

`PageQuestions` shows the engine's `externalAppRequest` as Ray's "Open “App”?" (the app's icon and name from macOS,
the engine's full origin, "Always allow <origin>" only when the engine allows remembering, Cancel and Open), and
`tabBecameUnresponsive` as "Page not responding" (Wait, and Exit Page in red; Escape is Wait; gone on
`tabBecameResponsive`). Return answers neither. They are `PanelQuestion`s from `questionAnchor`, with buttons dead
for 0.5 s and one per tab, put away by a tab switch or another panel and shown again on return. Another site
cancels a link's. An "always" goes into Chrome's per-origin list, which Settings › Privacy's apps list reads (it
reloads when its window is key). A link no app opens gets a note. Test builds pass the engine
`externalProtocolNoLaunch`, so Ray never opens another app.

`BlockedPopups` shows `didBlockPopup` as a "Pop-up blocked" note. It asks, with the count updating in place. Open
opens them all, and Always Allow goes through `openBlockedPopup(_:always:)` on the first. There is one note per
page, cleared on commit and put away on a tab switch.

`CrashedPages`: `rendererGone` on the active tab shows `CrashedPageView` over the page card (in the root, above
`pages`). It says "This page crashed", or out of memory, or "keeps crashing" within 10 s: a 22 pt medium title, a
13 pt grey line and Reload. Return does nothing. A hidden tab's page reloads when next shown.

Quitting with downloads is `CloseWarnings` (`confirmDownloads`, under Settings › General).

Tests: `pagequestion press <n>|check|escape`, `crashed reload`; state log `pageQuestion`, `pageQuestion.launches`,
`blockedPopups`, `crashedPage`; checks `app-link-prompt`, `popup-blocked`, `crashed-page`, `page-unresponsive` (waits
for the engine's 15 s), `quit-with-downloads`.

### Screen sharing

`Host/ScreenShare.swift`, `Host/SharePicker.swift`, `BrowserWindowController+Overlays.swift` (MARK Screen sharing). Design:
`docs/mocks/screen-share.html`, picker B, note B, marks A.

The page script wraps `getDisplayMedia` in every frame and posts `displayMedia`. It refuses without a click or the
display-capture policy, as Chrome does. `SharePicker` (one per window, one request per tab, put away by a tab switch,
cancelled by another site) shows `SharePickerView` from `questionAnchor`. It offers Tabs, Windows and Screen cards
with pictures, nothing chosen, and the asking frame's full origin. Share is dead for 0.5 s and until a pick, and
Return does nothing. Share calls `RayCoreEngine.allowDesktopCapture` (that source, frame and origin, 15 s) and
answers the frame, which opens it with `getUserMedia`.

Windows are `window:<id>:0`. macOS captures them, Ray's own included. Chrome's picker gave Ray's window as a views
widget with a widget id and captured Chrome's compositor, which never draws Ray, and that is why it failed.
`ShareSources` uses ScreenCaptureKit to list and picture sources, only with Screen Recording permission (else a
line and Open Settings). Test builds fake them (`share permission on|off`).

`ScreenShares` (app-wide) follows the engine's `didChangeMediaAccess` `screen`, with what Ray granted: kind, origin
and the shared tab. Share This Tab Instead (`shareThisTabInstead`) restarts the capture, so an end counts only after
1.5 s. `ChromeShareBar` hides Chrome's floating bar (a borderless views widget at status level on all Spaces) for 4 s
after a window or screen share starts.

`ShareIndicators`: the held `screenShare` note at the top centre (Stop Sharing, Share This Tab, ✕), which gives way
to a panel and comes back when it closes. `SharedPageRing` goes over the shared page card. The rows' share marks
(`SidebarView.share(for:)`) sit in the sound mark's slot, and a click stops the share.

Tests: `share segment|pick <n>`, `share press share|cancel|settings`, `share escape|stop|fakebar|mark <id>`,
`share snap|windowsnap <path>`; state log `screenShare`, `sidebarFrames.shareMarks`; check `screen-share` (pictures
with `SNAP_DIR`).

### Find bar and Library

`FindBar` (⌘F) sits on `SurfaceBackdrop` and drops in on the panels' spring. It starts from the window's last search
(`lastFindText`, selected), and ⌘G or ⇧⌘G with the bar closed opens it and finds that text again (Chrome's). Check
`arc-daily-edges`.

**Library** (`Host/Library.swift`, `BrowserWindowController+Library.swift` MARK Library). Design: owner's picks, 2026-11-27 and
2026-11-28, with the footer's `archivebox` icon picked 2026-12-01. It is Arc's Library spot. One footer button
(with the download ring on it) takes the place Downloads and Bookmarks had, so the Space icons sit centred between
it and the +, each 13 pt in.

The button slides `LibrarySheetView` up out of the footer (look B, part of the sidebar). The sheet is
`SpaceLook.background` edge to edge, with rounded top corners and a hairline (`LibraryTopEdge`), and its bottom
corners tucked behind the footer. `SidebarView.librarySheet` sits in a clipping `LibraryClipView` at `libraryFrame`:
the sidebar's width and a fixed height up to 440, on `librarySpring` both ways, at once with Reduce Motion or off
screen. "Downloads" and "Bookmarks" are words (`LibraryTabButton`) on top, with the tab's button at the right (the
downloads folder, Bookmarks' +). Below is `DownloadsListView` (`showsHeader` off, in a scroll view) or
`BookmarksPanelView` (`inSheet`: its width, exactly the body's height, no title or +). Switching tabs crossfades the
list, and the sheet never changes size.

It closes on the button, on Escape outside a text field, and on a click on the page or the tab list. It keeps a
peeking sidebar out (`libraryOpen`). Closing leaves a peek out while the pointer is on the sidebar
(`pointerHoldsPeek`). Rows and tiles under it do not light up: their hover asks `NSView.isTopmost(at:)`, because a
tracking area fires by geometry alone, and opening the sheet clears any lit one. The button opens Downloads while a
file comes in, else the tab it was on last (`libraryTab`).

Tests: `library toggle|tab downloads|bookmarks`; state log `library` (`open`, `last`, `dockOffset`, `sheet`); check
`library`.

### Downloads

`Downloads` (the Library's Downloads tab, ⇧⌘J as Arc's and Chrome's; ⌥⌘L, Safari's, is a hidden alias) lists downloads over the sidebar and keeps a peeking sidebar out
while open. Cancel, keep, pause, resume and remove go through `ac_downloads_command`. A held dangerous download's
Keep and Discard are `PanelButton`s: Discard leads, Keep is dead for 0.5 s, and Return does nothing. The engine
silently cancels insecure downloads (an HTTPS page linking an HTTP file), and Keep and Discard show only for files
Chrome holds as dangerous. Ardia 0.2.42's "insecure download waits for Keep" is its app UI over the same engine
tree (`ac_downloads_command` `keep` already handles insecure ones), so nothing changes here.

Tests: `dlhold <id>` fakes a held download; state log `downloadAnswer`; check `download-held`.

### Bookmarks

`Host/Bookmarks.swift` is Chrome's bookmark model, the normal profile's (private windows show the same).
`Bookmarks.shared` reads the tree (`ac_bookmarks_tree`, roots "bar" and "other"), changes it with ops
(`ac_bookmarks_apply`: add, update, move, remove; ids are lowercase UUIDs Ray makes) and reloads on
`bookmarks.changed` (`ac_bookmarks_watch`), posting `Bookmarks.didChange`. Only http(s), chrome and about
bookmarks open or pin (`Bookmark.opens`); a bookmarklet stays greyed.

`BookmarksMenu` is the menu bar's Bookmarks menu. Its four commands belong to `AppController`, so Shortcuts and the
bar list them: Bookmark This Tab…, Bookmark All Tabs…, Show Bookmarks (⌥⌘B) and Bookmark Manager
(`chrome://bookmarks`). Then come the bar's bookmarks and Other Bookmarks, with folders as submenus ending in Open
All and Add to Pinned. It is rebuilt only after a change.

`Host/BookmarksPanel.swift` is the Library sheet's Bookmarks tab. Design: pick B of `docs/mocks/bookmarks.html`. It
has a search field that holds the keys (↑ ↓ Return, → and ← open and close folders, Escape clears then closes, so the
spec leaves Escape out of `closesOn`). Rows use Ray's folder icon. A click opens a new Today tab and closes the
sheet, and ⌘-click opens behind. Row menus: Open in New Tab, Copy Link, Add to Pinned, Rename… (in the row), Delete
with an Undo note. Folder menus: Open All (which asks past 15) and Add to Pinned.

`BrowserWindowController+Library.swift` (MARK Bookmarks) has the panel, `bookmarkTab` (a page already bookmarked is revealed, else
added to the bar with its name field open), `bookmarkAllTabs`, `openBookmark(s)` and `pinBookmark` (it skips pages
already pinned or favorites, but not open Today tabs). The command bar's `.bookmark` rows say "Bookmark" on the
right, and a bookmark's frecency lift equals an open tab's. Leftovers: MISSING Known limitations 48.

Tests: `bookmarks open|toggle|search|key|click|press|rename|renameto|add|remove|folder|addtab|tree|menubar|menubarpress|openall`;
state log `bookmarks`; checks `bookmarks`, and `surfaces-snap` photographs the panel.

### Site controls and extensions

`SiteControls` is described under Page toolbar.

`Extensions` shows tiles in site controls, whose sliders button is in the sidebar's address field too while the page
address bar is off. Action popups open in a borderless child window under that button, the way Crest does: rounded,
no arrow, sized by the page. They close on a click elsewhere, Escape, a tab switch, Ray going to the background or
the page closing itself. The install prompt is a `Panels` question that waits 0.5 s, and Return does nothing. A
.crx dropped on a page installs through it (the engine's `ac_extension_drop.mm`), and one that fails says why in a
top note (`engine:extensionInstallFailed:tab:`). Extension action icons can be empty (they load late, or only the
background page sets one), so fall back to the manifest icon from `ac_extensions_list`, as Chrome's toolbar does.

Never host a page in an `NSPopover` or over an opaque view of Ray's. NSPopover is Liquid Glass on macOS 26 and later,
and on macOS 27 it blanks Chrome's content: the popover composites its material with what it hosts, and an opaque
view behind a render view occludes the renderer's remote layer, so an extension popup showed plain white though its
page had drawn (Crest found the same). Popups are a borderless child window with nothing behind the page. Its white
base is the page's own `contentsBackgroundColor`. The owner dislikes popovers for Ray's own UI too, so in-window
panels (downloads, site controls) close on an outside click, Escape and tab switches.

Tests: `crxdrop <path>` (a real AppKit drop on the page's `WebContentsViewCocoa`), `extfailed <message>`; state log
`extensionPopupView`; checks `extensions` (reads its pixels back with `onscreen on`), `extension-crx-drop` (builds a
signed CRX3 itself).

### Page commands

`BrowserWindowController+Page.swift` (MARK Page commands). Print, Save Page As and Task Manager run Chrome's own commands
(`executeChromeCommand`, ids from `chrome_command_ids.h`). View Source opens a `view-source:` tab. History and Clear
Browsing Data open, or switch to, Chrome's pages. Tab-modal dialogs such as print preview are centred on the page
with rounded corners (`engine-ray/fixups/0004`: raycore's `DialogPositionInHostView` and
`chromium-web-dialog-rounded-corners.patch`).

Tests: check `page-commands`.

### Picture in picture

`AutoPictureInPicture` (`Host/AutoPictureInPicture.swift`) backs Settings › Tabs › Automatic Picture in Picture (on by
default, as Arc). It is Chrome's own automatic PiP (`AutoPictureInPictureTabHelper`, with the engine's
host-visibility hook). `RayCoreEngine.setAutoPictureInPicture` sets Chrome's content setting plus the engine's
switch, started from the first window's `observeSettings`.

Chrome learns which page the user sees from `noteShown(byHost:)`. `PageContainerView` notes a page left 0.3 s after
a tab switch. In MARK Window sight (Ardia's `seenByUser`), the shown page of a window that is covered, minimised or
on another Space counts as unseen, never during a full-screen transition or on a locked screen. A test window counts
as seen. main.swift's MARK Picture in picture passes `BrowserInitiatedAutomaticPictureInPicture` (Ardia's flag: any
page's one playing video, not only pages with an `enterpictureinpicture` handler). Chrome's rules stand: https,
playing with sound, or a call on camera or microphone. Chrome closes its own auto PiP when the tab shows again.
`tab(_:didChangePictureInPicture:)` (MARK Picture in picture) logs it.

Tests: `sight hidden|visible|off`; `RAY_FAKE_MEDIA=1` (test builds) gives a hidden instance Chrome's fake camera and
`--ray-background`, under which the engine keeps PiP windows invisible; state log `pictureInPicture` (`steps` with
entry, kind, active, `tabShown`, `auto`; `windowSeen`); check `auto-picture-in-picture` (a call on the HTTPS
fixture: `--mute-audio` keeps the video route from firing).

## Windows besides the main one

### Pop-up windows

`PopupWindow` (`Host/PopupWindow.swift`, `BrowserWindowController+Page.swift` MARK Pop-up windows). A page's sized pop-up (the
engine's `popup` disposition with an opener, as in OAuth sign-ins) gets a small window of its own at the size and
place it asked for (`popupFeatures`, kept on the opener's screen), never a tab. Design: pick B of
`docs/mocks/popup-window.html` (2026-11-23). It has Ray's sidebar colour and one 38 pt row with Ray's
`WindowLights`, the engine's address centred (`PopupAddressView`: a lock for https, Ray's marks otherwise, host
medium, path grey) and Open as Tab (`adoptFromPopup`: a Today tab right after the opener, shown). The page is a
card 6 pt in with 9 pt corners.

Its own `RayCoreWindow` adopts the tab on the next run-loop turn (Ardia's `ArdiaPopupWindow`). A page that closes
itself takes the window, and ⌘W (the page's key or the menu's, `PopupWindow.key`) closes it. Tabs it opens go to
Ray's window (`popupAdoptions` binds them), and pop-ups it opens get windows. It is a child window of the window
that opened it (`.fullScreenAuxiliary`), above it and on its Space, so a full-screen Ray keeps it there instead of
macOS sending it to the desktop's Space.

Tests: `popup opentab|close|snap <path>`; state log `popupWindows` (`child`, `fullScreenAuxiliary`); check
`popup-window`.

### Little Ray

`Host/LittleRay.swift` is Arc's Little Arc as a quick look at a link from another app, not a mini browser (owner
2026-11-24: no ⌥⌘N, back and forward, address field, command bar or site controls). Design: picks A, 1, 2 of
`docs/mocks/little-ray.html`.

It has `PopupWindow`'s look: one 38 pt row in the sidebar colour, `WindowLights`, the engine's address centred in
`PopupAddressView`, Copy Link and `OpenInRayButton` "Open in Ray ⌘O" (with the menu item's live key). The page is a
card 6 pt in. The size is 900×640, then the last size you gave one (Settings.json state `littleRaySize`), at most
80 % of the screen (Ardia's `FitSide`), centred on the pointer's screen, with a 24 pt cascade.

Its own `RayCoreWindow` opens the tab on the normal profile (never private) and is never shown. The page sits in
`LittleRayPanel`, a non-activating `NSPanel` (`.moveToActiveSpace`, `.fullScreenAuxiliary`; `noteShown(byHost:)`
tells Chrome it shows). So it opens on the Space you are on, over another app's full screen too, as Arc's does. An
ordinary `NSWindow` cannot do this: macOS keeps it off another app's full-screen Space (`.canJoinAllSpaces` or not)
and swipes to Ray's own full-screen Space or to the desktop to show it. The engine's window can stay hidden and lend
its tab's view, as extension popups do.

`LinksFromApps.receive` sends links (not files, not the launch's queued ones) there while `littleRayLinks`
(Settings › General › Links, on) is on. File › Open in Ray (⌘O, `openLittleRayInRay`, enabled only while one is key)
moves the live page through `adoptFromPopup` to the top of Today. While a Little Ray or pop-up is key, Reload, Back,
Forward, Zoom and Developer Tools act on its page (`AppController.frontWindowTab`), and Find, Print, Save Page As and
View Source are off, so nothing acts on the main window's tab hidden behind it. ⌘W, an Escape the page did not use
(`handleKeyEvent`) or the close light (`windowShouldClose`) put it in Recently Closed (`ac_tab_restore_tag`, so
⇧⌘T brings back its history). ⇧⌘C while it is key is its Copy Link, with a tick on the button. Tabs its page
opens go to Ray's window, and pop-ups get `PopupWindow`s.

`LinkActivationOrder` (same file, Ardia's): macOS activating Ray for the link raises all its windows. So Ray's other
windows go back under the other app's window that was above each (noted at `willBecomeActive`; hidden until then
when the link came first), and only the Little Ray comes forward. Hidden instances never activate, so this is
checked by hand.

Tests: `littleray open <url>|openinray|close|closelight|escape|copy|snap <path>|size <w> <h>|reset`; state log
`littleRays`, `littleRaySteps`; check `little-ray` (`open-from-other-apps` and `warn-before-quitting` turn the
setting off).

### Links from other apps

`LinksFromApps` makes Ray a web browser to macOS. Info.plist (`build-app.sh`) declares http, https and HTML, XHTML and
PDF documents (`AddressInput.documentTypes`; no `file` scheme), so Ray can be picked as the default browser. Ray
installs its own GetURL and Open Documents Apple Event handlers on `willFinishLaunching`, because AppKit's never
reached the delegate. Links go through `AddressInput.link(fromOtherApp:)` (http(s) only). Files come only from Open
Documents through `document(fromOtherApp:)` (real local files of those types). Each opens as a Today tab in the
normal window, the last one active. Links open in `LittleRay` instead while its setting is on.

The launch's open event, from a link or file that started Ray, is dispatched after `engineDidStart`: the engine's
start runs on the main loop before AppKit's launch finishes. `LinksFromApps` holds the first window until
`didFinishLaunching` (13 ms on a link launch, none otherwise), and a launch by a link opens the links in place of
the start page.

Tests: `appopen link|files|direct`; checks `open-from-other-apps`, `open-from-other-apps-launch` (a cold start through
`open -g -n`, its own data dir).

### JumpCloud relay

`JumpCloudRelay` signs in to JumpCloud Go through Google Chrome (docs/MISSING.md #15: JumpCloud's native helper
serves only browsers on its signature list). It is the setting `jumpCloudRelay` (Settings › Passwords, group
"Signing in", off), read at trigger time.

**Trigger.** `tabDidCommitDocument` of a normal tab whose engine `committedOrigin` is https console, console.eu, sso
or sso.eu `.jumpcloud.com` (no port) with path `/login` (`JumpCloudLogin.match`) starts Ray's own Chrome. A login
page relays unless the tab has reached the console (`/userconsole`) 1.5 s after it commits, which means it is
signed in and JumpCloud's script moves on by itself. A tab that relayed twice in 60 s gets a note on its next login
page and no further relay (a retry relays; a page that keeps coming back stops). With the setting off, a JumpCloud
login page gets a note once per launch ("JumpCloud Go works in Ray: turn it on in Settings") whose button opens
Passwords at the switch. While a relay runs, a held note says "Signing in with JumpCloud Go…", and its result
replaces it.

**Chrome.** `RelayChromeApp` finds `com.google.Chrome` and checks its signature (`identifier "com.google.Chrome" and
anchor apple generic and certificate leaf[subject.OU] = "EQHXZ8M8AV"`, resources not hashed) before every launch.
`RelayChrome` posix_spawns it with only fds 0 to 4: `--user-data-dir=<data>/JumpCloud Relay` (made 0700),
`--remote-debugging-pipe`, `--no-first-run`, `--no-default-browser-check` and `--no-startup-window`, never a port.
CDP runs as NUL-separated JSON on fds 3 and 4. Chrome is reaped on exit, and stopped by `Browser.close`, then SIGTERM,
then SIGKILL. It is never the Keychain and never the user's Chrome profile, and it logs only the result name.

**Headless first.** A relay starts with `--headless=new` (Chrome's new headless is the full browser on that profile,
extensions and native messaging included, with no window and no Dock icon) and `--user-agent=` ordinary Chrome's
reduced UA for the bundle's `CFBundleShortVersionString` (`RelayUserAgent`; no version, no headless). Then it does
`Target.createTarget` about:blank, `Target.attachToTarget` (flat), `Emulation.setUserAgentOverride` with Chrome's own
brand list (no HeadlessChrome), and `Page.navigate` to the console's own `/login` (never the app's SAML or OIDC URL).
It is never activated, so a full-screen Ray keeps its Space and never loses focus.

**Fallback.** If the user is not signed in within `headlessDeadline` (10 s from Chrome's answer), or headless Chrome
quit, lost its page or never answered, it is closed and the relay starts again in a visible Chrome, 440×620 over
Ray's window, brought forward unless Ray's window is full screen. Then a note says "Finish signing in to JumpCloud in
Chrome", and its button (`showChrome`) brings Chrome forward. Deadlines: 15 s for each Chrome's first answer (a
policy may forbid the pipe), and 120 s to sign in overall. One relay runs at a time.

**Result.** A `/userconsole` URL (`Target.targetInfoChanged`) means signed in. Ray calls `Storage.getCookies`, only
jumpcloud.com and subdomains (`isJumpCloudDomain`, dot boundary), runs `ac_site_data_clear` on jumpcloud.com (the
import keeps cookies Ray has), then `ac_cookies_import` through `callWithSecret`. The tab reloads if it is still on
that login page. When signing in for an app (`context=sso|oauth` with `redirectTo`), it goes on as the login page
would after its own sign-in (`JumpCloudLogin.continuation`): `ssoRedirectUrl` https://sso(.eu).jumpcloud.com/ or
`oauthRedirectUrl` …/userconsole/oauth2/, then `redirectTo`, on that host only. The continuation is read from the
address the page committed with, since signed out it can rewrite itself to bare `/login`. The page never forwards a
session it did not make, which is why Ray does this.
Argo CD (Dex's SAML connector) shows why the address at commit can't be trusted: Dex POSTs to
`sso.jumpcloud.com/saml2/<app>`, which 302s to `…/login?context=sso&redirectTo=saml2/<app>?samlToken=…`, and the login
page's own script then rewrites its address to a bare `/login`. If that comes before Ray hears of the commit, neither the
committed address nor `tab.url` has the sign-in, and the relay would reload the signed-in login page, which sends the
tab to the console. `page_script.js` therefore posts `jumpCloudFlow` (the top frame's first `location.href`, only on
jumpcloud.com with `context=` in the query); `JumpCloudRelay.flowReported` keeps it per tab for 5 minutes
(`flowLifetime`) when the engine's origin is a JumpCloud login host and `continuation` accepts it, and `done` uses it
third, after the committed and current addresses. State log `flowReports`.
A step-up with no pending sign-in anywhere goes on to `appPages`, the last non-JumpCloud page the tab committed (Argo CD's
Dex auto-posting SAML page, which Chrome replaces in the history), which restarts the app's sign-in; going back would
land on Argo's own login page, which waits for a click.

A login page for an app that Ray is already signed in for goes to `/userconsole#/` by itself and never on to the app: when
the tab reaches the console within `settleDelay`, `continueSignedIn` loads the same continuation (committed address, else
the page script's report), once per address per `loopWindow`.

After a sign-in goes on to an app, `lastContinued` keeps that address per tab for `flowLifetime`: a step-up relay whose
history holds no pending sign-in (the login page rewrote itself to bare `/login`) goes on to it again, never back to the
page the sign-in started from.

**Step-up.** `/login/stepup` asking for JumpCloud Go (`factors` or `mfaType` with `durt`; an app's policy wants a
fresh check on a session Ray has, which Ray cannot answer) relays too (`Match.stepUp`, also when a signed-in login
page moved on to it by itself before the relay started). Chrome opens the step-up page (only `factors`, `step`,
`mfaType`). After the import the tab goes on to the app's pending sign-in (the committed login page's, else the
nearest console `/login` with one in the tab's history, `JumpCloudLogin.afterStepUp`), else back to the app's own
page before JumpCloud's, else it reloads. Ray comes back to the front only after a relay that brought Chrome
forward.

**Little Ray and pop-ups.** The relay runs for a host, `RelayHost` (a browser window, a `LittleRay` or a `PopupWindow`), not a window controller. A
pop-up (an app's sign-in window) forwards the same two events; its notes show in its opener's window, and Chrome never
comes forward over it when that window is full screen. A
Little Ray's tab lives in its own hidden engine window, so `LittleRay` forwards `tabDidCommitDocument` and the page script's
`jumpCloudFlow` to the relay. It has no Notes: its notes show in `RelayStrip` (`Host/RelayStrip.swift`, docs/mocks/little-ray-relay.html option B), a
band between the header row and the page card that moves the card down on the sidebar's spring (a fade with Reduce Motion),
holds "Signing in with JumpCloud Go…" until the result replaces it, and carries the note's one button (Show Chrome). State
log `littleRays[].relayStrip` (`text`, `shown`, `height`, `button`). A pop-up's notes show in its opener's window. It counts as covering the Space (`relayCoversSpace`), so
Chrome's window is never brought forward over it. The check `jumpcloud-relay` opens one with `littleray open`.

**Set Up…** (Passwords' own row, `SettingsJumpCloud.swift`) opens a visible Chrome on JumpCloud Go's Web Store page.
A relay while it is open uses a window in it. Chrome quits when its last window closes.

Test builds use only `RAY_JUMPCLOUD_RELAY_CHROME` (a stand-in, unchecked; never real Chrome),
`RAY_JUMPCLOUD_RELAY_CHROME_VERSION`, `RAY_JUMPCLOUD_RELAY_DEADLINE` and `RAY_JUMPCLOUD_RELAY_HEADLESS_DEADLINE`.

Tests: `jumpcloud setup|verify <app>|fullscreen on|off|showchrome|opensetting`; state log `jumpCloudRelay` (`mode`,
`lastMode`, `activations`, `fallbacks`, `stepUps`, `backToApp`); check `jumpcloud-relay` (own instance, `MAP
console.jumpcloud.com` to a fixture, `tests/jumpcloud-chrome-standin.mjs` as Chrome).

## Settings

Settings copy is terse (owner, 2026-10-29): a row is its title, with a grey line only to warn or clear up something
unclear, a few words, never menu cross-references. Longer wording goes in `about:` (search only), never on screen.
Pane subtitles are search-only.

### Catalog and values

`SettingsCatalog` holds every setting as one typed entry, `SettingKey<Value>`, a `static let` on `AnySettingKey`
named in its `all` list. An entry has:
- an id, which is also its Settings.json key and the test command's name (a rename goes through `aliases`);
- a default and a `validate` (clamp or refuse);
- a scope (app today; profile and Space later);
- `built`: an unbuilt setting's row shows only in test builds;
- its UI: pane, group, title, detail, search keywords, and a control (toggle; choice as a pop-up; `segmented` for 2
  or 3 options; `picture` options drawn by a view builder; colour; custom);
- `rare`: last in its group, with no "More" line, so every row shows (owner, 2026-11-03).

Values are `SettingValue`s: Bool, Double, Int, String, String?, and `SiteSearchList` (a struct, so another list type
can conform too). A `.custom` control's entry passes `customTests` (samples and refusals) for the check.

The window's rows, its search, the command bar's "Settings: …" rows, `setting <id> <value>`, `settings catalog` and
the state log's `settings` dump are all generated from the catalog. `SettingPane` (same file) lists the panes in
sidebar order with title, subtitle, SF Symbol and sidebar section (top, "Your data", "More"). `isShown` hides a pane
with no shown row and no content of its own, in Ray.app only.

**Adding a setting:** one catalog entry plus its name in `all`. The feature then reads `RaySettings.shared[.id]`, and
`observe(.id)` if it follows changes. The `settings-catalog` check covers it with no check code. Unbuilt rows today
(test builds only): `showClearButton`, `hideAddressBarWhileScrolling`, `sidebarMediaControls`.

`RaySettings` holds the values. `shared[.key]` reads and `set(.key, value)` writes. `apply(key, text)` (`default`
resets any setting) is the one call that both the window's controls and the test command `setting` make.
`observe(.key) { value in … }` and `observe([keys]) { … }` follow changes, on the main thread, once per run-loop
turn, for as long as the returned `SettingsObservation` is kept. An observation that is not kept stops at once.
Observers run on the next turn, not inside `set`, so code that changes a setting and needs the result at once reads
`RaySettings.shared[.key]` itself.

Settings.json in the data dir, next to Sidebar.json, is a dictionary saved 0.2 s after a change and on quit, with
sorted keys; a damaged one is kept aside and its backup loads (`SavedFile`, "Model and persistence"). A missing or invalid value loads as its default, and keys this build does not know are written back as
they were. It also holds Ray's own state as typed fields, not settings: the hosts the user zoomed, `zoomAdopted`, the
Settings window's frame and `onboarded`. Private windows read it and never write to it (their zoomed hosts stay in
memory). Every setting's value is written, so a changed default never reaches an existing profile by itself.
`undoReopensOn` turns "Reopen closed tabs with ⌘Z" on once per profile, since its default went from off to on.

Tests: `setting <id> <value>`, `settings catalog`; state log `settings`; checks `settings-catalog`,
`undo-reopens-default-on`.

### Settings window

Files: `Host/SettingsWindow.swift`, `Host/SettingsPaneView.swift`, `Host/SettingsPanes.swift`,
`Host/SettingsControls.swift`. Direction G (PLAN.md §13). Opened with ⌘, (the pane last shown, else General),
`ray://settings/<pane>`, or a command bar row. Design: owner's pick A of `docs/mocks/settings-look.html`
(2026-11-10), Dia's and Ardia's cards.

**Window.** 880×600, at least 760×480; a saved frame below that opens at the default. Full-size content, with the
traffic lights over a 210 pt sidebar in Ray's sidebar colour. The sidebar has a 28 pt search field, the panes as
30 pt rows 2 pt apart (icon and name; the selected one in `SettingsColors.selectedFill` and `selectedInk`, a wash and
a legible tint of the profile's colour), and "All Chrome Settings…" (chrome://settings) at the bottom as a grey row
(`SettingsLinkRow`).

**Search.** `SettingsSearch`, after Ardia's `searchMatch.ts`, matches titles, details, keywords, groups and pane
names, and replaces the pane list. ↑ ↓ ⏎ and Escape work. Choosing a result opens its pane, scrolls to its row and
flashes it (`SettingsFlash`: 120 ms in, 900 ms held, 700 ms out, on a layer).

**Panes.** `SettingsPaneView` is one pane on the content grey (`SettingsColors.content`): a title (22 pt semibold,
34 pt from the top), an optional call-to-action strip, then groups 24 pt apart. Each group is a 13 pt semibold
header (4 pt in, 7 pt above its card, room for one trailing control) over a card (`SettingsCardBox`:
`SettingsColors.card`, 10 pt corners, a 0.5 pt edge, rows 14 pt in, 44 pt rows split by inset hairlines, rare rows
last). The column is at most 600 wide with 24 pt sides, and scrolls with an overlay scroller. A group's live picture
sits across the top of its card on a band (`SettingsPictureBand`), never beside a row, and a picture choice's row
has no title because its captions say it. An untitled section placed after a group joins that group's card. A
section's view goes on its own card unless it draws its own (`SettingsSection.card` false: the data panes'
`SettingsStack` with `cards`, whose headers sit between their cards).

**Controls** (`SettingsControls`): `RaySwitch`; `RaySegmentedControl` (the chosen side on a raised grey thumb, not
the profile's colour); `PictureChoiceControl` (120×76 pictures, a 2.5 pt ring and a check in the profile's colour);
`SwatchRow` (`compact` on Appearance's row, at its right); `SettingsCallToAction` (General's Make Default; a hidden
one takes no room); `AccentButton`; `LinkButton`.

**Live pictures.** `MiniRayWindow` is a tiny layer-drawn Ray window (sidebar rows, one active or new, the page with
or without its address bar, light or dark). `SettingsLivePicture` uses it on top of Address bar's card (both its
switches) and New tabs', and picture choices use it too.

**Pane content.** `SettingsPanes.swift` defines `SettingsPaneContent` (sections placed top, after a group or
bottom, with search entries; a call to action; header controls; `.custom` controls; live pictures) and the registry
`SettingsPanes.make(_:)`.

**Adding a pane's own UI:** one new file (for example `Host/SettingsPrivacy.swift`), a class conforming to
`SettingsPaneContent`, plus its line in the registry. If it replaces Chrome's page, add its `ray://settings/<pane>`
line in `AddressInput.nativeSettingsPaths`. The window's layout code does not change. `SettingsAbout.swift` is an
example: the version with Check Now beside it while there is an updater, General's same call. It is test command
`settings press aboutCheckNow` and state log `settingsWindow.controls.aboutCheckNow`.

`AddressInput.nativeSettingsPane(for:)` recognises the Appearance address (and Profiles) plus General, Tabs,
Shortcuts, About and Search. Typed or chosen ones open the window and never load, and Chrome's page navigating
itself there goes back. Privacy (Chrome's Site settings), Extensions, Passwords and Autofill are Ray's panes too
(below). Passwords also holds the JumpCloud Go relay's row.

Settings that act elsewhere:
- minimal URL and loading progress: `PageToolbar`, `PageContainerView.showsProgress`;
- new tab position: `insertToday`;
- ⌃Tab in recent order: the tab switcher;
- ⇧⌘C and ⌘S: `MenuShortcuts.defaultKey` drops their key equivalents so the page gets the keys;
- page zoom, light or dark, and scroll bars: `AppLook`;
- the sidebar button: `SidebarView.showsToggle`, `PageToolbarView.showsSidebarButton`;
- faded unloaded tabs: `SidebarView.iconAlpha`;
- the reorder haptic: `retarget` in the sidebar's drag;
- ⌘Z: `UndoCloseTab`.

Tests: `settings open [pane]|close|return|link|press <id> [n]|snap <path>|catalog`, `settings search <text>`,
`settings choose <n>`, `settings key up|down|enter|escape` (the sidebar's search), `settings asapp on|off` (list
panes and rows as Ray.app does: unbuilt rows and empty panes hidden), `tab` and `backspace` (in the field, as the
keys); state log `settingsWindow` (pane, panes listed, rows per pane by id, search results, `flashing`, `lastFlash`,
`flashVisible`, the selected row's colours and contrast, live pictures, `hiddenRows` (none expected), and the
controls named by setting id in `settingsWindow.controls`); checks `settings-catalog`, `settings-trimmed`.

### Appearance and zoom

`AppLook` holds Settings › Appearance's app-wide looks. Light or dark is `NSApp.appearance` (nil follows macOS), which
every view of Ray's takes as it takes a macOS switch, and which Chromium reads for pages' `prefers-color-scheme` too,
as Chrome's pages follow its mode. Private windows stay dark. Scroll bars answer
`+[NSScroller preferredScrollerStyle]` (swapped once, the first time a style is forced) and post its change notice,
which Chromium's OS settings provider hears for every open page (Ardia's Thin scroll bars).

`ProfileColor` is the profile's colour, which every accent in Ray's UI uses: the loading wash, progress, drop
targets, selection, "on" states and Settings' switches. The default is Dia's lavender. Settings › Theme sets it
(`apply(hex:)` posts `didChange`, and each window redraws its views and re-tints the wash, page line and downloads
ring).
- `foreground(on:)` is the white or black with the higher WCAG contrast on a fill. Use it for any text or icon on an
  accent fill.
- `legible(color, on:)` moves any (tint of the) colour just far enough to read on a background.
- `mix(a, over: b, light, dark:)` is a solid wash. Both resolve when drawn, so they follow the setting and the
  appearance.
- `visible(on:)` keeps accent marks at 3:1 against their background (a black profile colour on a dark card).
- `SelectedRow.fill(over:)` (same file) is every list's chosen row (command bar, ⌃Tab cards, icon picker, Settings'
  sidebar via `SettingsColors.selectedFill`): a 22 % (light) or 30 % (dark) `mix` over what the list sits on, with
  text unchanged. `mark(over:)` gives a tint on it. Owner's pick 2B, 2026-11-05.
- Never use `NSColor.controlAccentColor`; `scripts/test.sh` fails on it. Fixed light and dark pairs (the sidebar's,
  panels', Settings', the welcome's palettes) are `NSColor.dynamic(light:dark:)` (same file).

Page zoom: the engine keeps zoom per host, and `tab.zoomFactor = x` writes that host's level, so Ray applies the
default zoom itself. It does so on a committed navigation (next run-loop turn, after the engine's own zoom) to a
host the user has not zoomed, and on every tab when the default changes. `tabDidChangeZoom` on a settled host that
is not the default marks the host as user-zoomed (⌘+ and ⌘−). Levels already in the engine's host map at first
launch are adopted as the user's (`ac_zoom_list`, once). Site controls' Reset un-marks the host.

Tests: `zoom in|out|reset`; state log `looks` (app and window appearance, scroller style) and each tab's `zoom`;
checks `settings-appearance-mode`, `settings-scroll-bars`.

### General

`SettingsGeneral` (Settings › General) has:
- the "Make Ray your default browser" strip (`NSWorkspace.setDefaultApplication` for http then https, with macOS's
  own confirmation; hidden while Ray is the default). A "Default browser" row above Open at login always says which.
- Open Ray at login (`SMAppService.mainApp`, its real status, "approval" included).
- The catalog's quitting group: `warnBeforeQuitting` (off), `warnBeforeClosingWindow` (on), `onQuit` keep or fresh.
- Downloads (`ac_downloads_settings` and `_set_settings`): folder with Change…, ask where to save.
- Updates: Sparkle's `SPUUpdater` switches and Check Now via `Updater.updater`. Without an updater, only the version.
  `SUAutomaticallyUpdate` in Info.plist makes install-automatically the default.
- Import… (File › Import from Browser…).

`GeneralSystem` re-reads on activation. In test builds the default browser, login item and updater are fakes
(`general …` test commands), so checks never touch the real ones.

`CloseWarnings`: ⌘Q's "Quit Ray?" (⌘Q again quits; the menu's Quit only, never Dock, logout or update quits) and the
close warning for a window that would lose 2 or more tabs. Only private windows warn, since the normal one keeps its
tabs for ⌘N. The engine's `confirmCloseWithDownloads` ("Quit and cancel N downloads?", "Close and cancel…" for the
last private window) shows Keep Downloading, then Quit in red dead for 0.5 s. Return and Escape keep the
downloads, and this stands in for ⌘Q's warning while downloads run. Each is a `Panels` question from the page's top
centre (`questionAnchor`) with "Don't ask again". Return confirms, and Escape or closing it cancels. An app-wide
alert shows only when no window is visible.

Start fresh: the launch's first normal window drops last time's Today tabs into Recently Closed (`startFresh`,
`restore(fresh:)`).

Tests: `general …`, `warning confirm|suppress|cancel`; state log `settings`; checks `settings-general`,
`warn-before-quitting` (own instances; also Start fresh), `warn-before-closing-window`.

### Privacy, Extensions, Passwords and Autofill

**Privacy** (`SettingsPrivacy`, the normal profile's only, never a private window's) lists:
- sites with a permission of their own (`ac_site_settings_origins` and `_get`, sorted by registrable domain). A row
  opens to each permission's pop-up, Reset Permissions and Clear Site Data…;
- the sites you zoomed (`RaySettings.zoomedHosts` with `ac_zoom_list` levels). Reset un-marks the host and sets the
  default with `ac_zoom_set`, as Site controls' does;
- apps sites may open (`ac_external_apps_*`);
- Clear browsing data (Chrome's dialog) and Chrome's per-category defaults.

It follows `siteSettings.changed` and `zoom.changed`. Chrome's Site settings pages (`/content`, `/content/all`,
`/content/siteDetails`, `/content/zoomLevels`) and `ray://settings/privacy` (`AddressInput.raySettingsAliases`;
Chrome's `/privacy` page stays Chrome's) open it. Site controls' Site Settings… opens it at the site.

**Extensions** (`SettingsExtensions`) lists `ac_extensions_list` rows (manifest icon, version, description, switch)
that open to site access, private windows, Options, Reload (unpacked) and Remove…. It also has the Web Store and Load
unpacked. Add from a link is unbuilt (test builds only). `ray://settings/extensions` opens it, while
chrome://extensions stays Chrome's.

**Shared pieces** (`SettingsDataRows`): `SettingsDynamicList`; `SettingsWindowWatch` (loads on show and when the
window becomes key again); `SettingsItemRow` (the one data-list row: at least 44 pt, a plain 22 pt icon, a chevron
right or down); `SettingsButton` (Settings' one button, `ButtonLook`: grey, `primary` Save, `destructive` red
letters; only a pane's call to action is an `AccentButton`); and `SettingsConfirm`. Every Settings question
(Privacy, Extensions, Passwords, Autofill, Export…) is a `SettingsConfirm`, a `PanelQuestion` over the Settings
window (`SettingsWindowController.askQuestion`, a pass-through `PanelPassThroughView` layer). Cancel is the default
(Return and Escape cancel), the action is dead for 0.5 s, and it shows the full origin or the extension's ID.
`pending` is its kind for the state log. `SettingsPages.open` uses the normal window.

**Passwords** (`SettingsPasswords.swift`) and **Autofill** (`SettingsAutofill.swift`) sit on the engine's
`ac_passwords_*` and `ac_autofill_*` calls. `SettingsDataViews.swift` holds their pieces: `SettingsStack`, item rows,
inline cards and forms (`SettingsForm`: `EditorField`s, Settings' one text field, in `SettingsControls`),
`SettingsPasteboard`, `SecretJSON` and `SettingsDataGuard`. Their rows are `SettingsItemRow`s (`disclosure`: the
pane shows the details after the row). Every Settings form (these, the site search editor, Shortcuts' Replace) is
`EditorField`s with grey `SettingsButton`s and a `primary` Save (owner's pick 1A, 2026-11-05).

Passwords is locked until Unlock (`ac_passwords_unlock`: the engine's Touch ID or login password, `ac_reauth.cc`).
`SettingsDataGuard` locks it, and hides a shown card number, when the Settings window closes, after 5 minutes
without a click or key in it (Chrome's `kPasswordManagerAuthValidity`), and on sleep or a user switch. Unlocked, it
has search, and a row opens its details: show and copy go through `ac_passwords_reveal`, edit goes through
`ac_passwords_update` (both re-auth per the engine), and delete asks first. It also has Add…, Never saved, CSV
import (the importer's `PasswordsCSV` plus `ac_passwords_add`) and Export… (a warning, a save panel,
`ac_passwords_export`, which always re-auths). M158's engine answers an identical login added again as saved, so the
CSV import tells "already saved" from its list taken first. A copied password or card number is concealed
(`org.nspasteboard.ConcealedType`) and cleared after 120 s if unchanged (Chrome's `kClipboardClearDelay`).

Autofill has addresses (edit inline, country by name or code) and cards (the number shown only through
`ac_autofill_card_number`'s re-auth, Luhn-checked on add). Both lists reload when the window becomes key, so what a
save prompt saved shows.

Secrets go to the engine only as `SecretJSON` through `EngineCalls.callWithSecret`. The state log (`passwordsPane`,
`autofillPane`) has counts and ids, and its `pasteboard` says `<concealed>` for them. "Offer to save passwords" is
Chrome's `credentials_enable_service` (`PasswordPrompts.followSetting`). "Save and fill addresses" and "Save and fill
cards" are Chrome's `autofill.profile_enabled` and `autofill.credit_card_enabled` (`AutofillPrompts.followSettings`).
Routes: chrome://settings/passwords, /autofill, /addresses, /payments and chrome://password-manager (any path;
`AddressInput.nativePages`).

Tests: `privacy …`, `extpane …` (they answer with the pane's lists as JSON and press its controls); state log
`passwordsPane`, `autofillPane`, `pasteboard`; checks `settings-privacy`, `settings-extensions`, `settings-passwords`,
`settings-autofill`.

### Shortcuts

`MenuShortcuts` decides every menu command's key in one place (`apply`, at launch and on each change). The order is:
the user's own from the `shortcuts` setting (`ShortcutOverrides`: action id to `ctrl+opt+shift+cmd+k` or `none`),
else the default. The ⇧⌘C and ⌘S switches decide Copy URL's, Toggle Sidebar's and Save Page As' defaults, which
yield to a key the user gave another command. Ray's own commands can change, except Quit and Settings. macOS's items
(Hide, Minimize, Cut, Copy, Paste, Undo, Full Screen) are not listed and keep their keys, and no command takes those
or macOS's own (⌘⇥, ⌘Space, screenshots: `macOSKeys`). A key needs ⌘ or ⌃ (⌥ alone types é), or is F1 to F20.
Reserved keys follow their commands (`isReserved`, Chrome's reserved commands). The command bar reads item keys
live.

`SettingsShortcutEditor` is Settings › Shortcuts: the list by menu with a search field, Reset All, and key-cap fields
that record the next key (Escape cancels, Delete leaves none). Replace and Cancel appear in the list for a key
another command has.

With `sidebarShortcut` off, ⌘S is Save Page As. A check that presses it opens Chrome's save panel over the test
window, which nothing closes and which swallows every later check's keys, so assert `menuKeys` instead.

Tests: `shortcuts state|search|record <id>|type <key> [mods]|replace|cancel|reset <id>|resetall|scroll`; state log
`shortcuts` (each command's key, the reserved keys), `menuKeys`; check `settings-shortcut-editor`.

## Import and onboarding

### Import

`Importer/` is Ardia's import core (Apache-2.0, `swift test --package-path Importer`, fixtures only, never a real
profile), compiled into the app. `ImportSession` is the contract the screens use (`ImportItem`, `ImportSource`,
`sources()`, `preview`, `run`). `ImportWriter` reads off the main thread, makes one Keychain prompt for the
source's "<Name> Safe Storage" only when passwords, cookies or autofill are chosen, and writes:
- the sidebar, through `addImported`;
- history, through `ac_history_import` in 1,000-row batches;
- passwords, cookies and autofill, through `EngineCalls.callWithSecret`;
- bookmarks, into one "Imported from <Browser>" folder with `ac_bookmarks_apply`.

It never imports another browser's settings. `ArcImport` is the old Import from Arc…, sidebar only; its action still
exists without a menu item. Test builds read only `RAY_IMPORT_SOURCE_DIR` (fixtures) and `RAY_IMPORT_SECRET`, never
the Keychain.

Tests: `importcheck oldvisit <url> <days>`; check `import-browser`.

### History age

`--keep-old-history` (Helium's switch, which Ardia passes; `main.swift` MARK History). Without it Chromium refuses
visits older than 90 days at import (`IsExpiredVisitTime`) and deletes old ones 30 s after the history database
opens, so imported Arc history lost everything past three months. Test builds drop the switch with
`RAY_HISTORY_EXPIRES=1`.

Tests: `importcheck oldvisit <url> <days>`; check `keep-old-history`.

### Onboarding

`Onboarding` is the first-run overlay: welcome, where you are coming from, what to bring, moving in, open links in
Ray (`defaultBrowser`: Make Default is `GeneralSystem.makeDefaultBrowser`, and the flow moves on at macOS's answer;
"Not Now" skips; the step is left out when Ray already is the default), your colour, and three keys. It shows until
"Start browsing" sets `onboarded` in Settings.json. It appears on a new data dir and, once, on every profile from
Ray 0.2.0 and earlier (no key). File › Import from Browser… shows its import steps only. Ray › Show Welcome Again
(⌥, and ⌥⌘,) shows it again. Test builds show it only with `RAY_ONBOARDING=1`.

Tests: check `onboarding`.

### Default browser ask

`DefaultBrowserAsk` (`Host/DefaultBrowserAsk.swift`) is the note that asks Ray to be the default browser (Chrome's
infobar, rarely), at the bottom right, 3 s after the launch's first normal window. It says "Ray isn't your default
browser" with Never and Make Default (`GeneralSystem`, macOS's confirmation), as a 10 s question. It never shows over
the onboarding or in a private window. It waits 14 days after the last ask (the onboarding's step counts) and asks 3
times at most. Never, or Ray being the default at a launch, ends it for good (Settings.json state
`defaultBrowserAsks`, `defaultBrowserAskedAt`, `defaultBrowserNever`). Test builds never ask by themselves unless
`RAY_DEFAULT_BROWSER_ASK=1`.

Tests: `defaultask run|reset|days <n>` (run applies the rules now and answers why); state log `defaultBrowserAsk`;
check `default-browser-ask`.

## App icons and branding

`BundleRename` (`Host/BundleRename.swift`, the first line of `main.swift`): 0.15.x was called Stingray and lives in
`Stingray.app`, and Sparkle installs an update over the running app's path (docs/RELEASING.md, "The name"). On a
launch from a folder in `BundleRename.oldNames` (not on a disk image or App Translocation, no `Ray.app` beside it, a
writable folder) it renames the folder to `Ray.app` and `execv`s the same executable there, before anything opens a
file in the bundle; if that fails it puts the folder back and carries on. The Dock keeps its items as plain paths
(`_CFURLString`, no bookmark), so before the `execv` it points the Dock's item for the old folder at `Ray.app`
(`com.apple.dock` `persistent-apps`, label too), deletes the Dock's icon cache (it can hold a question mark for
`Ray.app` from 0.15.0's rename the other way) and restarts the Dock (`repointDock`; never in test builds);
`scripts/relaunch.sh` updates the owner's `/Applications/Stingray.app` in place and lets it rename itself, so the one
Dock item moves with it. Test builds do it only with `RAY_TEST_BUNDLE_RENAME=1`; check
`bundle-rename` (copies of the test app: `Stingray.app` becomes `Ray.app`, a `Stingray.app` beside a `Ray.app`
stays, `Ray.app` stays).

`Branding/Ray.icon` is an Icon Composer document (`actool` builds Assets.car and Ray.icns). It is a copy of
`Branding/alternates/stingray.icon`, so re-copy it if `stingray` changes. `tools/rebrand-pak.py` renames "Ardia" to "Ray"
and swaps Ardia's logos in the engine's .pak files at build time. `tools/trim-settings-pak.py` takes Profiles,
Appearance and behavior, and Search engine out of the engine's chrome://settings page in `resources.pak`, also at
build time. Ray's own Settings window has the first two, and `AddressInput.nativeSettingsPane` sends those addresses
there. `/search` and `/searchEngines` open Settings › Search.

`Branding/alternates/<name>.icon` are Icon Composer documents: icon.json and Assets (Background, Glyph, a white
TintedGlyph for macOS 26's Clear and Tinted looks). Since 0.15.0 (owner 2026-12-01; kept when the name went
back to Ray) there is one, `stingray`: the "From Below" ray (`docs/mocks/coral-stingray-v3.html`). The 24 Neon CRT
alternates and `tools/alternate-icons.py`, which made them, were removed; `docs/mocks/app-icons.html` and
`logo-scanline.html` keep the old designs.

`scripts/build-app.sh` exports each alternate once per change with Icon Composer's `ictool` (412 px PNG, the artwork
alone, in `build/alternates`) into `Contents/Resources/AppIcons/<name>.png`. It also builds the Dock tile plug-in
once per change of `DockTile/` (in `build/docktile`), into `Contents/PlugIns/RayDockTile.docktileplugin`, signed with
the app's identity before the app and named by the app's `NSDockTilePlugIn` key.

`AppIconSet` (`Host/AppIcon.swift`, `Host/AppIconCanvas.swift`, `DockTile/DockTilePlugIn.swift`) applies the `appIcon`
setting: an icon's name (`AppIconSet.styles`, only `stingray` now), `colour` for the colour nearest the theme
colour (refused while `AppIconSet.colors` is empty, as now), and `default`, which is `stingray`. A value that names
no icon (a profile's old `crt` or theme) loads as the default. In Settings › Appearance › App icon (owner's layout B
of `docs/mocks/app-icons.html`) it is `AppIconControl`, a `.custom` wide control of `PictureChoiceControl`'s
`PictureCard`s, four to a row, then Colour when there are colours; only while Colour is chosen, an "Icon colour"
line of swatches shows. The row is unbuilt (`built: AppIconSet.allNames.count > 1`), so Ray.app hides it while
there's one icon.

`AppIconSet.start()` (engine start, `AppLook`'s neighbour in `engineDidStart`) applies the icon at every launch and
on each change. `stingray` is the bundle's own icon (`applicationIconImage = nil`, so macOS 26's Dark and Tinted looks
work). Another is its PNG drawn on macOS's icon grid (`AppIconCanvas.dockImage`: 824 of 1024 with a soft shadow,
compiled into the app and the plug-in). It also writes the resolved icon's name to the app's own preference
`appIcon` (CFPreferences, the bundle id's domain) and posts the distributed notice `<bundle id>.appIconChanged`
(`userInfo["icon"]`) once per change. The plug-in reads the preference when the Dock asks for the tile while Ray
is not running, and redraws on the notice. The notice is named after the bundle id, so a test build never reaches
the real plug-in, and it never writes anything. The signed bundle is never written, so Finder and Launchpad keep
the default (MISSING 79). `colour` follows `ProfileColor.didChange`.

Tests: `appicon state|press <value>|colour <name|match>` (open `settings open appearance` first); state log
`looks.appIcon` (`chosen`, `resolved`, `applied` "bundle" or a name, `image` (whether this run set its own Dock
image: touching it at all, even to nil, flattens the system's layered icon and loses the Tinted look), `posts`, `prefs`, `files`, `plugIn`,
`plugInKey`); checks `app-icon`, `stingray-icon-default` (a profile's old icon loads as the stingray).

## Engine

### Layout of the engine tree

`engine/` is Ray's engine source (Phase B), generated. `tools/engine/sync-engine.sh` renames Ardia's `engine/`
(`rename-ardia.py`: ArdiaCore to RayCore, the bundle id, "Ray Safe Storage", links) and applies `engine-ray/`
(dropped patches, removed files, fixups). Never edit `engine/` by hand. Its public API is
`engine/raycore/src/ray/core/public/RayCore.h`. It is built in `~/chromium-build` (steps 1, 3, 4, 2, 5 of
`engine/patches/build/`, under `scripts/locked chromium`; never clean that build cache).

`engine.lock`: `source=local` builds against
`~/chromium-build/…/out/Release_GN_arm64/Chromium Framework.framework` (`RAY_ENGINE_FRAMEWORK` overrides).
`ardia_tag` is the Ardia source `engine/` was made from: v0.2.48, Chromium 158.0.8127.36 on Helium 0.22.1, since
0.10.0. `scripts/fetch-engine.sh` resolves it. The state log's `engine.chromium` is the version the engine reports.
Memory Saver is on by default (Helium's).

Tests: `memorysaver`; checks `engine-version`, `memory-saver-default`.

### Fixups

Each file in `engine-ray/fixups/` is a patch over Ardia's engine.
- `0001` drops the net-error game.
- `0002` drops the devtools control token (and takes the control server out of `BUILD.gn` and `ac_seams.mm`).
- `0003` drops the temporary tab-restore hook.
- `0004` centres tab-modal dialogs and gives them rounded corners (raycore's `DialogPositionInHostView`).
- `0005` keeps six delegate methods optional with their `respondsToSelector` checks. Ardia made every engine
  delegate method required and calls them unconditionally. The six Ray does not answer (Cast dialog and routes,
  device chooser, extension side panel and shortcut, reserved key) stay optional, so Chrome's own Cast dialog and
  WebUSB and Bluetooth pickers show. Implementing one in Swift switches Chrome's off for it.
- `0006` adds `ac_preconnect` (`{"url"}` to `{"started"}`), Chrome's omnibox preconnect for the command bar's top row
  (`LoadingPredictor::PrepareForPageLoad`, `HintOrigin::OMNIBOX`), gated on network prediction as Chrome's is.
- `0007` turns network prediction on by default (owner, 2026-11-04). One FIXUPS entry in `03-helium.py` puts
  `preloading_prefs.h`'s `kDefault` back to Chrome's standard over Helium's off, which `ac_preconnect` needs. The
  profile's `preloadPages` is the user's switch; Ardia keeps it off. A tree step 3 already ran on needs its `fixups`
  stage again, because its record refuses a rerun.
- `0008` keeps `RayCoreTab.canShareThisTabInsteadFor:`, which Ardia dropped in v0.2.48 and `ScreenShare` asks before
  offering Share This Tab.
- `0009` keeps `autoPictureInPictureIsChromes` (the state log's `pictureInPicture` `auto`; v0.2.48's event carries it
  only when a window closes).
- `0010` makes `ACTabDialogHost` a `WebContentsObserver` that closes its tab-modal dialogs in
  `WebContentsDestroyed()`, while the tab is whole. A sign-in dialog closed from `~WebContentsImpl` read the freed
  NavigationController, and crashed when an extension closed its tab.
- `0011` allows third-party cookies by default (Chrome's `kIncognitoOnly` over Helium's block).

`chromium-devtools-control-token.patch` stays in the series (since 0.10.0). Ardia's `chromium-drag-always-ends.patch`
is built on its hooks, which stay unset because `remove-files.txt` drops the control server, the only code that sets
them.

A fixup that changes only `engine/chromium` or `engine/raycore` on an already-prepared tree: run that layer's
`apply.sh` under the chromium lock, not step 4 again. Step 4 stops at `chromium-main-frame-throttle-after-show.patch`,
because the next patch edits the same header and its already-applied test fails.

### Engine bumps

These notes are for v0.2.48's scripts.
- Step 1 refuses while `src/out` exists. Move it aside for the sync and back after; a hook may leave an empty
  `src/out`.
- googlesource rate-limits a 16-job sync (HTTP 429). Rerun `gclient sync -j 4`.
- Step 3 checks that `~/chromium-build/helium` and `helium-macos` are at `helium-pins.ini`'s commits. Check them out
  first.
- Step 5 needs `JOBS` set under macOS's bash 3.2, where an empty array trips `set -u`.
- Chrome's settings page is Lit since 158 (`trim-settings-pak.py`'s Search section pattern).
- `tools/trim-settings-pak.py` edits minified code of one engine version, matched by exact patterns, and the build
  stops with a message naming the pattern when one moves. On a bump, run the build. If it stops, re-read
  `shared.rollup.js` (the resource that holds `function createPageVisibility()`; decompress it from `resources.pak`),
  fix the patterns, and run `settings-trimmed`. The bare `/` route's top-level page must be one that draws on `/`
  (Performance); Privacy draws nothing there.
- Note the new `engine.lock` Chromium against current Chrome stable (security checklist).

Tests: check `settings-trimmed`.

### Profile defaults

`ProfileDefaults` (`Host/ProfileDefaults.swift`, main.swift MARK Profile defaults) restores Chrome's defaults that the
engine (Helium's `inox-patchset/modify-default-prefs.patch`) changed and RayCore cannot set, since it sets booleans
only. Third-party cookies: Chrome allows them outside private windows (`profile.cookie_controls_mode` 0) and Helium
blocks them, which broke Teams' app tabs (cross-site iframes). Before the engine starts, Ray adds 0 to
`Default/Preferences` when the user has no value. It changes only those bytes, because a JSONSerialization round
trip rewrites doubles as integers. It never makes a missing file (`ProfileImpl::IsNewProfile`), so a new data dir
gets it at its second launch. The engine's own default is fixup 0011 (`chromium-third-party-cookies-allowed.patch`).

Tests: unit tests `tests/ProfileDefaultsTests.swift`; check `third-party-cookies` (relaunched; a cross-site frame on
the HTTPS fixture keeps its cookie).

### Safe Storage

`SafeStorage` (`Host/SafeStorage.swift`) runs before the engine starts. It moves a Ray 0.1 data dir from the mock
keychain's key to "Ray Safe Storage" in the login keychain, once (marker `Chromium/Ray Safe Storage`; originals
stay a week in `Safe Storage Migration/backup`). It also decides `--use-mock-keychain`: only test builds, and a
launch whose move could not start, keep it. Test builds use the engine's file keychain with `RAY_KEYCHAIN=file`,
never the login keychain. Ray never reads "Ardia Safe Storage" or any other browser's item, except as an explicit
import the user asks for.

Tests: unit tests `tests/SafeStorageTests.swift`; state log `safeStorage`; check `safe-storage-migration`.

## Updates

`Host/Updater.swift` is Ray › Check for Updates… (`SPUStandardUpdaterController`). It starts only in the real app and
only with a real `SUPublicEDKey`; the test app never creates it. `sparkle.lock` pins the Sparkle 2 release
(version, URL, sha256), and `scripts/fetch-sparkle.sh` downloads, checks and unpacks it into
`build/sparkle/<version>` (the tarball is cached in `~/Library/Caches/Ray/sparkle`). Neither is committed.
`VERSION` (`version=`, `build=`) is the one place the app's version comes from. `Branding/sparkle-public-key.txt`
is the EdDSA public key `build-app.sh` writes into `SUPublicEDKey`. Release steps are in `docs/RELEASING.md`.

Tests: state log `updater`; check `updater-config`.

## Tests

- `tests/checks.mjs` runs DevTools and `[ray-state]` log checks on a hidden instance. `AddressInputTests.swift`,
  `ProfileDefaultsTests.swift` and `SafeStorageTests.swift` are unit tests. `affected.mjs` says which checks each file
  or `// MARK:` section can affect, and `changed.mjs` turns a diff into checks.
- `Host/TestCommands.swift`: with `RAY_TEST_COMMANDS=1`, stdin lines drive the real UI (`menu <action>`, `type
  <text>`, `enter`, `escape`) through the same code paths as the keyboard. DevTools cannot reach native UI, so
  checks for the sidebar and address field go through this. Also `key tab ctrl keywin` and `key ctrlup` for ⌃Tab
  walks, and `key z cmd keywin` for ⌘Z.
- `onscreen on|show|off` puts the hidden window on the shown Space (accessory policy, nearly transparent,
  click-through, not activated) for checks of what pages draw. `show` makes it opaque for screenshots. The
  `surfaces-snap` check, only with `SNAP_DIR`, photographs every note, panel and question into that folder with
  `screencapture -l` of the state log's `windowNumber`.
- The state log (`[ray-state]`, with `RAY_LOG_STATE`) has the keys named under each feature.
- `Host/TestEnvironment.swift` and the `RAY_*` overrides exist only in the test app (`-D RAY_TEST_HOOKS`).
- `Host/HangWatch.swift` (test app only): a run-loop observer that times each stretch the main thread is busy between
  waits; over 100 ms counts as a hang. State log `hangs` (`count`, `longestMs`, `recent` with the test command that
  ran last); `hangs reset` clears it. The `long-session` check cycles tabs, ⌃Tab, the command bar, the library, site
  controls, a peek and the sidebar on its own instance and fails on any hang or anything left open.
- Before every check but boot, quit and restore, the runner's `baseline()` sends `reset` (closes the command bar,
  find bar, site controls, library, panels, notes, a peek, a drag or rename, the ⌃Tab switcher, a sheet and the
  Settings window, and docks a hidden sidebar) and opens the start page (/a) again if a check closed it. Every
  DevTools `send` gives up after 30 s and every check after 5 min, so one stuck call fails that check, not the run.
  A check that leans on another's leftovers (`folderIDs`) names it in `affected.mjs`'s `needs`.
- `ownInstance(name, env, { dir, files })` in `checks.mjs` starts an instance of its own, optionally on an existing
  data dir or with files written into it first; `crash()` kills it without a quit, `stop({ keep: true })` keeps its
  data dir for a relaunch.
- Performance tooling is `tests/perf.mjs`, `tests/perf-rusage.py` and `docs/PERFORMANCE.md`.

## Reference clones and upstream watch

`third_party/` holds read-only reference clones, gitignored. Read them for behaviour; do not build from them.
- `ardia/` is Ardia at `ardia_tag`: same engine, patches, exact sizes.
- `crest/` is Crest, another native-Mac Chromium browser.
- `circa/` (github.com/okafrancois/circa, MIT): AppKit on CEF, the closest UI stack. Spaces, Peek, Little Circa,
  Boosts, a blocker, Air Traffic Control, Arc import with the archive.
- `open-arc/` (github.com/St0neWan9/open-arc-browser, BSD-3): Swift with its own Chromium patches. The most of Arc's
  features: Archive, Split View of 2 to 4, Air Traffic Control, Easel, Library, Profiles.
- `phi/` (github.com/phibrowser/phibrowser-mac, Apache-2.0): AppKit on a real Chromium framework. Polish, Profiles,
  URL rules.

Circa, Open Arc and Phi are shallow clones (`git -C third_party/<dir> pull` refreshes them). Their code may be copied
with its copyright line in the file header and in `NOTICE`. UI stays AppKit and Core Animation whatever theirs is.

`docs/ARDIA-WATCH.md` lists Ardia's releases reviewed, newest first, with a "Last reviewed" line and a "Ray should"
list. `docs/CHROMIUM-WATCH.md` compares Chrome stable and Helium releases with `engine.lock`'s Chromium, security
fixes first. Two daily scheduled tasks in the owner's Claude app (`ardia-watch-daily` at 10:00,
`chromium-watch-daily` at 10:15) append to them and commit only that file. They never touch engine files or builds.
