# What Ray still lacks

The gap list against Arc and against Chrome, kept current. The owner picks the order; PLAN.md's roadmap says what
comes first overall. When something lands, move it to "Done" with the date and the commit or release.

Built from Ray's code and the engine's API (`engine/raycore/src/ray/core/public/RayCore.h`, the `ac_*` calls): what
Arc has that Ray doesn't, and what Chromium offers that Ray never wired up. Items marked (?) depend on what the
engine does when Ray has no UI of its own for them, and haven't been tried by hand.

## Top priority (owner)

1. **Select several tabs: what's left** (owner, 2026-10-29). ⌘/⇧-click, the selection's menu, ⇧⌘C and dragging
   them together landed 2026-10-31, Duplicate and Move to on a selection 2026-11-03. Left: Split View with them once
   it exists, Escape to end a selection (the sidebar doesn't take keys). The drag's stack and count landed 2026-12-02.

## Arc features Ray doesn't have

**Big**
1. ~~**Spaces**~~ (Done 2026-11-24). Leftovers: Known limitations 78.
2. ~~**Profiles**~~ (Done 2026-11-25). Leftovers: Known limitations 79.
3. **Split View**: two or more pages side by side in one window.
4. ~~**Little Arc**~~ (Done: Little Ray, a quick look at links from other apps; owner 2026-11-24: not a mini browser,
   so no ⌥⌘N). Leftovers: Known limitations 77.
5. **Archive view**: Ray archives stale Today tabs but has no way to browse or restore them. Owner 2026-11-24: not wanted for
   now (nor importing Arc's archive).

6. **Peek**: Arc's preview of a link in a floating card over the page (open it fully or dismiss). Ray dropped the
   engine hook Ardia used (`chromium-temporary-tab-restore-hook.patch`, in `engine-ray/drop-patches.txt`): bringing
   Peek back means restoring that patch, or building it on ordinary tabs. Open decision in PLAN.md.
7. **Built-in content blocker**: ad and tracker blocking without installing an extension. The engine still has
   Ardia's navigation hold for one (`holdNavigationsUntilRulesetsOf:`, idle; Ardia ran its own uBlock Origin,
   `fajbdaomknpkicfjcpipdmcpoamdmilh`), and Helium's bundled uBlock Origin is compiled out
   (`chromium-helium-ublock-off.patch`). Today the user installs uBlock Origin Lite from the Web Store. Open
   decision in PLAN.md.

**Smaller**
8. Media controls in the sidebar (now playing, play/pause; the sound icon on tabs is done). Mute Site as its own
   choice behind ⌥ (Ardia 0.2.43-nightly.4 moved to this after a site-wide mute surprised users;
   `docs/ARDIA-WATCH.md`).
9. *(Done: automatic picture in picture, see Done. The number stays for references elsewhere.)*
10. Arc's row-menu items that wait on other features: Add Split View (tabs) and Turn "<folder>" into Space (folders)
    once Split View and Spaces exist; Share Folder… as Arc's shared-folder link (Ray shares the folder's links).
11. Boosts: per-site CSS/JS, zapping elements.
12. Air Traffic Control: rules for which Space a link opens in (Circa's `BrowserLinkRoutingEditor`, Open Arc's). Ardia 0.2.47-nightly.2 ships
    it per profile (rules by app and by site or pattern, first match wins, Everything Else, a Try a Link tester).
13. Capture (Arc's screenshot tool).
14. Easels, Notes, Library.
15. Sidebar on the right. Ardia shipped it in 0.2.44-nightly.4–6 (traffic lights ride the sidebar, the peek comes
    from the right edge); its list of what mirrors is in `docs/ARDIA-WATCH.md`, "v0.2.44-nightly.4" and ".5".
16. Sync between Macs.
17. Collapse the pinned section: a "Pinned" toggle on the divider above Today; collapsed, only the entry holding
    the active tab shows (Ardia 0.2.43-nightly.4, its most-asked issue).
18. Unread counts on tabs: a web app's count on its pinned tab, favorite or row, from the page title, the Badging
    API or a favicon dot (Ardia 0.2.45; Arc showed favicons' own dots only).

**Left out on purpose:** Arc Max's AI features.

## Chrome features not wired in Ray

**Menus**
1. ~~Bookmarks UI~~ (Done: the Bookmarks panel, menu and command bar rows). Leftovers: Known limitations 48.

**Prompts the engine asks Ray to show (delegate hooks Ray doesn't implement)**
2. ~~Passwords: the "save password?" prompt~~ (Done). The fill dropdown and "Suggest strong password" are Chrome's own
   popups (the engine draws them); see Known limitations 40.
3. ~~Autofill for addresses and cards: the save prompts~~ (Done). The fill dropdown is Chrome's own popup (the engine
   draws it); see Known limitations 45.
4. ~~Links that open other apps: `mailto:`, Zoom, Slack… (`externalAppRequest`)~~ (Done).
5. Device pickers: WebUSB, Bluetooth, HID, Serial (`deviceChooser`); requests get nothing.
6. ~~Screen-share picker (`allowDesktopCapture`, "share this tab instead")~~ (Done). See Known limitations 51.
7. Cast (`castDialog`, `castRoutes`).
8. ~~A note when a popup is blocked, with "always allow" (`didBlockPopup`, `openBlockedPopup`)~~ (Done).
9. ~~Crashed tab page and the "page unresponsive" dialog (`rendererGone`, `tabBecameUnresponsive`)~~ (Done).
10. ~~Warning on quit while downloads run (`confirmCloseWithDownloads`)~~ (Done). See Known limitations 46.

**Page and tab details**
11. ~~Link preview at the bottom corner on hover~~ (Done).
12. Tab state: put to sleep (`tabDidChangeDiscarded`), the site's theme colour. (The sound icon is done.)
13. Extension side panels and extension keyboard shortcuts (`extensionSidePanel`, `extensionActionShortcut`).
14. Installing imported extensions: the engine's `ac_extensions_install` takes a folder or a .crx, not a Web Store id.
15. Web notifications: from the engine's alerts helper, not checked (?).
16. ~~Install an extension by dropping a .crx on the page~~ (Done in 0.10.0, engine not built yet). Left: "Allow User Scripts" per extension (Tampermonkey and
    other userscript managers), and Export Bookmarks as HTML. The engine calls come with Ardia's
    engine-2f172eb50b89 (`ac_extension_drop.mm` and the `engine:extensionInstallFailed:tab:` delegate,
    `ac_extensions_configure` `userScripts`, `ac_bookmarks_export_html`); Ray needs the sync and the UI.
18. Share from the page's right-click menu: selected text, an image, a link (trackers removed), a video/audio
    source or the page, through macOS's share sheet; File › Share › Share… on ⌥⌘S. Engine part comes with Ardia's
    engine-7ad5405dbe6d (`ac_context_menu_share`); Ray implements `tab:shareFromContextMenu:` (Ardia
    0.2.44-nightly.3, `docs/ARDIA-WATCH.md`).

19. Back and Forward history lists: the buttons' lists are done; left is Dia's two-finger swipe-and-hold list (it
    opens upward under the fingers; Ardia 0.2.44-nightly.6, `docs/ARDIA-WATCH.md` "Ray should" 16). The swipe's chip
    is Ray's (Dia's look) but Chrome still recognises the gesture, and Chrome's swiper cancels on vertical motion, so
    the list needs Ray's own swipe code (Ardia's `ArdiaSwipe`).

**Already working through Chrome's defaults:** right-click menus, spell check, `chrome://` pages.

## From Ardia's settings

Gone through Ardia 0.2.42's Settings window pane by pane (2026-10-29); what it offers that Ray doesn't, beyond the
items above. The revamp that gives these a home is PLAN.md section 13.

**Big**
1. **Live Folders** (Arc had them): folders that refresh on their own, GitHub/Bitbucket pull requests,
   Notion/Confluence/Google Drive documents. A pull-request folder's menu can hide repos (Arc's Repositories
   submenu; Ardia 0.2.44-nightly.6).
2. **Live Calendar** (Arc's calendar preview): hover a pinned calendar tab to see the day, a badge counting down to
   the next meeting, an alert with a Join button.
3. **Theme as a gradient** (Arc's Space themes): several colours, intensity, grain, direction. A Space has a Window
   colour and an Accent since 2026-11-24; gradients, intensity and grain are still Arc-only.

**Smaller**
5. New tabs at the bottom of Today (Ray offers the top or below the current tab) and where the New Tab button sits.
8. Hide the address bar above the page (View › Show Address Bar on Page) while scrolling down: it tucks into a
   thin strip with the site's name; scrolling up or clicking the strip brings it back.
9. Arc's "Clear" button between pinned tabs and Today (Ray has no such button yet; Clear Today's Tabs is only in
   the File menu and the command bar). Its Settings row exists, unbuilt.
14. Battery saver.
15. Memory Saver rows: on/off, Moderate / Balanced / Maximum, "Always keep these sites active" (Ardia's Settings ›
    Advanced › Performance, through the engine's `ac_memory_saver`, in since 0.10.0). On by default since 0.10.0
    (Helium's default); today changed only on chrome://settings/performance.
16. Compact toolbar: the address bar above the page at 28 pt instead of 41, so a 16:9 video in web full screen
    fills a maximized window (Ardia 0.2.43-nightly.1).
17. Reading mode (⌥⌘R, a button in the address field; five sizes, serif or sans; closing it keeps the scroll, no
    reload) and Hide Element… (⇧⌘H: click an element to hide it on that site from then on, with a list to bring
    them back). Ardia 0.2.47-nightly.4.
18. Interface Size (80–150 % of the sidebar, toolbar, menus and Settings; pages unchanged) and a Minimalism mode
    (⌃⌘M: a column of tabs and the page). Ardia 0.2.47-nightly.4.
19. Block autoplay on every site and turn every notification request down without asking (Privacy), an Autoplay
    row in Site controls; pop-ups opened as tabs; a chosen address for new tabs. Ardia 0.2.47-nightly.4.

**Left out on purpose:** WebKit engine and website rules (decided no), setup codes, the `ardia` command-line tool,
meeting groups (Arc has none; tab groups are Today folders now, owner 2026-10-31), video upscaling, crash reports and usage stats; a choice of when
Today tabs archive (Ray keeps Arc's 12 h, owner 2026-10-29); sharing tabs across windows (for now).

## Known limitations and follow-ups

Smaller gaps found while building the items above. Each says where the fix goes.

1. **Command bar can't weigh typed pages.** `ac_history_query` only exports visit times, not typed counts or visit
   types, so the bar's frecency counts visits only (Chrome weighs a typed visit 1.5×). Fix: export `typed_count` and
   the visit transition from the engine (`engine-ray` fixup on `ac_history.cc`). Found 2026-10-29.
2. **No IDN spoof checker.** Addresses show internationalised hosts as punycode (`xn--bcher-kva.example`), so real
   non-English domains look raw. Fix: port Ardia's `idn.ts` checks (or Chrome's IDN spoof checker) and show Unicode
   when safe. The command bar's "Switch to Tab" detail still decodes to Unicode (`AddressInput.host(of:)`).
3. **View Source drops the fragment.** The engine reports a `view-source:` tab's URL without its `#fragment`, though
   Ray asks for it. Engine-side.
4. **Imported extensions aren't installed.** `ac_extensions_install` takes a folder or .crx, not a Web Store id.
   Fix: an engine call that installs by Web Store id (Chrome's webstore installer).
5. **History can be imported twice.** Re-running an import adds history visits again (sidebar items, passwords and
   cookies are de-duplicated). Fix: skip URLs already in history, or import only visits newer than the newest one.
6. **Print preview and Escape.** Unconfirmed whether Escape closes it when the owner's window is key (the hidden
   test window can't tell).
7. **Command bar: "Switch to Tab" text clipped by about a letter next to the arrow button** (seen in a snapshot,
   2026-10-29).
8. **Test hygiene.** `settings-shortcuts` leaves a Save Page As sheet open (it presses ⌘S with that setting off);
   `close-last-window` now cancels it, but the check itself should close it. `folder-rename` fails when the hidden
   test window lands on the visible desktop (also on older commits). `switch-back-latency` hit-tests (400, 14), which is
   the page toolbar now that it shows by default, so it never sees the page (it passes at (400, 200) with `onscreen
   on`); `background-tab` fails right after boot on main too (its `#plain` lookup returns nothing). Found 2026-10-29.
9. **Accent contrast elsewhere.** `ProfileColor.visible(on:)` keeps a black or white profile colour visible in the
   onboarding only; the sidebar selection and hover, loading glow, downloads ring, Settings' switches, command bar
   selection and site controls' "on" states would benefit too (owner to decide).
10. **Resolved in 0.10.0 (2026-11-23, not built yet): engine behind Chrome stable.** Was Chromium 156.0.8078.47;
    0.10.0 takes Ardia v0.2.48 on 158.0.8127.36 (Helium 0.22.1). Chrome stable is 158.0.8127.37
    (`docs/CHROMIUM-WATCH.md` tracks what's left).
11. **Resolved in 0.10.0 (2026-11-23, not built yet): no tab sleeping at all.** Ray's engine skipped Helium's
    `memory-saving-by-default.patch`; 0.10.0's engine applies it, so Memory Saver is on by default.
12. **Engine and extensions likely always in English.** Chrome takes its UI locale from the app bundle's
    localizations, and Ray's Info.plist (`scripts/build-app.sh`) declares none, so chrome:// pages and every
    extension's `chrome.i18n` probably run in en-US whatever the Mac's language (Ardia found and fixed this in
    `b13d9f79`). Not tried in Ray. Fix: declare Chromium's 55 desktop locales in `CFBundleLocalizations`; Ray's own
    UI stays English. Found 2026-10-29.
13. **A cancelled Save As may leave a "Cancelled" row** in the downloads panel: `Downloads` lists Chrome's item
    before the save panel gives it a path (Ardia's bug, fixed in 0.2.43-nightly.3). Not tried in Ray. Fix: list a
    download once it has a path, drop one cancelled before it had one. Found 2026-10-29.
14. **Reserved keys short of Helium's set.** `Shortcuts.isReserved` lacks Developer Tools (⌥⌘I), F12 and Search Tabs
    (⇧⌘A), so a page that cancels keydown can keep them (Ardia `dd242aac`). Found 2026-10-29.
15. **JumpCloud Go can't sign in from Ray itself (relayed through Chrome since 2026-10-29).** Its extension
    (`jdoahkhfkeipblhbhppmcbdgapeoaopa`, same 3.3.5 in Arc and Ray) asks JumpCloud's native host
    (`com.jumpcloud.jumpcloudgo`) for the sign-in token through `runtime.sendNativeMessage`. Ray finds the host: its
    manifest is in `/Library/Google/Chrome/NativeMessagingHosts`, which Helium's `scan-chrome-native-messaging-hosts`
    reads. But the host (`/opt/jc_user_ro/JumpCloudGo-Chrome`, agent 2.200.0) checks who launched it. It takes
    `proc_pidpath` of its parent (Chrome's browser process), runs `/usr/bin/codesign` on that app, and compares the
    identifier and Developer ID team against a fixed list: Chrome (`com.google.Chrome`, EQHXZ8M8AV), Arc, Island,
    Brave, Firefox, Edge, Amazon WorkSpaces. Anything else gets "Cannot validate parent process" for the token (its
    `info` call still answers). Ray is `dev.shanus.ray`, signed "Ray Code Signing" with no team, so it can never
    match. Chrome Dev, Beta and Canary (`com.google.Chrome.dev`…) fail the same way (the owner's Chrome is Chrome Dev
    158), and stable Chrome passes. It is not Local Network Access: the login page's `http://localhost:1028` path is
    Android-only, and on a Mac the page talks only to the extension (`externally_connectable`). Ray can't pass the
    check honestly, since passing as another browser would defeat the company's device check.

    **Workaround:** Settings › Passwords › "Sign in with JumpCloud Go through Chrome" (`jumpCloudRelay`, off by
    default, `Host/JumpCloudRelay.swift`). On JumpCloud's /login page, Ray starts real Google Chrome (signature
    checked: `com.google.Chrome`, team EQHXZ8M8AV) on its own profile (`<data>/JumpCloud Relay`, 0700) over
    `--remote-debugging-pipe`. Chrome loads the console's own login page headless (`--headless=new`, ordinary
    Chrome's user agent and client hints, no window, no Dock icon, never activated, so a full-screen Ray stays on its
    Space). On reaching /userconsole, Ray copies only jumpcloud.com cookies in and reloads the tab.
    - 2026-12-10: the relay runs in Little Ray and in sign-in pop-up windows (`RelayHost`). Little Ray shows its status in
      `RelayStrip`; a pop-up's notes show in its opener's window. The "Finish signing in in Chrome" fallback isn't checked in a
      Little Ray.
    - 2026-12-02: Argo CD (Dex SAML) sometimes ended on the console after the relay: the login page rewrote its
      address before Ray read it. The page script now reports the first address (`jumpCloudFlow`). The race itself
      isn't forced by a check, only the report arriving.
    - An app's sign-in (`context=sso`, such as a SAML app) goes on to the app's `https://sso.jumpcloud.com/` plus
      `redirectTo` instead, since the login page doesn't forward an existing session.
    - An app whose policy asks for JumpCloud Go again sends a signed-in user to `/login/stepup?…mfaType=durt`. That
      relays too since 2026-11-11 (Argo CD). Whether Chrome's fresh check satisfies the app still needs the owner's
      real try.
    - If headless doesn't sign in within 10 s, it starts again in a small visible Chrome window. In full screen, Ray
      shows "Finish signing in to JumpCloud in Chrome" with a button instead of switching Spaces.
    - Set Up… installs the extension into that profile once.

    The owner's company sign-in worked end to end on 2026-10-29 with the visible window (JumpCloud Go finishes by
    itself, no Touch ID). The headless run still needs its real try; the native host's parent check should see the
    same signed Chrome executable.

    Follow-ups: the relay clears all of jumpcloud.com's site data in Ray before importing, because the engine's
    `ac_cookies_import` keeps cookies Ray already has and `ac_site_data_clear` is the only delete. The visible
    fallback still shows a second Google Chrome in the Dock while it runs. A Chrome policy that turns off remote
    debugging (`RemoteDebuggingAllowed`) makes Ray say Chrome didn't answer, and one that turns off headless mode
    (`HeadlessMode`) costs a fallback. Real fix: settle the bundle id, then ask JumpCloud to add Ray's identifier and
    team to the host's list. Ray's team is the free Apple Development one (96AWMN4CQ6; no Developer ID, owner
    2026-11-03), so they may refuse, and the relay stays. Found 2026-10-29.
16. **Tab rename details.** Arc's row tip says "Double-click to rename" once (Cra copies it); Ray shows no hint. A
    favorite's name is typed in a lifted row under its tile (Ardia and Crest use a sheet): worth a look by hand. A
    double click on an unloaded tab loads it and keeps the field focused in the hidden test window; not yet tried in
    a key window, where the page could take focus as it loads. Fix where needed in `SidebarView.beginRename`. Found
    2026-10-29.
17. **Extension popup details.** The popup window has no arrow (a system arrow would be filled with a colour Ray
    can't know the page paints; Crest leaves it out too) and is centred under its button rather than following
    Chrome's edge alignment. Escape is taken by the popup window before the page sees it (Ray's render view doesn't
    hand an unused Escape back), so a popup's own Escape handling (closing its menu) closes the whole popup. Fix:
    route the extension view's unhandled keys back to `ExtensionsController`. Found 2026-10-29.
18. **Keychain prompt on every new build or update.** "Ray Safe Storage" asks for the login password once per build
    (and per Sparkle update for friends), "Always Allow" included: the item's partition list keys apps without a
    Team ID by cdhash, and "Ray Code Signing" is self-signed, so it has none. Fix: an Apple-issued certificate
    (the owner's Apple Development certificate, since 2026-10-29; no Developer ID, owner 2026-11-03), then one last
    prompt. Found 2026-10-29.

19. **Search pane gaps.** Only a built-in engine can be the default (Chrome and Ardia allow a custom one); no
    suggestions inside a scoped site search; letter marks instead of engine icons (no icon fetching); pages that
    search through Chrome itself ("Search Google for …" in the right-click menu) still use Google, because Ray keeps
    its own engine list rather than Chrome's TemplateURLService (`ac_search_engines_list` can't set a default).
20. **Privacy pane gaps.** It lists only permissions that already differ from the default (Site controls sets the
    rest); origins with wildcard patterns don't show (the engine leaves them out); an extension's "On specific
    sites" can't add sites (`ac_extensions_configure` has no host list); Chrome's Site settings pages aren't trimmed
    from `resources.pak`, only routed to the pane.
21. **Passwords pane gaps.** "Never saved" can't gain entries from Settings (no engine call to add an exception); the
    real Touch ID prompt, save and open panels and 1Password's "Add browser" with the signed Ray aren't tried by
    hand.
22. **Two sets of Settings data rows.** `SettingsDataRows` (Privacy, Extensions) and `SettingsDataViews` (Passwords,
    Autofill) were built in parallel and overlap (item rows, confirm sheets; the latter's are `SettingsRecordRow` and
    `SettingsRecordConfirm`). Fold into one.
23. **A page's "Leave site?" doesn't cancel a window close cleanly.** `windowDidCancelClose` isn't implemented, so
    the window keeps its closing flag after the page cancels.

24. **Unloaded tabs no longer fade by default.** Ray used to dim every Today tab whose page wasn't loaded; that is
    now Settings › Tabs and sidebar › Fade icons of unloaded tabs, off by default (Arc's look, Ardia's default).
25. *(Done 2026-12-02: test instances survive a closed log pipe; see Done.)*
26. **Settings › Tabs/Appearance/Shortcuts not felt by hand.** The reorder haptic, forced light/dark across the app,
    and "Always" scroll bars in Ray's own sidebar and Settings were checked by state and snapshots only.

27. **Shortcut editor gaps.** The "Copy the page's link with ⇧⌘C" switch keeps its title after Copy URL is rebound (it
    only sets the default now); no "Changed" or "Conflicts" filter (Ardia has them); the Settings search doesn't find
    single commands; moving Close Tab off ⌘W also stops ⌘W closing the Settings window, without a warning; recording
    by real keyboard and non-US layouts aren't tried by hand.
28. **⌘W on the last Today tab with only pinned tabs or favorites left: no check.** Ardia closed the whole window
    there and fixed it to keep the window, as Arc does (0.2.43-nightly.5, `d8e1098b`). Ray's code keeps it
    (`activateNeighbor` → `showNothing`, nothing shown, the sidebar forced out; a second ⌘W closes the window; read
    2026-11-23, docs/ARC-BEHAVIOUR-AUDIT.md). Arc shows a centred "Search or Enter URL…" bar there instead. Left: a
    check. Found 2026-10-30.
29. **Private-window guard lives in Host only.** Ray's engine (Ardia 0.2.42) lets most `ac_*` calls run with
    `offTheRecord` unchecked and relies on Host to refuse; Ardia's engine-4d8c64033b08 refuses every call for a
    private profile unless it is marked `kAllow`, rejects empty args for sensitive calls, and zeroes decrypted
    passwords (two new patches). Fix: take that engine (`docs/ARDIA-WATCH.md` item 1). Found 2026-10-30.

30. **Folders: what's left.** (Found building Today folders, 2026-10-31.)
   - A Today tab reopened with ⇧⌘T comes back outside its folder: `ClosedTab` keeps `parentID` but `reopen` only
     uses it for pinned tabs. Fix in `BrowserWindowController.reopen` (Today: back into the folder if it's still there).
   - File › New Folder and the command bar still make a pinned folder only; a Today folder comes from a tab's menu
     (Add to Folder › New Folder) or an extension. Grouping several tabs at once waits for Select several tabs.
   - An extension that groups a pinned tab or favorite sees it taken out again (Chrome never groups a pinned tab;
     Ray's pinned tabs aren't Chrome-pinned underneath, `placeTab` is unused, so `tab.pinned` reads false for them).
   - Chrome's saved tab groups service (`TabGroupSyncService`) still runs: a moment after launch it writes back the
     look it saved when a group was made. `TabGroupSync` pushes Ray's look over it for 5 s after making a group; turning
     the service off in the engine would remove the race.
   - Close Tabs has no undo note yet (⇧⌘T and History › Recently Closed bring tabs back): `notes.show(Note(…, spot: .bottom))` with an Undo button.
   - The folder icon has no accessibility label; Change Icon's grid has no arrow-key navigation, and an emoji icon
     (kept from before 2026-10-31) can't be picked again (Arc's set is symbols only).
   - Not yet tried with the real Claude extension (needs the owner's sign-in in their own Ray).

31. **`settings-page-address-bar` is flaky** (2026-10-31/11-01): it failed twice in a row on one run and passed in
    the full suite and alone right after. Its own instance reads the setting a moment after launch; if it fails
    again, look at the timing of the one-time `pageToolbar` move.
32. **Not yet on the panels' look:** extension popups (their own window; could take the panels' corners, shadow and
    motion), and the dead Import from Arc confirm (`importFromArc`, no menu item reaches it).
33. **Peek from a background window: not tried.** With the sidebar hidden, hovering the left edge of Ray's window
    while another app is in front likely slides the sidebar out (`pointer(at:appActive:)` only narrows the reach to
    the window's own edge strip). Ardia stopped this (0.2.44-nightly.2, its issue #698): peek only while the app is
    active; a hover from the background opens when Ray comes forward with the pointer still there. Fix in
    `BrowserWindowController`'s peek code.
34. **Row menus (2026-11-03), what's left:** a folder's Delete moves its tabs up a level (Ray's old Delete Folder;
    Arc's may take them with it, not checked against Arc); Move to ▸ has no Favorites (Add to Favorites does that)
    and no other windows or Spaces; a tab's own icon shows in the sidebar only (the command bar, Recently Closed and
    the page toolbar keep the favicon); Edit Pinned Page › Edit… pins only http(s), chrome and about addresses, and
    a typed phrase pins its search page; Duplicate of an unloaded tab or a folder makes unloaded copies (no history).
35. **Engine calls a page with no certificate yet a certificate error.** `SecurityInfoFor` (`ac_tab_info.mm`) reads
    the visible entry, and a pending https navigation has no certificate, which it reports as `certificateError`
    (Chrome's `SecurityStateTabHelper` says none). Ray reads levels through `ConnectionLook.level`, which treats one
    with no errors as none. Fix in the engine (`engine-ray` fixup), then drop the workaround. Found 2026-11-03.
36. ~~No preconnect: a site's first visit paid DNS, connect and TLS after Enter~~ (Done 2026-11-23: the command
    bar's top row preconnects as you type, `ac_preconnect`, and network prediction is on by default; check
    `bar-preconnect`).
37. **Full-screen Ray once hid some menu bar items** (2026-11-04): with Ray full screen, Stats' RAM and CPU, Maccy and
    one more status item were gone while Ray was in front (Chrome and Arc full screen showed them), though the menu bar
    had room. Leaving and re-entering full screen fixed it. Not reproduced. Lead: a window restored into full screen at
    launch (a relaunch or update) before AppKit's launch finished; check Ray's window restoration and full-screen entry
    against Chrome's next time it happens.
38. **Low disk space likely crashes Ray** (not tried): Chrome's storage pressure bubble dereferences a `BrowserView`
    the engine's browsers don't have. Ardia fixed it in engine-38b319abda74
    (`chromium-storage-pressure-bubble-without-browser-view.patch`, 0.2.44); take it with Ardia's engine or as an
    `engine-ray` fixup. Found 2026-11-05.
39. **macOS 27: the green button's Move & Resize / Fill & Arrange may crash** (not tried): a submenu's parent item
    targets NSMenu with `submenuAction:`, which macOS 27's NSMenu no longer implements (Ardia 0.2.44, `9e5b115b`).
    Fix: add an empty `submenuAction:` to NSMenu at launch when it's missing. Found 2026-11-05.
40. **Password prompt gaps** (2026-11-05). The fill dropdown and "Suggest strong password" are Chrome's popups,
    drawn by the engine; no hidden test instance ever got one (`didShowAutofillSuggestions` never fired, by manual
    fallback, a click or with the window key and on screen), so whether they show in Ray is untried by hand. The
    prompt can't show the password (the engine gives only its length) and there's no key icon to bring a dismissed
    prompt back (Chrome's omnibox has one). No "Passwords" manual fallback (Ardia's `autofill passwords` command).
41. **In 0.10.0's engine (not built yet; the click gate comes with v0.2.48 (pagesPickDisplayMedia)): Any page can open Chrome's screen-share picker without a click** (security, not tried). Ray has no picker of
    its own (Chrome 6) and no `getDisplayMedia` shim, so a page calling it while loading, or from an about:blank
    iframe, gets Chrome's picker, whose live ScreenCaptureKit thumbnails can flood replayd/tccd with permission
    checks (it froze input on the owner's Mac in Ardia's test). Ardia's engine now refuses native display capture
    unless the host's picker asked (`b18165de`, v0.2.45). Fix: that engine (`docs/ARDIA-WATCH.md` item 1a) or an
    `engine-ray` fixup, then a picker behind a click; add a check. Found 2026-11-10.
42. ~~**Command bar: arrowing moves only the highlight.**~~ (Done 2026-11-10: ↑ ↓ and Tab put the row in the field,
    Escape restores what you typed.)
43. **In 0.10.0's engine (not built yet; v0.2.48 turns glic off): Engine leaves Gemini in Chrome (glic) on.** Helium keeps `kGlic`, so every tab carries glic's tab features
    (an Ardia crash, #954, was in one's destructor). Fix: disable the glic features in `ac_main_delegate.cc`
    (Ardia `0365b06a`). Found 2026-11-10.
44. **Same-site link clicks may flash blank for ~60 ms** (not tried): the RenderViewHost swap hides the old page view,
    which drops its compositor before the new one draws. Ardia's `chromium-keep-old-frame-on-swap.patch` (v0.2.45)
    keeps the old frame. Also likely shared, not tried: Apple Store guest checkout ending on "Page Not Found"
    (`chromium-widevine-without-cdm.patch`), and on macOS 27 a window dragged to another display sliding or shrinking
    after the drop. Found 2026-11-10.
45. **Autofill prompt gaps** (2026-11-05). The address and card fill dropdown is Chrome's popup, drawn by the engine,
    untried by hand (as 40). Only cards saved on this Mac are asked about: the engine drops Google Payments' upload,
    IBAN and offer bubbles, so IBANs are never saved. No icon brings a dismissed prompt back, the address prompt can't
    be edited before saving (Chrome's has Edit), and a card's explanation ("To pay faster…") is left out.
46. **Page prompt gaps** (2026-11-05). Quitting from the Dock, at logout or for an update goes through
    `applicationShouldTerminate`, which answers "now": whether the engine still asks about running downloads there is
    untried. A dismissed "Pop-up blocked" note can't be brought back for that page (Chrome keeps an omnibox icon; Ray
    has none). "Exit Page" and "Quit" are filled red (`PanelButton`'s destructive look), not the mock's red text. The
    hang check waits for the engine's real 15 s monitor (no shorter test switch).
47. **Tab details gaps** (2026-11-05). The sound mark's playing state is untested: test instances run with
    `--mute-audio`, under which no page ever counts as audible, so `tab-sound` covers muting and the mark's click
    only. The mark goes at once when sound stops (2 s after, the engine's hold) rather than fading over Chrome's 1 s,
    and the title slides over without animation. The link preview moves to the other corner as Arc's does, not
    down off the page as Chrome's, and grows to the page's width at once (Chrome animates it over up to 150 ms); it hasn't been tried with a right-to-left address. The history list has no Chrome "chapter stops" (other sites further back) or favicons for pages the
    favicon store doesn't hold (private windows: none).

48. **Bookmarks panel gaps** (2026-11-05). No drag: rows can't be reordered or moved between folders in the panel,
    nor dragged into the sidebar to pin (the sidebar takes no drops from outside it; Add to Pinned does it from the
    menu); moving is Bookmark Manager's (Chrome's page). Bookmark This Tab… puts new ones at the end of the bookmarks
    bar with no folder choice (Chrome remembers the last folder). No bookmarks bar, on purpose. No Export Bookmarks
    (engine call `ac_bookmarks_export_html` comes with the next engine, Chrome 16 above). Fix: a drag source on
    `BookmarkRowView` and `ac_bookmarks_apply`'s `move`, plus outside drops on `SidebarView`.
49. **Automatic picture in picture gaps** (2026-11-10). Chrome's rules decide: a video pops out only while it plays
    with sound (a muted video never does), on https or a file, and Chrome's safe-URL check comes first; a call
    (camera or microphone) pops out only on sites that ask for it (Meet does); never in a private window (Chrome's
    incognito rule). Leaving the window counts only when it's covered, minimised or on another Space (its
    occlusion), not when another app is merely in front; Arc's exact rule there is unconfirmed. Coming back closes only a PiP Chrome opened by itself: one opened by hand stays (Ardia
    and Crest close it too). The video route is untested in checks (test instances run with `--mute-audio`, so no
    page is audible); `auto-picture-in-picture` covers the call route on Chrome's fake camera. No "back to tab" or
    sidebar control for the PiP window beyond Chrome's own.
50. **Tab to Search gaps** (2026-11-10). Arc's built-in site searches aren't listed in Settings › Search, so they
    can't be turned off or edited (a site search of your own with the same keyword replaces one). A site search of
    your own takes its icon's colour only once that icon is cached (its front page visited), else the profile's.
    The unscoped field keeps the magnifier; Arc shows the default engine's icon there. Fix: list the built-ins in
    `SettingsSearchPane` with a switch each; fetch the icon by host.
51. **Screen sharing gaps** (2026-11-10). Chrome's floating share bar is hidden by Ray after it appears (found by its
    shape: a borderless views widget at the status level on every Space); an engine fixup that skips it when Ray's
    grant applies would be cleaner (next engine rebuild). Windows and screens need macOS Screen Recording permission;
    Crest's way (macOS's own content-sharing picker, no permission) needs engine work (a `DesktopMediaPicker` that
    opens `SCContentSharingPicker`). Capturing Ray's own window goes through macOS (`window:<id>:0`): unverified in
    tests (no permission there), check on a real Mac. Extensions' `chrome.desktopCapture` still gets Chrome's
    picker. Shares started without Ray's picker show as "Sharing your screen" (Ray can't tell the kind). The note
    shows only in windows of the sharing tab's profile; Chrome's tab-sharing infobar stays undrawn.
52. **In 0.10.0's engine (not built yet; v0.2.48 has the CloseContents fix): Closing a window frees its tabs 4 s late** (engine, not tried; from Ardia `cba28a9c`, 2026-11-11). Ray's
    `ac_web_contents_delegate.mm` `CloseContents` drops a page's unload-done reply while Chrome closes the window,
    so the close waits on two 2 s fallback timers: the tabs are saved as lone closed tabs (reopening right after
    loses Back/Forward) and a private window's session outlives it by 4 s. Fix: an `engine-ray` fixup calling
    `BrowserWebContentsDelegate::CloseContents(source)` when `CanCloseContents` is false (next engine rebuild).
53. ~~**Auto Picture in Picture ignores switching apps**~~ (withdrawn 2026-11-13: Ardia reverted it in `2acfd1df`,
    its #1236: popping out on any app switch took the video away from a user watching it beside another app or on
    a second display. Ardia now pops out only when the window is out of sight, which is already Ray's window sight.)
54. **Extensions allowed in Incognito may not show in private windows** (not tried; from Ardia `df9b9c0e`,
    2026-11-12). Ardia listed only `"incognito": "split"` extensions there. Check that Ray's private window shows a
    spanning extension allowed in Incognito (tile and popup) and that its Options opens in the normal window.
55. **In 0.10.0's engine (not built yet; v0.2.48 has the Web Store icon fix): Web Store install fails when its icon can't be fetched** (engine; from Ardia `246e5e77`, 2026-11-12). Chrome's
    `WebstoreInstallHelper` ends the install with "Image decode failed" if lh3.googleusercontent.com is blocked or the
    icon won't decode. Fix: Ardia's `chromium-webstore-icon-optional.patch` (install with the default icon) at the
    next engine rebuild.
56. **Sidebar resize leftovers** (2026-11-12). No keyboard or VoiceOver way to resize (Crest: an adjustable handle,
    20 pt steps; Chrome's side panel: arrow keys).
    Dragging far past the minimum doesn't hide the sidebar (Arc may; not measured). With scroll bars set to Always,
    the strip covers the outer 6 pt of the sidebar's scroller. The real cursor over the strip's 2 pt on the page
    hasn't been seen by eye (Chrome sets its own there). Hidden pages sit out the drag's steps and take the
    settled size once (`PageContainerView.defersHiddenPages`, as on ⌘S).
57. **Tab switch and ⌘S cost that is left** (2026-11-12, docs/PERFORMANCE.md). Each ⌘S frame still pays AppKit's
    tracking-area and tooltip refresh for every sidebar row (the sidebar's frame moves, so AppKit marks the whole
    subtree dirty: about 15 % of a frame's main thread with 15 tabs); fixing it means moving the sidebar by a layer
    transform, which changes hit testing mid-spring. A switch still copies the tab left through the engine's
    `copyPicture` on the main thread (a memcpy of the page's bitmap, ~2 ms) for the ⌃Tab card.
58. **Host memory steps up ~21 MB once, then grows ~0.4 MB per 12-tab cycle** (2026-11-12, performance review). After
    roughly 40-60 tabs opened and closed the footprint jumps and stays (v0.7.0 too, so the engine's allocator or its
    per-tab data, not Ray's UI; Chrome also keeps a 10,000-object zombie treadmill in the browser process). Not
    chased further: it needs Chromium-side tools (memory-infra traces) and an engine rebuild to change. Ray's own
    leaks (closed tabs' ⌃Tab pictures, per-tab bookkeeping) are fixed; `heap`/`leaks` can't see Ray's objects.
59. **In 0.10.0's engine (not built yet; v0.2.48 has the pref-hash key-change patch): Extensions may vanish when the Safe Storage key changes** (engine, not tried; from Ardia `004fcffc`,
    2026-11-13). Chrome checks each installed extension's `extensions.settings` entry and developer mode against a
    tracked-pref hash encrypted with the Safe Storage key; once encrypted hashes exist, a profile hashed under an
    earlier key fails every check at its next load and Chrome removes all its extensions with no message. Ray's own
    `SafeStorage` move (mock keychain → "Ray Safe Storage", Ray 0.1 data dirs) changes exactly that key, as would a
    recreated keychain item. Check: a 0.1-era data dir with an extension, migrated, still has it. Fix: Ardia's
    `chromium-pref-hash-safe-storage-key-change.patch` (fall back to the pref's HMAC, re-hash with the current key) at
    the next engine rebuild.
60. **Upscaled video crashes after ~36 min** (engine, not tried; from Ardia `0998bfa6`, 2026-11-13). Ray's engine has
    Ardia's video upscaler on by default (`ac_video_upscaling.mm`); macOS's upscaler leaked one object per frame
    through the synchronous VideoToolbox call until a system pool ran out (~36 min at 30 fps, 18 at 60) and the GPU
    process died. Fix: Ardia's `ac_video_upscaler_job.mm` rewrite (async VideoToolbox call) at the next rebuild.
61. **A tab switches on mouse up: not so** (2026-11-13; corrected 2026-11-23). `SidebarRowView.mouseDown` and the
    favorite tile's already call `onClick` at the press (since `feat: rename tabs`), as Chrome, Safari and Ardia 0.2.46
    do; only a plain click on a selected tab waits for the release. Left: a check that a press alone switches.
62. **Search suggestions are fetched outside the engine** (2026-11-13). `Suggestions.swift` asks the search engine through an
    ephemeral `URLSession` (macOS's identity, no cookies). Ardia moved its fetch into Chromium (`7c854a06`,
    `ac_search_suggest.cc`) after Google showed some users its "unusual traffic" page, and stopped asking from
    private windows at all. Ray's way is more private; watch for the same reports before changing it.
63. *(Done 2026-11-23: closing a tab shows the tab used before it; see Done. The number stays for references.)*
64. *(Done 2026-11-23: Back on a tab a link opened closes it and returns to its opener; see Done.)*
65. **Pages may stay blank under a same-size window** (2026-11-16, not tried; from Ardia `fcbf63f61`, its #1930).
    Chrome's `WebContentsOcclusionCheckerMac` guesses a window is covered when another browser window above contains
    its frame and pauses its pages; with same-size windows the guess goes stale and the pages show only their
    background colour. Ray passes `MacWebContentsOcclusion` off only in background test launches (`main.swift`).
    Ardia's fix adds `MacOcclusionForceShutoff` to `--enable-features`, but in Chromium 156's source that feature's
    `ShutoffType` param defaults to `kNoShutoff`, which keeps the guess on: Ray would need
    `MacOcclusionForceShutoff:ShutoffType/1` (off on macOS 26+). App-side, one argument; reproduce first (two
    windows of the same size, one over the other).
66. *(Done 2026-11-23: `--keep-old-history`; imported history older than 90 days now arrives and stays. See Done.)*
67. **Video upscaling stays on in a tab being shared** (2026-11-17, not tried; from Ardia `1befa3e8`). Ray's engine
    upscales video by default and Ray never calls `RayCoreEngine.setVideoUpscaling`; in Ardia, upscaling in a shared
    tab turned Meet's presentation preview black. App-side stopgap: upscaling off while `ScreenShares` has a share;
    the per-tab gate comes with the next engine rebuild.
68. **A window back from another Space may show a blank page for 2–3 s** (2026-11-19, not tried; from Ardia
    `78e5e2f1`, its #662). An occluded window's page loses its compositor and stays blank until the renderer draws.
    Fix: Ardia's `chromium-keep-compositor-on-occlusion.patch` (held up to 10 min, released under memory pressure)
    at the next engine rebuild, or as an `engine-ray` fixup.
69. **Google Endpoint Verification can't report the device** (2026-11-19, not tried; from Ardia `e8e242d8`, its
    #1088). Helium builds answer `chrome.enterprise.reportingPrivate.getContextInfo()` with nothing, so Workspace sites
    behind context-aware access stay blocked. Fix: Ardia's `chromium-enterprise-context-info.patch` (applies to
    Ray's 156 tree) as an `engine-ray` fixup or at the next rebuild.
70. **No pointer to the active tab when it's scrolled out of the sidebar** (2026-11-19; Dia's, Ardia 0.2.47-nightly.6).
    A pill at the list's edge that glides there on click. App-side in `SidebarView`; not Arc's, owner's call.
71. **Google Meet may not show the presenter's own preview** (2026-11-20, not tried; from Ardia `18c69f8b`, its #2146).
    Ray's screen-share picker answers `getDisplayMedia` through desktop getUserMedia, which never binds the page's
    `CaptureController`; Meet's `getSupportedZoomLevels()` then throws "Not actively capturing", so the presenter's
    preview and annotation bar never appear (others still see the share). Fix in `page_script.js`: remember the
    track a controller got and answer `getSupportedZoomLevels()` as Chrome does (empty list for a tab,
    NotSupportedError for a window or screen).
72. **No developer bar on local sites** (2026-11-20; Arc's, Ardia `6e30c0d2`). Arc's striped bar on localhost pages
    with the full address, Copy URL, Console and Inspect when the address lives in the sidebar; Ardia adds a per-site
    switch in Site controls. Mock first; owner's call.
73. **Arc behaviour audit gaps** (2026-11-23, docs/ARC-BEHAVIOUR-AUDIT.md has the evidence, Arc's and Ardia's
    behaviour and a ranked list). Fixed the same day: ⌘L Return, page full screen, the close successor, ⌃Tab and
    unseen tabs, the empty bar's order, the list following the active tab, Clear Today's rules and key, ⌥⌘↓/↑, ⌥⌘V,
    ⇧⌥⌘C, ⌘Z on by default, ⌘-click on Back/Forward, ⌘↩ in the bar, ⌘T/⌘L closing the bar, sidebar clicks through
    the bar, a double click on empty sidebar space. Left:
   - Links from a pinned tab or favorite to another site move the pinned tab away (Arc: Peek, or a new tab with Peek
     off). Needs an engine hook for same-tab link navigations (none in `RayCore.h`), so it waits for the engine work.
   - Pop-up windows (landed 2026-11-23) don't show Ray's save-password, save-address or permission prompts for their
     page: those are the main window's delegate calls, and `PopupWindow` doesn't take them yet (Ardia sends the
     password prompt to the opener's page and asks permissions in a sheet). No setting to open pop-ups as tabs
     (Ardia's "Open pop-ups as tabs").
   - ⌘N never opens a second normal window (`openMainWindow` brings the one forward); so no tab dragged out to a new
     window either.
   - Today archives only at launch, only unloaded tabs, counted from when a tab was last selected; what it archives
     vanishes (Arc keeps an Archive).
   - Keys Arc has that Ray doesn't: ⌘. for keyboard focus in the sidebar; Back to Pinned URL has no key (Ardia ⌘↩).
   - Command bar: no way to remove a suggestion (Arc's ⌘⌥⌫ or a row's ✕); Tab with nothing typed doesn't open the
     actions list.
   - Sidebar: closed folders spring open under a drag (Arc stopped that); a favorite tile ignores a middle click.
     (Drops and ⌥-drag landed 2026-11-23; ⇧⌘C strips trackers since 2026-12-02.)
   - Clear Today keeps at most 25 tabs for ⇧⌘T (`ClosedTabs.limit`); a bigger clear loses the oldest.
75. **Helium's defaults against Chrome's** (2026-11-19, audit of the 156 engine's Helium series, read from the
    patches, not run; recheck on Helium 0.22). Third-party cookies:
    allowed now, by the engine's default and in profiles that never chose (Done). Other differences pages can notice,
    most likely to break first:
    - Web Push dead (Helium's `disable-gcm`, and Ray's `chromium-helium-web-push-off.patch`): no Slack, Gmail or Teams
      notifications while their tab is closed. Fixing it talks to Google's GCM: owner's call.
    - Fingerprint noise on (`helium/core/noise/*`, pref `helium.noise.enabled` true): canvas readback, audio output
      and `hardwareConcurrency` are nudged; can upset captcha and anti-bot scoring and canvas round trips. Ray can turn
      it off at run time (`setBoolPreference`).
    - FedCM sign-in never shows (`helium/core/disable-fedcm-bubble.patch`): Sign in with Google one-tap and other
      FedCM prompts. Skip the patch.
    - WebRTC IP policy `default_public_interface_only` (`helium/core/webrtc-default-handling-policy.patch`): LAN
      peer-to-peer tools fail, calls relay more. A string pref: engine change.
    - Smaller: WebOTP and Digital Credentials off; Privacy Sandbox APIs denied; HTTPS-First balanced mode on;
      one-language Accept-Language; no Web Speech (no Google API key); no Reporting API; Shift + right-click skips the
      page's menu; weaker autofill form detection; Battery API answers defaults; translate offers, search suggestions
      in Chrome's omnibox, alternate error pages, hyperlink auditing and `canMakePayment` off.
76. **Link from another app into a full-screen Ray: blank window, dead tabs** (2026-11-13, a colleague's recording,
    Ray 0.9.6). Clicking a link in Slack's full-screen app swiped to Ray's full-screen Space. Ray showed no active tab
    (the "no page" grey, no row highlighted), and the new Today tabs kept their bare URLs and globe icons; clicking them
    did nothing; ⌘T worked. Lead, not confirmed: `BrowserWindowController.load` ignores `openTab` returning nil, which
    RayCore does when the window's Browser won't admit tabs (`AdmitsTabsFor`: closing, close allowed, quitting) or
    `Navigate` gives no contents; `select` then returns early, so nothing shows. Ruled out in hidden instances: window
    sight/occlusion, a closed window, all tabs closed. Not reproducible without real full screen and Spaces. Next: a
    count-only log line for a refused `openTab` (needs `openTab` declared nullable in RayCore.h, an engine change),
    the `[ray]` stderr from a repro, and, if confirmed, opening the links in a fresh window when the engine refuses.
77. **Little Ray leftovers** (2026-11-24). A link that launches Ray still opens as a Today tab (the launch path is
    #76's; only links to a running Ray go to Little Ray). Files from Finder stay Today tabs. Escape closes it only when
    the page didn't use the key. No Arc archive of closed ones (Recently Closed instead). Open in ‹Space› on a Space
    with its own profile opens the page there afresh (a tab can't change profile), without its history. Whether it opens over another app's full screen without a swipe is
    checked by hand (hidden instances never activate or change Spaces). Its ⌘O, ⇧⌘C and ⌘W go through the menu only while it is key, which
    hidden test windows never are: `little-ray` drives its controls directly, so the key routing is checked by hand.
78. **Spaces leftovers** (2026-11-24). Spaces are reordered by their menu's Move Left/Right only, not by dragging
    footer icons; clicking a Space's name doesn't collapse Pinned (Arc's); the theme is one Window colour (Arc's
    gradient of several isn't), and a Space's Light/Dark sets the window, not pages' `prefers-color-scheme` (macOS's
    or the app setting decides that). The emoji picker's search uses Unicode names, not macOS's keywords. The accent is app-wide while a Space shows (one normal window), so a private
    window takes it too. Today folders in a Space on a profile of its own stay plain folders, not Chrome tab groups
    (a group lives in one profile's window). Delete Space's tabs reopen from Recently Closed without their history,
    into the Space you're on; a deleted Space's profile keeps its data on disk. Moving a tab to a Space on another
    profile closes it and it reopens there on its next use. ⌃Tab walks tabs of every Space, and picking one changes
    Space. Arc's profiles import into the default profile; Air Traffic Control (#12) and "Turn into Space" (#10)
    wait. Hidden test instances draw no rows (AppKit skips an off-screen window), so whether a switch's rows draw
    is checked by hand. Hidden test instances can't swipe with a trackpad: `spaces` drives the swipe through its code path
    (`space swipe`), so the feel of a real two-finger swipe is checked by hand. Fixed 2026-11-27 (audit against
    Circa, Open Arc, Phi): ⌘1–9/⇧⌘] crossing Spaces, ⌘W in an empty Space closing the window, tabs lost moving to or
    changing a profile, a cancelled new Space leaving tabs running, the form staying over another Space, Delete Space
    losing history; then a switch mid-drag or mid-rename, a page in a background Space pulling you there, Delete
    Space not undoable, a swipe's colour ignoring Light/Dark and strength. A Space's Light/Dark sets the window's
    look only once the switch lands (mid-swipe the sidebar keeps the old one's).
79. **Profiles leftovers** (2026-11-25, owner's picks of `docs/mocks/profiles.html`). Not built, by the owner's
    choice: a private window per profile (⇧⌘N is always Default's private side), extensions per profile in site
    controls and their toolbar (they follow the first profile used), the command bar ranking the profile you're on
    first, and New Profile without a Space (New Profile… makes one with a Space). Fixed 2026-11-25: extensions,
    downloads, the command bar's history, the password and autofill switches and the JumpCloud relay follow the
    Space's (or the tab's) profile. Still on the default profile only: zoom levels adopted at first launch, Settings ›
    General's download folder, Recently Closed pruning on history deletion; a closed tab reopened after its Space was
    deleted loses its history; Chrome asking for a new window of a profile not on screen gets the current one.
    Copy to Another Profile… copies passwords, history, addresses and (as store pages) extensions, not sign-ins
    (the engine has no cookie export) or cards (each number needs its own re-auth). Arc's profile colours
    and avatars aren't imported (Ray's profiles start grey). Deleting a profile deletes the engine's copy only after
    loading it; a profile whose Spaces were all deleted stays in Settings › Spaces until deleted there.
81. **Test suite in one go** (2026-12-03). The runner now resets between checks (`reset 6`), every DevTools call and
    check has a deadline, and the order-dependent checks set up their own state; each pair that failed in a full run
    passes. Not yet seen: one full run green, because the display slept during the night runs (run it with
    `caffeinate -d` and the test window on the visible desktop). Under load, ⌘T and ⌃Tab stalled the main thread
    110–170 ms in `long-session` (none when run alone): worth a look with Instruments.
80. **App icon leftovers** (2026-11-25). The chosen icon shows in the Dock (running or not) and the app switcher, but Finder, Launchpad, the Applications folder and Spotlight keep the default Neon CRT: a custom Finder icon would write into the signed bundle and break its signature (Ardia, Circa and Crest keep the default there too). The icon is reapplied at every launch, so a Sparkle update keeps it. The `.icon` drafts in `Branding/alternates/` were written as files and never opened in Icon Composer by the owner: check what it draws differently (glow, glass). Themed icons don't switch by season by themselves. Hidden test instances can't see the Dock: `app-icon` checks the plug-in's files, the preference and the notice, so how the Dock draws it is checked by hand.

82. **Arc daily flows, second pass: what's left** (2026-12-02, docs/ARC-BEHAVIOUR-AUDIT.md "Second pass"). Fixed the
    same day: history over a relaunch, sleeping tabs in the command bar, ⌘W on the last awake tab, Little Ray and
    pop-up page keys, the bar on a click of the active tab, scroll per Space, New Folder with the sidebar hidden,
    ⇧⌘J, trackers on ⇧⌘C, a closed selection and folder tabs on ⇧⌘T, ⌘G with the find bar closed, launch on an empty
    Space, a peek sliding away mid-rename. Left:
   - Today still archives only at launch, and what it archives vanishes (owner 2026-12-02: leave as is).
   - Pages keep ⌘S, ⌘D, ⌘L, ⌘1–9 and ⌃1–9 before Ray (owner 2026-12-02: as Chrome).
   - Downloads: a download whose first report is already under way, or that fails, shows no note; the panel lists 8,
     older ones are out of reach and there's no Clear (mock first); no drag out, row menu or Retry.
   - A tab can't be dropped on a footer Space icon (only Move to).
   - Import: no Skip or Cancel while it runs (a hung step or an unanswered Keychain prompt holds the first run; mock
     first); Arc's extensions say "coming later" though `ProfileCopy` could open their Web Store pages.
   - Find: ⌘F doesn't take the page's selection, no ⌘E.
   - Keys Arc has: ⌃` (switcher backwards), ⇧⌘L (Library), ⇧⌘D (address bar on page), ⌃⇧⌘C (copy as quote).
   - The scroll per Space lasts the run only. A rename editor may sit on the next row when the list shifts under it
     (read from code, not seen).
   - No check drives Little Ray's or a pop-up's page keys (hidden test windows are never key) or the scroll per Space
     (needs a list longer than the window): both by hand.
## Done

| What | When |
|---|---|
| Named Ray again, with the stingray icon kept: every UI string, `Ray.app`, the engine's pages, the DMG, the cask (`ray`, `cask_renames.json` from `stingray`) and the update feed (`shanuflash/ray`; 0.15.x's `shanuflash/stingray` feed redirects once the repo is renamed back). A 0.15.x copy in `Stingray.app` renames itself to `Ray.app` on first launch and points its Dock item there; the first Ray release ships its zip as `Stingray.app` (docs/RELEASING.md, "The name") | 2026-12-10, `feat: name back to ray, stingray icon stays` |
| Arc's daily flows, second pass: tabs come back with their back/forward history after a relaunch, update or crash (the engine's saved history per row); the command bar finds sleeping tabs and wakes them instead of opening a copy; ⌘W on the last awake tab shows a sleeping Today tab, not a blank page; Reload, Back, Forward, Zoom and Developer Tools act on a Little Ray or pop-up in front; a click on the active tab closes the bar; each Space keeps its scroll; New Folder with the sidebar hidden brings it out; Downloads on ⇧⌘J; ⇧⌘C and Markdown links drop trackers; a closed selection comes back with one ⇧⌘T and a folder's tab into its folder; ⌘G with the find bar closed finds the last search; launch on an empty Space shows nothing; a peek stays out during a rename | 2026-12-02, `fix: arc daily flows second pass` |
| A damaged Sidebar.json or Settings.json never wipes the sidebar or settings: rows that don't read are left out one by one (one bad entry used to empty every Space on the next save), an unreadable file is kept aside and the last good copy (`*.backup.json`, made each launch) loads | 2026-12-02, `fix: damaged sidebar or settings file never wipes data` |
| Test instances survive their runner closing the log pipe (every stderr write raised and ended the app; two crash reports) and an unknown `menu` test command fails instead of crashing | 2026-12-02, `fix: test instances survive closed log pipe` |
| Renamed to Stingray ("Ray" was taken by two other browsers): every UI string, the app's name and folder (`Stingray.app`; 0.15.0's update zip holds `Ray.app` for Sparkle and the app renames itself on first launch), the engine's pages, the DMG, the cask (`stingray`, with `cask_renames.json` from `ray`), the repo and update feed (`shanuflash/stingray`), and the "From Below" icon as the only app icon (the Neon CRT set removed; a profile's old icon loads as Stingray) | 2026-12-01, `feat: rename to stingray` |
| Profiles: Settings › Spaces (each Space as a picture of the window in its theme, its editor under them, then Profiles: rename, colour, Delete Profile…, which moves its Spaces to Default and deletes its data), a profile pop-up on Passwords, Autofill, Extensions and Privacy (the Space's profile until picked), Arc's profiles imported as profiles with their Spaces, favorites, history, passwords, cookies and autofill, Little Ray in the Space's profile, and the command bar showing at most one tab from other Spaces | 2026-11-25, `feat: profiles` |
| New logo and app icons: Neon CRT (a sunset R in 16 scanlines, glowing on a dark screen) is Ray's icon; Settings › Appearance › App icon chooses another (Phosphor, Amber, Ice, Vaporwave, Paper, Mono, Clear, Classic; Vice Nights, Blocks, Beach, Christmas, Halloween, Deep Space, Sakura; Colour, one per theme colour or the one matching it), shown in the Dock while Ray runs and after it quits (a Dock tile plug-in) | 2026-11-25, `feat: neon crt icon and alternate app icons` |
| Spaces (Arc's): each with its own name, icon, theme (a Window colour for the browser and an Accent), profile, pinned tabs, folders and Today; favorites shared per profile. Icons in the sidebar's footer, the Space's name over its list, two-finger swipe across the sidebar (the rows trail a little, owner's pick 2C), ⌃1–9 and ⌥⌘←/→ (Spaces menu), New/Edit/Delete Space (a panel from the footer's +, 4B), Move to › a Space, the command bar's tabs from every Space, Recently Closed back into its Space, Arc's and Zen's Spaces imported as Spaces, Little Ray's Open in ‹Space› | 2026-11-24, `feat: spaces` |
| Little Ray: a link from another app opens in a small window for a quick look (the pop-up window's look: its address, Copy Link, Open in Ray ⌘O), centred, remembering its size; Open in Ray moves the live page into Today; ⌘W, Escape or the close light put it in Recently Closed. Settings › General › Open links from other apps in Little Ray, on by default | 2026-11-24, `feat: little ray` |
| No crash when an extension closes a tab showing a sign-in dialog: the engine's dialog host closes its dialogs while the tab is whole (`engine-ray/fixups/0010`); the engine's own third-party cookie default is Chrome's (`0011`) | 2026-11-24, `fix: tab dialogs close before teardown, cookie default` |
| Third-party cookies allowed as in Chrome and Arc (Helium blocked them, so Teams' app tabs said "This app may have issues in the web version of Teams"); a choice in chrome://settings/cookies still wins | 2026-11-23, `fix: allow third party cookies like chrome` |
| The command bar preconnects to its top row's site as you type (Chrome's omnibox preconnect), so a first visit's DNS, connect and TLS are done by Enter; never in a private window | 2026-11-23, `feat: command bar preconnects top row` |
| Engine on Ardia v0.2.48: Chromium 158.0.8127.36 (Helium 0.22.1), M157 and M158 security fixes, Memory Saver and preloading on by default, install by dropping a .crx on a page (Ray's prompt; a failure says why in a note), `ac_preconnect`, glic off, the 4 s window close fixed, Ardia's M158 safe-storage fix | 2026-11-23, 0.10.0 (not built yet) |
| Pop-up windows stay on a full-screen Ray's Space (a child window), and a drag that reaches the window's left edge brings a hidden sidebar out to take the drop | 2026-11-23, `fix: popup in full screen, drag to peek` |
| A page's sized pop-up (Google, Apple, Microsoft sign-ins) opens in a small window of its own in Ray's look, with its address on top and Open as Tab, instead of as a Today tab | 2026-11-23, `feat: popup windows` |
| Imported history older than 90 days arrives and stays (Chromium refused it at import and deleted old visits; `--keep-old-history`) | 2026-11-23, `feat: keep old history, sidebar drops` |
| Links, files and text dropped on the sidebar open as tabs where they land (text as a search); ⌥-drag a tab to copy it | 2026-11-23, `feat: keep old history, sidebar drops` |
| Arc's tab rules: closing a tab shows the tab used before it (Chrome's own pick no longer wins), Back on a tab a link opened closes it and returns to the opener, a tab opened behind doesn't count as used (a close, the command bar), ⌘-click or middle-click on Back/Forward opens a new tab, Clear Today (⇧⌘K) keeps the current and playing tabs and comes back in one ⇧⌘T/⌘Z, ⌥⌘↓/↑, ⌥⌘V, ⇧⌥⌘C, ⌘Z reopens by default | 2026-11-23, `fix: arc tab and bar rules` |
| Command bar: ⌘L then Return reloads (it switched tabs), ⌘↩ opens in a new tab, a second ⌘T/⌘L closes it, nothing typed lists recent tabs first, the sidebar takes clicks while it's open | 2026-11-23, `fix: arc tab and bar rules` |
| A page's full screen (videos, YouTube's F) fills the window and screen; Escape or a tab switch leaves it | 2026-11-23, `fix: arc tab and bar rules` |
| The sidebar scrolls to the tab you switch to; a double click on its empty space opens a new tab | 2026-11-23, `fix: arc tab and bar rules` |
| Delta updates: a release whose engine is unchanged downloads a few hundred KB instead of the 146 MB zip (Sparkle deltas from the last 3 releases, each checked before release) | 2026-11-12, `feat: sparkle delta updates` |
| Resizable sidebar: drag its edge (240–480 pt, a rubber band at the limits as Ardia's, nothing drawn as Arc's), double-click for the standard width; one width for every window, remembered | 2026-11-12, `feat: resizable sidebar` |
| A peeking sidebar's edge drags too, and ⌘S on a peeking sidebar docks it in place (no slide out and in again) | 2026-11-12, `fix: peeking sidebar resizes and docks in place` |
| Screen sharing in Ray's own look: a picker over the asking tab (Tabs / Windows / Screen with pictures, deny by default, full origin, 0.5 s guard), a held note at the top centre (Stop Sharing, Share This Tab), share marks on the rows, a ring round the shared page; Chrome's picker and floating bar gone; Ray's own window shares through macOS | 2026-11-10, `feat: own screen share picker and indicators` |
| Back/forward swipe shows Dia's frosted chip with a chevron (grows and ticks once letting go navigates) instead of Chrome's dark half-circle | 2026-11-10, `feat: dia swipe chip` |
| Arc's Tab to Search: the start of a site's name offers "Search YouTube  Tab" at the field's end; Tab scopes with a pill in the site's colour, a pulse of it and the row filled with it; Arc's built-in site searches (YouTube, Wikipedia, GitHub, Google Maps…) | 2026-11-10, `feat: arc tab to search` |
| Command bar: ↑ ↓ and Tab put the chosen row in the field (a search's query, a page's address; menu commands and settings keep what you typed), Escape brings back what you typed, typing goes on from the field (Known limitation 42) | 2026-11-10, `feat: bar arrows fill field` |
| Automatic picture in picture (Settings › Tabs, on by default): a playing video or a call pops out when you switch tabs or leave the window, and goes back when you return | 2026-11-10, `feat: auto picture in picture` |
| Settings' new look: rows on rounded cards (Dia's, Ardia's), a group's live picture across the top of its card instead of beside a row, a calmer segmented control and sidebar; Check Now beside the version in About Ray | 2026-11-10, `feat: settings cards look` |
| Asks to be the default browser: an onboarding step after the import ("Open links in Ray?") and a rare note at launch (bottom right, 14 days apart, 3 times at most, Never for good) | 2026-11-05, `feat: ask to be default browser` |
| Bookmarks: a panel from the sidebar's footer (⌥⌘B: search, folders in place, open, ⌘-click behind, Rename…, Delete with Undo, Add to Pinned, Open All), the menu bar's Bookmarks menu (Bookmark This Tab…, Bookmark All Tabs…, the bookmarks as menus), "Bookmark" rows in the command bar | 2026-11-05, `feat: bookmarks panel` |
| Link address on hover at the page's bottom left (above a download's note, aside from the pointer); a sound icon on tabs and favorites (click to mute); back/forward history lists on right-click or hold | 2026-11-05, `feat: link preview, tab sound, history lists` |
| Page prompts: Ray's own "Open “App”?" for links to other apps (replacing Chrome's dialog; Always allow syncs with Settings › Privacy), "Pop-up blocked" note with Open and Always Allow, a crashed page view with Reload (out of memory, keeps crashing; a tab killed while hidden reloads when shown), "Page not responding" (Wait / Exit Page), "Quit and cancel N downloads?"; fixed two tabs opened in front at once flipping forever (out of memory) | 2026-11-05, `feat: page prompts` |
| "Save address?", "Update address?" and "Save card?" after a form is sent (Not Now, Save); Settings › Autofill › Save and fill addresses / cards | 2026-11-05, `feat: autofill save prompts` |
| "Save password?" and "Update password?" after a sign-in (Never, Not Now, Save; username editable), "Password Saved" for a suggested one; Settings › Passwords › Offer to save passwords | 2026-11-05, `feat: save password prompt` |
| Arc's ⌃Tab switcher: recent tabs as cards with page pictures, switching on Control's release, Tab/⇧Tab/arrows/pointer, Escape cancels, a quick tap just switches | 2026-11-04, `feat: arc ctrl-tab switcher` |
| Ray's own engine (Phase B) and "Ray Safe Storage" | 2026-10-28, 0.2.0 |
| First installs without notarization: a DMG whose window shows the drag and the first open (Open Anyway), and a cask for the owner's tap (`brew install shanuflash/tap/ray`), both from `scripts/release.sh` | 2026-11-03, `feat: dmg and homebrew tap` |
| Notes: six spots on the page, one each, glass or solid (Settings › Appearance), the sidebar's spring; downloads note with progress | 2026-10-31, `cb92326` |
| Panels: one framework for site controls (with a "…" page), the notes' glass or solid look on prompts and downloads, Settings › Appearance › Panels and notes | 2026-10-31, `6a326c5` |
| Panels everywhere: sidebar sliders button (no puzzle menu), permission choices and Clear Site Data as pages, extension install and quit/close warnings as panel questions, folder icon picker on Panels, find bar on the shared surface; tab group push off Chrome's notification (crash) | 2026-10-31, `cd08553` |
| Command bar on the panels' surface and spring; downloads list as a panel from its button; Settings' Remove/Export confirms as panel questions | 2026-11-01, `3807f53` |
| Print (⌘P), Print Using System Dialog (⌥⌘P), Save Page As, Show Full History (⌘Y), Zoom In/Out/Actual Size, View Source (⌥⌘U), Task Manager, Clear Browsing Data (⇧⌘⌫) | 2026-10-29, `9c27c31` |
| Arc's zoom level note; print preview centred with rounded corners | 2026-10-29, `17dabae` |
| Import from Arc and other browsers (pinned, favorites, open tabs, history, bookmarks, passwords, cookies, autofill) and first-run onboarding | 2026-10-29, `0154dab` … `58611e6` |
| Command bar actions (Ray's menu commands by name, with shortcuts) | 2026-10-29, `893280a` |
| Address bar loading glow: one Dia sweep per navigation | 2026-10-29, `6b2f1e1` |
| One signing identity ("Ray Code Signing"): permissions kept across builds (the keychain still asks per build, Known limitations 18) | 2026-10-29, `ec95fc8` |
| Reopen closed tab (⇧⌘T) back in its sidebar place, History › Recently Closed, and in the command bar | 2026-10-29, `609d4b2`, `8850dd4` |
| Address shows `#fragment` and `view-source:` URLs; IDN hosts as punycode (no spoof checker yet) | 2026-10-29, `2512bed` |
| Command bar ranks your pages first like Arc, 5 rows, scroll to 10, never the active tab | 2026-10-29, `feat: command bar ranks pages like arc` |
| Ray as a web browser to macOS (pickable as the default browser): links and HTML/PDF files from other apps open as Today tabs, also when they launch Ray | 2026-10-29, `feat: ray can be the default browser` |
| Tab switch never flashes a blank page: the page left stays until the new one has drawn | 2026-10-29, `fix: no blank frame on tab switch` |
| Rename tabs (Rename… or a double click; kept over navigations and relaunches; Arc's names kept on import) | 2026-10-29, `feat: rename tabs` |
| Settings: one typed catalog for every setting (storage, observers, test command, check generated from it) | 2026-10-29, `414495a` |
| New Settings window (direction G): text sidebar with lavender wash, search with row flash, `ray://settings/<pane>`, "Settings: …" in the command bar, live pictures | 2026-10-29, `d88e0e3` |
| Extension popups draw on macOS 27 (a borderless window, not an NSPopover, which showed them plain white) | 2026-10-29, `fdc09cd` |
| Settings › General: Make Default strip, open at login, warn before ⌘Q and before closing a private window with tabs, start fresh, downloads folder, update switches, import | 2026-10-29, `25f0e1e` |
| Settings › Privacy (every site's permissions, zoom levels, apps sites may open, clear data) and › Extensions (switches, site access, private windows, options, reload, remove, load unpacked); Site controls in a private window no longer write to the normal profile | 2026-10-29, `0eaf904` |
| Settings › Passwords (locked behind Touch ID, search, show, copy, edit, add, delete, CSV import and export) and › Autofill (addresses, cards) | 2026-10-29, `d34b5c4` |
| Settings › Search: default engine, suggestions switch, site searches with a keyword and Tab in the command bar | 2026-10-29, `7d54ba9` |
| JumpCloud Go sign-in relayed through Google Chrome (Settings › Passwords; known limitation #15) | 2026-10-29, `0b6fb3f` |
| Settings: Light, Dark or Automatic (pages follow); scroll bars Automatic / When scrolling / Always (pages follow live); one address-bar-on-page setting for every window; show or hide the sidebar button; fade unloaded tabs; reorder haptic; ⌘Z reopens a closed tab outside text | 2026-10-29, `d2c6ed0` |
| Settings › Shortcuts: an editor for every menu command (record, conflicts with Replace, none, reset; macOS's keys refused; Quit and Settings locked); the command bar and reserved keys follow | 2026-10-29, `7f3b29d` |
| Folders in Today as Chrome tab groups (extensions like Claude's drive them; ungrouping, renaming, colours, collapse both ways), colours, Change Icon (Arc's panel), an animated folder icon, sliding moves, spring-loaded closed folders, Pin / Unpin Folder, Close Tabs; kept over relaunch | 2026-10-31, `e18f3c8` |
| Select several tabs (⌘-click, ⇧-click): New Folder with them, Add to Folder, Pin/Unpin, Copy Links (⇧⌘C), Close, drag together | 2026-10-31, `4e94dc3` |
| Arc's tab, favorite and folder menus: Copy Link, Share, Change Icon on tabs, Mute, Edit Pinned Page (Replace with Current, Edit…), Duplicate (tabs and folders), Move to, Remove Pin, Share Folder…, Copy All Links; Duplicate and Move to on a selection | 2026-11-03, `feat: arc row menus` |
| Dragging several selected tabs lifts them as a stack with their count; the rows left behind close up and the gap holds them all | 2026-12-02, `feat: multi drag stack` |
| An unloaded pinned tab's hover × removes the pin, as in Arc (⌘Z brings it back); a loaded one's − still closes it and keeps the pin | 2026-12-02, `feat: x removes unloaded pin` |
| Searches from the command bar preconnect to the search engine as you type (Chrome's omnibox preconnects its search matches), so Enter doesn't wait for the engine's connection | 2026-12-01, `fix: bar preconnects search engine` |
| ⌃Tab after a ⌘-click goes to the tab just opened behind (Arc's, Ardia's `recentTabIds`): a background tab comes right after the tab that opened it in ⌃Tab's order, newest first | 2026-11-25, `fix: ctrl-tab goes to background tab` |
| ⌃W in the ⌃Tab switcher closes the chosen card's tab (Arc's); the walk goes on from the next card, ⇧⌘T brings it back | 2026-11-24, `feat: ctrl-w closes tab in ctrl-tab switcher` |
| ⌘Z undoes sidebar edits and ⇧⌘Z redoes them (Arc's): pin and unpin, favorites, moves, new and deleted folders, names, icons, colours; ⌘Z brings back a Clear Today; with Reopen closed tabs with ⌘Z on, closed tabs and edits undo in the order they happened; Edit › Undo names the step | 2026-11-24, `feat: cmd-z undoes sidebar edits` |
