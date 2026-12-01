# Ray

A macOS (14+, Apple Silicon) Chromium browser with Arc's sidebar, pinned tabs and pinned tiles. Native AppKit +
Core Animation UI on Ardia's engine. `PLAN.md` is the plan and the source of truth for decisions.

**Before any work, read PLAN.md's "Goal and roadmap" and "Open decisions (owner)" and keep them in mind:** the most
Arc-feeling browser on real, de-Googled Chromium for Mac, launching into Arc's shutdown on 2026-12-22.
`docs/MISSING.md` is the gap list against Arc and Chrome, plus "Known limitations and follow-ups" (smaller gaps found
while building). When a feature lands, move it to its "Done" table; when you find a limitation, add it there. When the
owner asks what's pending or missing, answer from this file. Weigh every
choice against Arc's feel, real Chromium with working extensions, and painless switching from Arc. Never post
publicly or create accounts.

## Layout
- `Host/`: the native app in Swift + AppKit. `Bridging.h` exposes the engine API. `BrowserWindowController` owns a
  window's tabs; `SidebarView` is the address field and tab list (its icon buttons, the toolbar's, the find bar's and
  downloads' are `HoverIconButton.make(symbol, label:, size:)`: tooltip and VoiceOver name; back and forward are
  Arc's `arrow.left`/`arrow.right` in both bars); `PageContainerView` shows one page at a time
  (others stay attached but hidden, with `noteShown(byHost:)`); `MainMenu` + `Shortcuts` do key routing.
  A tab switch never shows a blank frame: the page left stays on screen until the new one's first frame
  (`PageFrameWatch`: Chrome adds a new content layer under the render view when the page's new compositor delivers
  one). The new page goes on top (`sortSubviews`) at alpha 0 and turns opaque in that same commit; the old one is
  hidden a display frame later. A 0.3 s deadline if no frame comes; no hold when the window isn't on screen.
- `CommandBarView` + `Suggestions`: the Arc-style command bar (on `SurfaceBackdrop`, growing in on the panels' spring;
  ⌘T new tab, ⌘L / clicking the sidebar address =
  current tab). Rows: the site whose host you typed the start of (Arc's: the field completes the host inline, the rest
  selected, `CommandBarView.complete`; the site leads as its open tab, else its root page; a whole host completes only
  for a site you use, a tab or frecency ≥ 1.5, else only its registrable domain; that site's other pages step aside
  and other sites matched by host show once each; check `bar-sites`), typed URL or search (just what you typed, no
  engine name), open tabs ("Switch to Tab"), history, and
  `BarActions`: menu commands read from the main menu (Ray's own items, validated as the menu does), matched by word
  starts of their title or synonyms, with the live key equivalent; an exact name leads unless a host autocompletes.
  Then "Settings: …" rows (`SettingsSearch.barMatches`, matched the same way: each shown setting, section and pane,
  at most 2), which open the Settings window at that row and flash it; one leads only when named in full after
  "settings" with no host, command or page matching (check `settings-bar`). Ranking is Arc's: when nothing else leads, a page you go to leads over the typed search (Enter opens it): only for a
  search, from 3 characters, every word at a word start of its title or address, frecency ≥ 1.5 (Chromium's
  HistoryQuick: last 10 visits, each worth its recency; an open tab adds 1), never a search results page. Then the
  typed row, actions, settings, the other pages by match + frecency, and search suggestions last, filling what's left of the 5 shown rows (so
  2 at most once your rows and the typed one take 3), or all 10 when nothing of yours matches (check `bar-fills-rows`). The bar shows 5 rows and scrolls to 10 (overlay scroller). ↑ ↓ and Tab put the row in the field
  (Chrome's temporary text, `Suggestion.fieldText`): a search its query, a page its address (`AddressInput.display`,
  http(s)/chrome/about only); menu commands, settings and "Search …" keep what you typed. Back on the first row, or
  Escape, brings back what you typed (inline completion too; a second Escape closes); typing goes on from the field;
  the pointer picking a row puts the typed text back; `typed` stays what you typed meanwhile (check `bar-arrow-fill`). This window's active tab is never offered
  (nor its page as history); another tab on the same address is. Page rows: title, then `Suggestions.shortAddress`
  (host, "…", the path's last ~16 characters; a long host loses its start instead). Check `bar-ranking`.
  Nothing typed, the other tabs come most recently used first (`SidebarEntry.lastUsed`), so ⌘T and Return goes back
  to the tab before. ⌘L's bar on the unchanged address shows no rows and Return reloads (Arc's;
  `commandBarReturnWithoutRow`); ⌘↩ opens the chosen page (or ⌘L's address) in a new tab, ⌥↩ is Return
  (`returnPressed`; ⌘↩ reaches the field as `noop:`); a second ⌘T or ⌘L closes the bar it opened (`toggles`). The
  sidebar takes clicks through the bar (`commandBar(_:passesClickAt:)`), and a tab switch closes it. Check
  `bar-address-return` (test command `enter cmd`).
  Per-key cost (a letter matches most of 20,000 history entries): `Suggestions.build` makes a page's row (address
  shortened, icon) only for the few that are shown (`Page.source`, `Page.row`), reads each entry's host, domain and
  front-page flag once (`HistoryItem.site`, `Suggestions.facts`, cached by address), searches plain-ASCII titles and
  addresses as bytes (`gradeASCII`), looks up each site's front page only when a host starts with the typed word, and
  `BarActions.BarName` keeps every command's, setting's and keyword's words once. State log `commandBar.work`
  (`builds`, `scanned`, `matched`, `rowsMade`, `parses`, `ms`); check `bar-key-work`; numbers in docs/PERFORMANCE.md.
  Site searches (Chrome's keyword mode, Arc's Tab to Search): what you typed starting a site search's keyword, name or
  a word of its name ("y", "maps"; `SearchEngines.offer`, the site you use most first, by `HistoryCache.use(ofHost:)`)
  or a built-in engine's exact host shows "Search <site>" and a Tab key at the field's end (`ScopeHint`, a click
  works too; hidden while arrowing); Tab, or the exact keyword and a space, scopes the bar (`CommandBarView.scope`:
  after the search icon Arc's pill in the site's colour, one row filled with it, no suggestions sent; white text on it
  unless under 3:1, `CommandBarView.brandInk`). Entering pulses the bar in that colour (a glow under the panel, a tint over it: 100 ms up, gone
  in 1.1 s; none with Reduce Motion). The colour (`scopeFill`): `SearchScope.brand` (Arc's table), else the site's
  favicon's main hue (`IconAccent`, `FaviconCache.accent`), else the profile's, moved by `ProfileColor.legible` to
  show on the card. Delete with nothing typed leaves the scope with what you typed back. The field is one line tall,
  centred on the icon, as are the chip and hint (state log `commandBar.lineOffsets`). Checks `tab-to-search`,
  `site-search`, `search-engine`, `search-suggestions-off`.
  Preconnect (`BrowserWindowController` `// MARK: Preconnect`): the top row, when it's a search (the engine's site:
  Chrome preconnects only search matches by default), a page, bookmark or typed http(s) address, gets `ac_preconnect` (fixup 0006) once per origin per bar session, never in a private window, so a
  site's DNS, connect and TLS are done by Enter. Off with Preload pages off (fixup 0007 makes it on by default): the
  engine replies `started` false. State log `preconnects`; check `bar-preconnect`.
- `SearchEngines` (`Host/SearchEngines.swift`): what the bar searches with. Ray's own list (Google, DuckDuckGo, Bing,
  Brave Search, Ecosia, Kagi, Startpage, Perplexity; Ardia's minus its regional and AI-chat extras), not Chrome's
  TemplateURLService (`ac_search_engines_list` only reads it, and the bar searches by itself), so pages that search
  through Chrome ("Search Google for …") still use Chrome's default. `siteSearches` are Arc's built-in site searches
  (YouTube, Wikipedia, GitHub, Google Maps/Drive/Docs/Calendar, Amazon, Reddit, X, Spotify, Figma…, from Arc's app)
  with their brand colours; the user's own with the same keyword win. `install()` points `AddressInput.searchTemplate`
  (and so `isSearch`) at the chosen engine; `suggestURL` is nil with suggestions off or an engine without them
  (Kagi, Perplexity), and `SearchSuggestions` then sends nothing. `SiteSearch` / `SiteSearchList` are the user's site
  searches as a setting value (JSON list; Settings.json drops bad entries, text input refuses them); templates go
  through `AddressInput.siteSearchTemplate` (http(s), a host, `%s` outside the host, no credentials, ≤ 2,048).
  Test builds send every engine's suggestions to `RAY_SUGGEST_URL` (`%e` = the engine's id), never the network.
- `SettingsSearchPane` (`Host/SettingsSearchPane.swift`; not `SettingsSearch`, the window's search box): Settings ›
  Search, `ray://settings/search` and Chrome's `/search` and `/searchEngines`. Its catalog entries live there
  (`searchEngine`, `searchSuggestions`, `siteSearches`, with `customTests` samples for `settings-catalog`): the
  engines as a list with Make Default, the suggestions switch, and the site searches with an editor in the list
  ("Add…" in the group header; no sheet or popover). Lists are `.custom` controls that adopt `SettingsWideControl`
  and sit under their row's text at full width.
- `PageToolbar`: Dia's address bar above the page (Settings › Show the address bar above the page, `pageAddressBar`,
  one value for every window; View › Show Address Bar on Page flips it; an older Sidebar.json's `pageToolbar` moves
  in once). Without the sidebar button (`showSidebarButton` off) back/forward/reload take its place. Geometry is Ardia's
  (`third_party/ardia/apps/browser/src/components/ui/theme.ts` `layout`, `components/toolbar/Toolbar.tsx`): 41 pt,
  buttons centred at 21/56/92/127, address from 145; the host in medium weight, then path and query in grey
  (View › Show Full Address, the same setting as Settings › Minimal URL, inverted; minimal shows them on hover). The sidebar/back/forward/reload
  buttons ride the sidebar's dock spring in while the sidebar is hidden. Its sliders button opens `SiteControls`
  (a `Panels` panel): quick actions, extension tiles, the site's permissions (`ac_site_settings_*`, keyed by the
  tab's `committedOrigin`), the connection state and a "…" page (Site Settings, Reset Permissions, Clear Site Data,
  Developer Tools; `PanelKit` rows, back to the first page) in the same panel.
- `ConnectionLook` (in `AddressInput.swift`): the security icon for both address fields and the panel's footer. Read a
  tab's level with `ConnectionLook.level(tab.securityInfo)`, never `securityInfo["level"]`: the engine calls a pending
  https page (no certificate yet) a certificate error, which flashed the broken lock on every new tab (MISSING #35).
- `ProfileColor`: the profile's colour, which every accent in Ray's UI uses (loading wash, progress, drop targets,
  selection, "on" states, Settings' switches). Default: Dia's lavender; Settings › Theme sets it (`apply(hex:)`,
  posts `didChange`, and each window redraws its views and re-tints the wash, page line and downloads ring).
  `foreground(on:)` is the white or black with the higher WCAG contrast on a fill: use it for any text or icon on an
  accent fill. `legible(color, on:)` moves any (tint of the) colour just far enough to read on a background, and
  `mix(a, over: b, light, dark:)` is a solid wash; both resolve when drawn, so they follow the setting and the
  appearance. `SelectedRow.fill(over:)` (same file) is every list's chosen row (command bar, ⌃Tab cards, icon
  picker, Settings' sidebar via `SettingsColors.selectedFill`): a 22 % / 30 % dark `mix` over what the list sits on,
  text unchanged; `mark(over:)` for a tint on it (owner's pick 2B, 2026-11-05). Never use `NSColor.controlAccentColor` (`scripts/test.sh` fails on it). Fixed light/dark pairs (the
  sidebar's, panels', Settings', the welcome's palettes) are `NSColor.dynamic(light:dark:)` (same file).
- `SettingsCatalog`: every setting as one typed entry, `SettingKey<Value>` (a `static let` on `AnySettingKey`, named
  in its `all` list): id (also its Settings.json key and the test command's name; a rename goes through `aliases`),
  default, `validate` (clamp or refuse), scope (app; profile and Space later), `built` (an unbuilt one's row shows only
  in test builds), and its UI: pane, group, title, detail, search keywords, control (toggle, choice as a pop-up,
  `segmented` for 2–3 options, `picture` options drawn by a view builder, colour, custom) and `rare` (last in its group;
  no "More" line, every row shows: owner 2026-11-03). Values are `SettingValue`s: Bool, Double, Int, String, String?, `SiteSearchList` (a struct, so another
  list type can conform too). A `.custom` control's entry passes `customTests` (samples, refusals) for the check. The window's rows, its search, the
  command bar's "Settings: …" rows, `setting <id> <value>`, `settings catalog` and the state log's `settings` dump
  are generated from it. `SettingPane` (same file) lists the panes in sidebar order with title, subtitle, SF Symbol
  and sidebar section (top, "Your data", "More"); `isShown` hides a pane with no shown row and no content of its own,
  in Ray.app only. **Adding a setting:** one entry plus its name in `all`, then the feature reads
  `RaySettings.shared[.id]` (and `observe(.id)` if it follows changes); `settings-catalog` covers it with no check
  code. Unbuilt rows today (test builds only): `showClearButton`, `hideAddressBarWhileScrolling`,
  `sidebarMediaControls`.
- `RaySettings`: the settings' values. `shared[.key]` reads, `set(.key, value)` writes, `apply(key, text)` (`default`
  resets any setting) is the one call the window's controls and the test command `setting` both make, and
  `observe(.key) { value in … }` / `observe([keys]) { … }` follow changes (main thread, once per run-loop turn, for as
  long as the returned `SettingsObservation` is kept). `Settings.json` in the data dir next to `Sidebar.json` is a
  dictionary (saved 0.2 s after a change and on quit, sorted keys): a missing or invalid value loads as its default,
  and keys this build doesn't know are written back as they were. Also holds Ray's own state there as typed fields,
  not settings: the hosts the user zoomed (see Page zoom below), `zoomAdopted`, the Settings window's frame and
  `onboarded`. Private windows read it, never write to it (their zoomed hosts stay in memory). Every setting's value is
  written, so a changed default never reaches an existing profile by itself: `undoReopensOn` turns "Reopen closed tabs
  with ⌘Z" on once per profile (its default went from off to on; check `undo-reopens-default-on`).
- `SettingsWindow`: Ray's own Settings window, direction G (PLAN.md §13): ⌘, (the pane last shown, else General),
  `ray://settings/<pane>`, or a command bar row. 880×600 (at least 760×480; a saved frame below that opens at the default), full-size content, the traffic lights over a 210 pt
  sidebar in Ray's sidebar colour: a 28 pt search field, the panes as 30 pt rows 2 pt apart (icon and name; the
  selected one in `SettingsColors.selectedFill`/`selectedInk`, a wash and a legible tint of the profile's colour), and
  "All Chrome Settings…" (chrome://settings) at the bottom as a grey row (`SettingsLinkRow`). Look: the owner's pick
  A of `docs/mocks/settings-look.html` (2026-11-10), Dia's and Ardia's cards. Searching (`SettingsSearch`, after Ardia's `searchMatch.ts`: titles,
  details, keywords, groups and pane names) replaces the pane list; ↑ ↓ ⏎ and Escape work, and choosing a result
  opens its pane, scrolls to its row and flashes it (`SettingsFlash`: 120 ms in, 900 ms held, 700 ms out, on a
  layer). `SettingsPaneView` is one pane on the content grey (`SettingsColors.content`): title (22 pt semibold, 34 pt
  from the top; the pane's subtitle is search-only), an optional call-to-action strip, then groups 24 pt apart, each a
  13 pt semibold header (4 pt in, 7 pt above its card, room for one trailing control) over a card
  (`SettingsCardBox`: `SettingsColors.card`, 10 pt corners, a 0.5 pt edge, rows 14 pt in, 44 pt rows split by inset
  hairlines, rare rows last), in a column of at most 600 pt with 24 pt sides, scrolling with an overlay scroller. A
  group's live picture sits across the top of its card on a band (`SettingsPictureBand`), never beside a row; a
  picture choice's row has no title (its captions say it); an untitled section placed after a group joins that
  group's card; a section's view goes on its own card unless it draws its own (`SettingsSection.card` false: the data
  panes' `SettingsStack` with `cards`, whose headers sit between their cards).
  `SettingsControls`: `RaySwitch`, `RaySegmentedControl` (the chosen side on a raised grey thumb, not the profile's
  colour), `PictureChoiceControl` (120×76 pictures; 2.5 pt ring and a check, in the profile's colour), `SwatchRow`
  (`compact` on Appearance's row, at its right), `SettingsCallToAction` (General's Make Default; a hidden one takes no
  room), `AccentButton`, `LinkButton`.
  `MiniRayWindow`: a tiny layer-drawn Ray window (sidebar rows, one active or new, the page with or without its
  address bar, light or dark) for live pictures (`SettingsLivePicture`, on top of Address bar's card (both its
  switches) and New tabs') and picture choices. **Pane content:** `SettingsPanes.swift` defines `SettingsPaneContent`
  (sections placed top, after a group or bottom, with search entries; a call to action; header controls; `.custom`
  controls; live pictures) and
  the registry `SettingsPanes.make(_:)`. **Adding a pane's own UI:** one new file (`Host/SettingsPrivacy.swift`,
  a class conforming to `SettingsPaneContent`) plus its line in the registry, and its `ray://settings/<pane>` line
  in `AddressInput.nativeSettingsPaths` once it replaces Chrome's page; the window's layout code doesn't change
  (example: `SettingsAbout.swift`: the version with Check Now beside it while there's an updater, General's same call;
  test command `settings press aboutCheckNow`, state log `settingsWindow.controls.aboutCheckNow`). `AddressInput.nativeSettingsPane(for:)` recognises the Appearance address (and
  Profiles) plus General, Tabs, Shortcuts, About and Search: typed or chosen ones open the window and never load;
  Chrome's page navigating itself there goes back. Privacy (Chrome's Site settings), Extensions, Passwords and
  Autofill are Ray's panes too (below). Passwords also holds the JumpCloud Go relay's
  row (`SettingsJumpCloud.swift`).
  Settings that act elsewhere: minimal URL and loading progress (`PageToolbar`, `PageContainerView.showsProgress`),
  new tab position (`insertToday`), ⌃Tab in recent order (the switcher, below), ⇧⌘C and ⌘S (`MenuShortcuts.defaultKey` drops their key equivalents so the page
  gets the keys), page zoom, light or dark and scroll bars (`AppLook`), the sidebar button (`SidebarView.showsToggle`,
  `PageToolbarView.showsSidebarButton`), faded unloaded tabs (`SidebarView.iconAlpha`), the reorder haptic
  (`retarget` in the sidebar's drag) and ⌘Z (`UndoCloseTab`).
- `AppLook`: Settings › Appearance's app-wide looks. Light or dark is `NSApp.appearance` (nil: macOS's), which every
  view of Ray's takes as it takes a macOS switch, and which Chromium reads for pages' `prefers-color-scheme` too, as
  Chrome's pages follow its mode; private windows stay dark. Scroll bars answer `+[NSScroller preferredScrollerStyle]`
  (swapped once, the first time a style is forced) and post its change notice, which Chromium's OS settings provider
  hears for every open page (Ardia's Thin scroll bars). Checks `settings-appearance-mode`, `settings-scroll-bars`.
- `SettingsGeneral` (Settings › General): the "Make Ray your default browser" strip (`NSWorkspace.setDefaultApplication`
  for http then https, macOS's own confirmation; hidden while Ray is the default; a "Default browser" row above Open at login always says which), Open Ray at login
  (`SMAppService.mainApp`, its real status, "approval" included), the catalog's quitting group (`warnBeforeQuitting`
  off, `warnBeforeClosingWindow` on, `onQuit` keep/fresh), Downloads (`ac_downloads_settings`/`_set_settings`: folder
  with Change…, ask where to save), Updates (Sparkle's `SPUUpdater` switches and Check Now via `Updater.updater`;
  without an updater only the version; `SUAutomaticallyUpdate` in Info.plist makes install-automatically default on)
  and Import… (File › Import from Browser…). `GeneralSystem` re-reads on activation; in test builds the default
  browser, login item and updater are fakes (`general …` test commands; checks never touch the real ones).
  `CloseWarnings`: ⌘Q's "Quit Ray?" (⌘Q again quits; menu Quit only, never Dock/logout/update quits) and the
  close warning for a window that would lose 2+ tabs (only private windows: the normal one keeps its tabs for ⌘N), and
  the engine's `confirmCloseWithDownloads` ("Quit and cancel N downloads?", "Close and cancel…" for the last private
  window; Keep Downloading, then Quit in red dead for 0.5 s, Return and Escape keep them; it stands in for ⌘Q's
  warning while downloads run), each
  a `Panels` question from the page's top centre (`questionAnchor`) with "Don't ask again" (Return confirms, Escape or
  closing it cancels; an app-wide alert only when no window is visible); test command `warning confirm|suppress|cancel`. Start fresh: the launch's first normal
  window drops last time's Today tabs into Recently Closed (`startFresh`, `restore(fresh:)`). Checks
  `settings-general`, `warn-before-quitting` (own instances; also Start fresh), `warn-before-closing-window`.
- `SettingsPrivacy` (Settings › Privacy, the normal profile's only, never a private window's): sites with a permission
  of their own (`ac_site_settings_origins` + `_get`, sorted by registrable domain; a row opens to each permission's
  pop-up, Reset Permissions and Clear Site Data…), the sites you zoomed (`RaySettings.zoomedHosts` with
  `ac_zoom_list` levels; Reset un-marks the host and sets the default with `ac_zoom_set`, as Site controls' does),
  apps sites may open (`ac_external_apps_*`), Clear browsing data (Chrome's dialog) and Chrome's
  per-category defaults. Follows `siteSettings.changed` / `zoom.changed`. Chrome's Site settings pages
  (`/content`, `/content/all`, `/content/siteDetails`, `/content/zoomLevels`) and `ray://settings/privacy`
  (`AddressInput.raySettingsAliases`: Chrome's `/privacy` page stays Chrome's) open it; Site controls' Site
  Settings… opens it at the site. `SettingsExtensions` (Settings › Extensions): `ac_extensions_list` rows (manifest
  icon, version, description, switch) that open to site access, private windows, Options, Reload (unpacked),
  Remove…; the Web Store; Load unpacked; Add from a link unbuilt (test builds only).
  `ray://settings/extensions` opens it; chrome://extensions stays Chrome's. `SettingsDataRows`: what both share
  (`SettingsDynamicList`, `SettingsWindowWatch` (load on show and when the window becomes key again),
  `SettingsItemRow` (the one data-list row: ≥ 44 pt, plain 22 pt icon, chevron right/down),
  `SettingsButton` (Settings' one button, `ButtonLook`: grey, `primary` Save, `destructive` red letters; only a pane's
  call to action is an `AccentButton`), `SettingsConfirm`: every Settings question (Privacy, Extensions, Passwords,
  Autofill, Export…), a `PanelQuestion` over the Settings window (`SettingsWindowController.askQuestion`, a
  pass-through `PanelPassThroughView` layer), Cancel by default (Return and Escape cancel), the action dead for 0.5 s,
  the full origin or the extension's ID, `pending` its kind for the state log; `SettingsPages.open` uses the normal
  window). Test commands `privacy …` and
  `extpane …` answer with the pane's lists as JSON and press its controls (checks `settings-privacy`,
  `settings-extensions`).
- Settings › Passwords (`SettingsPasswords.swift`) and › Autofill (`SettingsAutofill.swift`), on the engine's
  `ac_passwords_*` and `ac_autofill_*` calls; `SettingsDataViews.swift` holds their pieces (`SettingsStack`, item rows,
  inline cards and forms (`SettingsForm`: `EditorField`s, Settings' one text field, in `SettingsControls`), `SettingsPasteboard`,
  `SecretJSON`, `SettingsDataGuard`; their rows are `SettingsItemRow`s (`disclosure`: the pane shows the details after
  the row) and their questions `SettingsConfirm`'s). Every Settings form (these, the site search editor, Shortcuts'
  Replace) is `EditorField`s with grey `SettingsButton`s and a `primary` Save (owner's pick 1A, 2026-11-05).
  Passwords: locked until Unlock (`ac_passwords_unlock`, the engine's Touch ID or login password, `ac_reauth.cc`);
  `SettingsDataGuard` locks it (and hides a shown card number) when the Settings window closes, after 5 min without a
  click or key in it (Chrome's `kPasswordManagerAuthValidity`), on sleep or a user switch. Unlocked: search, a row
  opens its details (show/copy through `ac_passwords_reveal`, edit through `ac_passwords_update`, both re-authing per
  the engine; delete after a sheet), Add…, Never saved; CSV import (the importer's `PasswordsCSV` +
  `ac_passwords_add`) and Export… (a warning, a save panel, `ac_passwords_export`, which always re-auths). A copied
  password or card number is concealed (`org.nspasteboard.ConcealedType`) and cleared after 120 s if unchanged
  (Chrome's `kClipboardClearDelay`). Autofill: addresses (edit inline, country by name or code) and cards (number
  shown only through `ac_autofill_card_number`'s re-auth, Luhn-checked on add; both lists reload when the window
  becomes key, so what a save prompt saved shows). Secrets go to the engine only as
  `SecretJSON` through `EngineCalls.callWithSecret`; the state log (`passwordsPane`, `autofillPane`) has counts and
  ids, and its `pasteboard` says `<concealed>` for them. "Offer to save passwords" is Chrome's
  `credentials_enable_service` (`PasswordPrompts.followSetting`); "Save and fill addresses/cards" are Chrome's
  `autofill.profile_enabled` / `autofill.credit_card_enabled` (`AutofillPrompts.followSettings`). Routes: chrome://settings/passwords, /autofill, /addresses,
  /payments and chrome://password-manager (any path; `AddressInput.nativePages`). Checks `settings-passwords`,
  `settings-autofill`.
- `MenuShortcuts`: every menu command's key, decided in one place (`apply`, at launch and on each change): the user's
  own from the `shortcuts` setting (`ShortcutOverrides`: action id → `ctrl+opt+shift+cmd+k` or `none`), else the
  default (the ⇧⌘C and ⌘S switches decide Copy URL's, Toggle Sidebar's and Save Page As'), which yields to a key the
  user gave another command. Ray's own commands can change, except Quit and Settings; macOS's items (Hide, Minimize,
  Cut/Copy/Paste, Undo, Full Screen) aren't listed and keep their keys, and no command takes those or macOS's own
  (⌘⇥, ⌘Space, screenshots: `macOSKeys`). A key needs ⌘ or ⌃ (⌥ alone types é), or is F1–F20. Reserved keys follow
  their commands (`isReserved`, Chrome's reserved commands). The command bar reads item keys live.
  `SettingsShortcutEditor`: Settings › Shortcuts' list by menu with a search field, Reset All, key-cap fields that
  record the next key (Escape cancels, Delete leaves none), Replace/Cancel in the list for a key another command has.
  Test command `shortcuts state|search|record <id>|type <key> [mods]|replace|cancel|reset <id>|resetall|scroll`; the
  state log's `shortcuts` (each command's key, the reserved keys). Check `settings-shortcut-editor`.
- Page zoom: the engine keeps zoom per host and `tab.zoomFactor = x` writes that host's level, so Ray applies the
  default zoom itself: on a committed navigation (next run-loop turn, after the engine's own zoom) to a host the user
  hasn't zoomed, and on every tab when the default changes. `tabDidChangeZoom` on a settled host that isn't the
  default marks the host as user-zoomed (⌘+ / ⌘−); levels already in the engine's host map at first launch are
  adopted as the user's (`ac_zoom_list`, once). Site controls' Reset un-marks the host. `LoadingTint` uses Dia's measured lilac-to-lavender
  ramp for the default and builds the same shape around any other colour.
- `EngineCalls`: calls the engine's exported `ac_*` C functions (`dlsym`, JSON in, JSON reply), e.g.
  `ac_history_query`. Their arguments are in `third_party/ardia/engine/chromium/src/chrome/browser/ardia/ac_*.cc`.
  `EngineEvents` is the one engine event sink (`downloads.changed`, …), handed out by topic.
- Folders are `SidebarEntry`s of kind `.folder` in `state.pinned` (nested) or `state.today` (one level), kept in tree
  order with `parentID` links; `normalizePinned()` / `normalizeToday()` rebuild a valid tree after every change and on
  load (a Today folder with no tab goes, as Chrome's group does). Each has `color` (`FolderLook.colors`, Chrome's
  eight; nil is none, Chrome's grey) and `icon` ("sf:<symbol>" or an emoji), saved in Sidebar.json.
  `TabGroupSync` (`Host/TabGroups.swift`) makes Today folders Chrome tab groups, so `chrome.tabGroups` and extensions
  (Claude's) drive the same groups: `ac_tabs_watch` starts the engine's `tabs.strip` events (each window's tabs with
  their group, and each group's title/colour/collapsed), merged three ways against the last one seen (only Chrome's
  own changes are adopted, so a stale event never undoes Ray's), then `push()` sends what still differs through
  `ac_tabs_group` after every `changed()`, on the next run-loop turn (a change from inside Chrome's tab strip
  notification, a tab just inserted, can't touch the strip: TabStripModel's reentrancy CHECK crashed there). Group ids live per run (`groupToken`, never saved); a folder's group holds
  its open tabs and is made when one opens. Pin Folder ends the group (`release`; Chrome never groups a pinned tab),
  Unpin Folder makes one again (nested folders fold in). A tab opened from a tab in a Today folder joins it.
  `FolderIconView` (`Host/FolderIcon.swift`): the folder icon in layers (20 × 18 pt, glyph 9.5 pt bold) (back with its tab, two sheets, a front flap
  carrying the glyph) whose sheets rise and flap leans on springs when it opens, hover and drop-target states.
  `FolderIconPicker` (`Host/FolderIconPicker.swift`): Change Icon…, Arc's icon panel as a `Panels` panel under the
  folder's icon (over the sidebar, no arrow): "Icon" with a trash button and Arc's 24 filled symbols;
  a pick applies and closes it, as do a click elsewhere, Escape and a tab switch. New folders start in the row's
  rename field (with Done), as tabs do. Menus: see Row menus below; Delete moves the tabs up a level (ungrouped).
  Moves that reshape the
  list (`SidebarView` `// MARK: Folder motion`, `animateNextChange`) slide rows from where they were and drop new
  ones in. A closed folder takes a drop on most of its row and springs open after 0.6 s of a tab held over it.
  Test commands `rowaction changeicon|pinfolder|unpinfolder|newtabin|closetabs <id>`, `rowaction color <id>
  <name|none>`, `iconpicker state|pick <sf:name>|clear|close`, `sidebarsnap <path>` (the sidebar from its layers, the
  panel too); state log `sidebar.tabGroups` (Chrome's groups as last seen), `sidebar.folderIcons`,
  `sidebar.iconPicker`, `sidebar.iconPickerAnimations`, `sidebar.changesAnimated`, and `color`/`icon`/`group` per entry.
  Checks `folders` (an unpacked extension's service worker drives `chrome.tabGroups`), `folders-relaunch`.
- Spaces (`Host/Spaces.swift`, `Host/SpaceSlide.swift`, `Host/SpaceEditor.swift`, `BrowserWindowController`
  `// MARK: Spaces` and the sections after it, `SidebarView` `// MARK: Spaces`; owner's picks 1A, 2C, 4B, 5A of
  `docs/mocks/spaces.html`, 2026-11-24). `SidebarState.spaces` (never empty, Sidebar.json `spaces`; a file from before
  Spaces loads as one "Personal") with `currentSpaceID`; `state.pinned`/`today`/`activeEntryID` are the shown Space's,
  so code that edits "the sidebar" edits the Space on screen, and `allEntries`, `todayFolders`, `allToday`,
  `space(of:)` span them. Favorites belong to a profile (`defaultFavorites`, `profileFavorites` by directory; `state.favorites` is the shown
  Space's profile's). `Space`: name, icon (emoji or "sf:"), `color` (the Window colour: `SpaceLook` washes it over
  Ray's sidebar colour, the window's `ThemeBackdropView` cross-fades to it), `accent` (`ProfileColor.override`, over
  the setting's colour while it shows; app-wide: one normal window), `profile` (an engine profile directory "Space
  <uuid>", loaded with `loadProfile`; the controller's `profile` is the shown Space's and `coreProfile(for:)` opens each
  entry in its own). `select` of a tab in another Space enters that Space first (`enterSpace`); Chrome's own
  activation of another Space's tab is ignored; a close's successor stays in the Space. Sidebar: the Space's name heads
  its list (`SpaceHeaderView`), its icons sit in the footer (`SpaceDockView`, Arc's 26 pt cells, dots past what fits,
  hidden with one Space) with a + (New Space); a switch or a two-finger swipe (`SpaceSwipeScrollView` hands a
  sideways gesture to `spaceSwipe`, decided at its start) slides a picture of the leaving list cut per row and the incoming list's own rows by their frames
  (a picture of rows made for the switch came out blank, and AppKit undoes layer transforms; `SpaceSlide`; state log
  `blankBands`) as two pages side by side, favorites, name and rows together (the old page pictured from the
  favorites' and the list's own layers, `SpaceSlide.page`, its layers added and removed with no implicit fade; the incoming favorites move with the rows; the sidebar
  clips to its bounds so nothing shows over the page) (the owner's recording, 2026-12-01: no trail, no
  fade), on `SpaceSlide.response`/`damping` (0.3 s, critically damped), the window colour changing in 0.1 s. A switch
  during a slide lands it first (`settleSlideNow`, state log `settledEarly`), so each switch animates. The footer's +
  is a menu (New Space…, New Folder, New Tab). New Space makes the Space and goes there, its sidebar Arc's "Create a
  Space" form in Ray's look (`Host/SpaceCreate.swift`, `SpaceCreateView` in `SidebarView.spaceForm`, the owner's
  recording and `docs/mocks/spaces-create.html`; Edit Space… the same form with Done and Delete Space…): name with an
  icon button (`SpaceIconPicker`, a `Panels` panel: Emoji / Icon, search by Unicode name, category tabs, trash), the
  Profile pop-up (New Profile… opens `NewProfileCard`), Theme (`SpaceThemePanel` beside the sidebar: Light / Auto /
  Dark as `Space.mode`, applied by `applySpaceMode`; the Window colour and its `strength`; the Accent); live preview;
  Cancel or Escape removes a new one (tabs opened meanwhile go to Recently Closed); leaving the Space or deleting
  it ends the form as Done; Create pops its icon (`SpacePop`). ⌘1–9 and ⇧⌘]/[ stay in the Space on screen
  (`state.shownEntries`); ⌘W in an empty Space closes nothing while the window has more; a Space with no tab to
  come back to shows nothing (never its first pin); Today rows whose tab closes to change profile stay (`keepOnRemove`); Delete Space tags live
  tabs so ⇧⌘T keeps their history and lands on a loaded neighbour first, and is a sidebar edit: ⌘Z brings the Space
  back with its pinned and Today (unloaded; `SidebarSnapshot.spaces`), ⇧⌘Z deletes it again. A switch ends a rename
  (Done) and puts a dragged row back (`endInteractionsForSpaceSwitch`). A tab a page in another Space opens stays
  there, unseen, with an "Opened in ‹Space›" note (state log `offSpaceOpens`; check `space-background-open`). A
  swipe's colour takes each Space's strength and the incoming one's Light/Dark. Settings › Spaces edits with Settings rows. Menus: the footer icon's and the name's (Edit Space…, Move Left/Right, New Space…,
  Delete Space…, which asks, `PanelQuestion`, Delete dead 0.5 s, its tabs to Recently Closed in one batch), Move to ›
  a Space in row menus, the Spaces menu (⌃1–9, ⌥⌘→/←). Today folders are Chrome groups only on the default profile
  (`TabGroupSync.today(of:)`). `ClosedTab.spaceID` reopens into its Space. The command bar's tab rows of another
  Space say "Switch to Tab · ‹Space›" (`Suggestions.spaceName`). The import makes each Arc/Zen Space a Space
  (`ImportedSpace`: Arc's first gradient colour (else its mid tone) the Window, the Accent left to the profile colour, its named icons through
  `ArcIconNames`, Open Arc's table; one of the same name is joined; a fresh Ray's empty Personal takes the first). Little Ray's ▾:
  Open in ‹Space›. Test commands `space switch|click|next|previous|new|edit|delete|deletenow|menu|swipe <dx> [steps]
  [hold]|release|editor name|icon|window|accent|custom|profile|iconpicker|theme|newprofile|closepanel|confirm|cancel|question|move|state`, `littleray
  openinspace <n>`; state log `sidebar.spaces`, `littleRays[].openInSpaces`; checks `spaces`, `spaces-migrate`.
- Profiles (`ProfileInfo` in `Host/Spaces.swift`, `BrowserWindowController` `// MARK: Profiles` and `// MARK: Spaces in
  Settings`, `Host/SettingsSpaces.swift`, `Host/SettingsProfiles.swift`; owner's picks of `docs/mocks/profiles.html` and C
  of `docs/mocks/settings-spaces.html`, 2026-11-25). `SidebarState.profiles` (Sidebar.json `profiles`, Default first,
  `tidyProfiles` keeps one per directory a Space uses): name, colour, `source` ("arc:Profile 1", so a re-import finds
  it). Settings › Spaces (`SpacesPaneContent`, pane `spaces`; `ray://settings/spaces`, Chrome's `/people`,
  `/profiles`, `/manageProfile`; owner's pick B of `docs/mocks/settings-spaces.html`, Arc's): `ProfileGroupsView`,
  each profile a group (header with New Space… (`addSpaceFromSettings(profile:)`) and a ⋯: Rename… (a field at the
  top of its card), Colour ▸ (presets, Custom… on the colour pad), Delete Profile…), its Spaces as `SettingsItemRow`s
  whose click opens `SpaceSettingsEditor` after the row (Settings rows: name, icon, Window, Accent, Profile (moves the
  Space), Delete Space…; every change through `applyFromSettings`), New Profile… at the end (`addProfileFromSettings`:
  a profile with a Space). Copy to Another Profile… in the ⋯ (`Host/ProfileCopy.swift`, pick A): a `PanelQuestion` over
  Settings with To and boxes; passwords through Chrome's export (one re-auth, a 0700 temp file overwritten and
  deleted) then `ac_passwords_add`, history `ac_history_query` → `ac_history_import`, addresses → `ac_autofill_save_address`,
  extensions as Web Store pages opened in a Space on the target; never cookies or cards (test commands `spacespane
  copy|copyform|copygo`). `deleteProfile`
  (pick 2A): its Spaces move to Default (`changeProfile`), its favorites go, the engine deletes its data
  (`RayCoreEngine.delete`). The data panes' profile (pick 3B): `SettingsDataProfile` (the Space on screen's profile
  until a pane's `ProfileChooserView` pop-up, the section `<pane>.profile` at each pane's top, hidden with one
  profile, picks another); `SettingsPages.profile` and `settingsDataProfile` read it, and each pane reloads on
  `SettingsDataProfile.didChange`. Import (pick 4A): an Arc profile other than Default gets a Ray profile of its own
  (`importProfile`), and `ImportRun` writes everything into it (`profileDirectory`; its Spaces and favorites in
  `addImported`). Little Ray opens in the normal window's current profile; Open in Ray into a Space on another
  profile opens the page there afresh. The command bar shows other Spaces' tabs only when typing, one at most,
  after this Space's tabs, unless it's the inline-completed lead (`Suggestions.fewerFromOtherSpaces`). Test commands
  `spacespane state|pick|new|name|icon|window|accent|profile|delete|confirm|profileopen|profilerename|profiledelete|
  dataprofile <n>` (1-based); state log `sidebar.spaces.profiles`, `deletedProfiles`, `littleRays[].profile`,
  `commandBar.rows[].space`; checks `profiles`, `import-browser` (Arc's Profile 1).
- `ColorPad` (`Host/ColorPad.swift`; owner's pick A, 2026-11-25): Ray's own colour picker, a saturation/brightness pad
  over a hue bar with the hex, in a borderless child window under the + it came from (`ColorPadPopup.show(from:hex:
  onChange:)`; a click elsewhere, Escape or Return closes it). Every `SwatchRow` with `onCustomHex` uses it (Space
  theme, Settings › Spaces, Appearance, profile colours, the welcome) instead of macOS's colour window. Test command
  `colorpad state|hue <h>|pick <s> <b>|close`; state log `sidebar.spaces.colorPad`.
- Library (`Host/Library.swift`, `BrowserWindowController` `// MARK: Library`; owner's picks 2026-11-27/28, Arc's
  Library spot): one footer button (`archivebox`, owner's pick 2026-12-01; the download ring on it) where Downloads and Bookmarks were, so
  the Space icons sit centred between it and the + (both 13 pt in). It slides `LibrarySheetView` up out of the footer (look B, part
  of the sidebar: `SpaceLook.background` edge to edge, rounded top corners with a hairline (`LibraryTopEdge`), the
  bottom ones tucked behind the footer; `SidebarView.librarySheet` in a clipping `LibraryClipView` at `libraryFrame`,
  the sidebar's width, a fixed height up to 440 pt, on `librarySpring` both ways, at once with Reduce Motion or off
  screen): "Downloads" and "Bookmarks" as words (`LibraryTabButton`) on top with the tab's button at the right (the
  downloads folder, Bookmarks' +), then `DownloadsListView` (`showsHeader` off, in a scroll view) or
  `BookmarksPanelView` (`inSheet`: its width, exactly the body's height, no title or +). Switching tabs crossfades the
  list; the sheet never changes size. It closes on the button, Escape outside a text field, a click on the page or the
  tab list, and keeps a peeking sidebar out (`libraryOpen`; closing it leaves a peek out while the pointer is on the
  sidebar, `pointerHoldsPeek`). Rows and tiles under it don't light up: their hover asks `NSView.isTopmost(at:)`
  (a tracking area fires by geometry alone), and opening it clears any lit one. The button opens Downloads while a file comes in, else
  the tab it was on last (`libraryTab`). Test command `library toggle|tab downloads|bookmarks`; state log `library`
  (`open`, `last`, `dockOffset`, `sheet`); check `library`.
- `TileSelection` (`Host/TileSelection.swift`, from Ardia's `DockSelection`, Apache-2.0): Arc's selected favorite, a
  3 pt ring and a 22 % wash, both the tile's favicon blurred (`BlurredIcon`, cached per image); none for the globe.
  Favorite icons are 16 pt. State log `sidebarFrames.tileRing`; check `tile-hover`. Sidebar icons (rows, tiles, folder
  icons, drop hints) go through `PixelGrid.align` (whole device pixels for the window's scale; a 41 pt row's half-point
  middle smeared favicons on a 1x monitor) and lay out again on a backing change; test command `pixelscale 1|2|off`,
  state log `sidebarFrames.iconsOffGrid`, check `icons-on-pixels`.
- Sidebar width (`Host/SidebarResize.swift`, `BrowserWindowController` `// MARK: Sidebar width`): dragged at the
  sidebar's edge (owner's pick of `docs/mocks/sidebar-resize.html`, 2026-11-12: Arc's look, nothing drawn, with
  Ardia's rubber band). `SidebarResizeHandle`: an 8 pt strip (6 pt of the sidebar's gutter, 2 pt of the page's edge)
  right above the sidebar in the root, docked or peeking (`layoutResizeHandle` keeps it there: under the panels and
  notes that go over the sidebar), hidden while the sidebar is hidden or sliding; the resize cursor by cursor rect and a tracking area (the page under its outer 2 pt
  sets its own); scrolling over it scrolls the list. `SidebarWidth`: 240–480 (the top row's buttons need 234; the
  page keeps 400, so a narrow window lowers the maximum without changing what's remembered), standard 267
  (`SidebarView.width`), whole points always. Past a limit a drag stretches up to 36 pt and springs back on the
  sidebar's spring (`widthSpring`); a double click goes back to 267. `layout()` reads `sidebarWidth` (the peeking
  sidebar and its hold zone too). A peeking sidebar's edge drags as well (owner, 2026-11-12): the page stays, and it
  stays out while its edge is held (`isResizingSidebar` in `schedulePeekEnd`). One width for every window:
  `RaySettings.sidebarWidth` (Settings.json state `sidebarWidth`, left out at 267; out of range is clamped, not a
  number is 267); `rememberSidebarWidth` posts `sidebarWidthDidChange` and the other windows follow. Private windows
  follow and drag but never save. No keyboard or VoiceOver resize. Test command `sidebarwidth <n>|drag <dx>
  [hold]|release|double|sweep <dx> <frames>` (sweep: a step per display frame, timing each layout); state log
  `sidebarResize` (`width`, `remembered`, `min`, `max`, `dragging`, `settling`, `handle`, `steps`, `longestStepMs`,
  `offGrid`, `sweep`); check `sidebar-resize` (own instances, relaunched).
- Multi-select (`SidebarView` `// MARK: Selection`, Arc's): ⌘-click picks or drops a tab (the active one counts),
  ⇧-click picks the shown tabs from the anchor (the last ⌘-click, else the active tab), ⌘⇧ adds a range; neither
  switches tabs, a plain click ends it (on a selected tab, only at the release, so the selection can be dragged).
  Picked rows take the active highlight. Right-click one: Copy N Links | New Folder with N Tabs, Duplicate N Tabs,
  Move to ▸ | Close N Tabs (`sidebar(_:perform:onAll:)`); ⌘W closes them all (`// MARK: Closing`); ⇧⌘C copies every link, one per line
  (`copyLinks`); dragging one moves them all, the rest right after the held one (`sidebar(_:move:to:)` with a list).
  Never saved. Test commands `rowclick <id> cmd|shift|cmdshift|plain`, `selaction newfolder|pin|unpin|close|
  copylinks|duplicate|topinned|totoday|infolder <id>`; state log `sidebar.selection`; check `multi-select`.
- Row menus (`SidebarView` `// MARK: Row menus`, built at the right-click through rows' and tiles' `menuProvider`;
  actions in `BrowserWindowController` `// MARK: Row actions` and `// MARK: Row menus`): Arc's order and words.
  Tab: Copy Link (Copy URL's live key, ⇧⌘C by default), Share ▸ (`standardShareMenuItem`) | Change Icon…, Rename…,
  Use Page Title (once named), Mute / Unmute (`tab.muted`; greyed while silent, as Arc), Edit Pinned Page ▸ (Edit
  Favorite Page for favorites: Back to Pinned URL when away, Replace Pinned URL with Current, Edit…) | Duplicate,
  Add to Favorites, Move to ▸ | Remove Pin and Close Tab (pinned), Remove from Favorites and Close Tab (favorite),
  Close Tab (Today). Folder: Share Folder… (macOS's share picker at the icon) | New Nested Folder… or New Tab in
  Folder (Today), Copy All Links | Change Icon…, Rename…, Colour ▸ | Duplicate, Move to ▸ | Close Tabs (Today),
  Delete. Move to ▸: Pinned and Today (unless already at that top level), New Folder (tabs), then each folder it can
  go into (Today's only take tabs). Change Icon… on a tab or favorite reuses `FolderIconPicker`; the entry's `icon`
  (`FolderLook.tabIcon`, a template symbol or an emoji) replaces its favicon, the trash button brings it back.
  Duplicate: a live tab through the engine's `duplicate(_:profile:foreground:)` (history kept) right after it and
  active; unloaded ones and folders (with everything inside, `SidebarEntry.duplicate()`) as unloaded copies. Edit…
  edits the pinned address in the row's rename field; what's typed goes through `AddressInput.url(for:)` and only
  http(s), chrome and about pin (`isPinnable`); a tab on its pinned page follows it. Leftovers in docs/MISSING.md.
  Test commands `rowmenu <id>` (titles: "~" greyed, "[shift+cmd+c]" keys, "a > b|c" submenus), `rowmenu <id> press
  <title>` ("Move to > Today"), `rowaction copylink|share|duplicate|mute|topinned|totoday|replacepin|editpin <id>`,
  `rowaction pinurl <id> <url>`; state log `muted` per entry and `sharedLinks` (test builds never show the picker).
  Check `row-menus`.
- Tab names (Arc's Rename): `SidebarEntry.customTitle` (Sidebar.json `customTitle`, optional; `name(from:)` makes
  it one plain line of at most 200 characters), which `displayTitle` prefers over `pageTitle`; page title updates
  only ever write `title`. Rows' menus (tiles too) have Rename… (the `.renameFolder` action, for tabs as well) and,
  once named, Use Page Title; a double click on a tab's title renames it; a favorite's field sits in a lifted row
  under its tile (`SidebarView.beginRename`). `BrowserWindowController.setName` (MARK Tab names) commits: empty or
  the page's own title clears it. The command bar (shown, and found by it or the page's title), Recently Closed and
  ⇧⌘T use it; imports keep Arc's and Zen's names as names (`ArcImport.Node.tab`'s `name`). Never logged in normal
  runs. Test commands `rowaction rename <id>`, `rename <id> [text]`, `rowmenu <id>`; state log `customTitle` and
  `pageTitle` per entry; check `tab-rename` (restore compares every name after the relaunch).
- `Extensions` (tiles in site controls, whose sliders button is in the sidebar's address field too while the page
  address bar is off; action popups in a borderless child window under that button, Crest's way: rounded, no arrow, sized by the page, closed by a click elsewhere, Escape, a tab switch, Ray
  going to the background or the page closing itself; state log `extensionPopupView`, check `extensions` reads its
  pixels back with `onscreen on`; the install prompt is a `Panels` question that waits 0.5 s, Return does nothing; a .crx
  dropped on a page installs through it (the engine's `ac_extension_drop.mm`), and one that fails says why in a top
  note, `engine:extensionInstallFailed:tab:`; test commands `crxdrop <path>` (a real AppKit drop on the page's
  `WebContentsViewCocoa`), `extfailed <message>`; check `extension-crx-drop`, which builds a signed CRX3 itself),
  `Downloads` (the footer's Library button, ⌥⌘L; the list is the Library sheet's Downloads tab, over the sidebar,
  a peeking sidebar kept out while it's open; cancel/keep/pause/resume/remove go through `ac_downloads_command`; a held dangerous download's Keep and Discard are `PanelButton`s,
  Discard leading, Keep dead 0.5 s, Return nothing; test command `dlhold <id>` fakes one, state log
  `downloadAnswer`, check `download-held`), `FindBar` (⌘F,
  on `SurfaceBackdrop`, dropping in on the panels' spring),
  `PermissionPrompt` (site permissions, only over their own tab), `PasswordPrompts` (`Host/PasswordPrompt.swift`,
  `BrowserWindowController` `// MARK: Password prompts`: the engine's `passwordPrompt` as a `Panels` panel at the
  page's top right, Ardia's spot; one per tab, put away on a tab switch or another panel and shown again on return,
  Escape or a click outside is "not now", buttons dead 0.5 s, Return does nothing; "saved" is a note; the fill
  dropdown and generation are Chrome's own popups, `autofillSuggestions` in the state log; test command
  `pwprompt press save|never|notnow|update|nope|close`, state log `passwordPrompt` (shape only); check
  `password-prompt`; `PromptCardView` in that file is what all the save prompts share: a `PanelQuestion` (icon tile, title over
  the full origin, answers) whose accessory it is (a line, a well, a footnote)), `AutofillPrompts` (`Host/AutofillPrompt.swift`,
  `BrowserWindowController` `// MARK: Autofill prompts`: the engine's `autofillPrompt` (`saveAddress`,
  `updateAddress`, `saveCard`; local cards only, the engine skips Payments upload, IBAN and offers) as the same card in
  the same spot, Chrome's title, lines and accept label, "Not Now" is `decline`, Escape or a click outside `dismiss`;
  Chrome closes it when its tab is hidden (`closed`) and asks again on return; no card number reaches Ray; test
  command `afprompt press accept|decline|close`, `afprompt has <text>`, state log `autofillPrompt` (shape only); check
  `autofill-prompt`, whose card form is on the HTTPS fixture), `ArcImport` (the old Import from Arc…, sidebar
  only; its action still exists without a menu item).
- Page prompts (`Host/PagePrompts.swift`, `Host/CrashedPage.swift`, `BrowserWindowController` `// MARK: Page prompts`;
  look A of `docs/mocks/page-prompts.html`). `PageQuestions`: the engine's `externalAppRequest` as Ray's "Open “App”?"
  (the app's icon and name from macOS, the engine's full origin, "Always allow <origin>" only when the engine allows
  remembering, Cancel/Open) and `tabBecameUnresponsive` as "Page not responding" (Wait / Exit Page in red, Escape is
  Wait, gone on `tabBecameResponsive`); Return answers neither: `PanelQuestion`s from `questionAnchor`, buttons dead
  0.5 s, one per tab, put away by a tab switch or another panel and shown again on return; another site cancels a
  link's. An "always" goes into Chrome's per-origin list, which Settings › Privacy's apps list reads (reloads when its
  window is key). A link no app opens gets a note. Test builds pass the engine `externalProtocolNoLaunch` (never opens
  another app; `pageQuestion.launches` in the state log). `BlockedPopups`: `didBlockPopup` as a "Pop-up blocked" note
  (asks; count in place; Open opens them all, Always Allow through `openBlockedPopup(_:always:)` on the first); one note
  per page, cleared on commit, put away on a tab switch. `CrashedPages`: `rendererGone` on the active tab shows
  `CrashedPageView` over the page card (root, above `pages`; "This page crashed" / out of memory / "keeps crashing"
  within 10 s; 22 pt medium title, 13 pt grey line, Reload; Return does nothing); a hidden tab's reloads when next shown. Quitting with downloads: `CloseWarnings`
  (`confirmDownloads`, in General below). Test commands `pagequestion press <n>|check|escape`, `crashed reload`,
  `warning ready`; state log `pageQuestion`, `blockedPopups`, `crashedPage`; checks `app-link-prompt`, `popup-blocked`,
  `crashed-page`, `page-unresponsive` (waits for the engine's 15 s), `quit-with-downloads`.
- Screen sharing (`Host/ScreenShare.swift`, `Host/SharePicker.swift`, `BrowserWindowController` `// MARK: Screen
  sharing`; owner's picks in `docs/mocks/screen-share.html`: picker B, note B, marks A). The page script wraps
  `getDisplayMedia` (every frame; refuses without a click or the display-capture policy, as Chrome does) and posts
  `displayMedia`; `SharePicker` (one per window, one request per tab, put away by a tab switch, cancelled by another
  site) shows `SharePickerView` from `questionAnchor`: Tabs / Windows / Screen cards with pictures, nothing chosen,
  Share dead 0.5 s and until a pick, Return nothing, the asking frame's full origin. Share calls
  `RayCoreEngine.allowDesktopCapture` (that source, frame and origin, 15 s) and answers the frame, which opens it with
  getUserMedia. Windows are `window:<id>:0`: macOS captures them, Ray's own included (Chrome's picker gave Ray's window,
  a views widget, a widget id and captured Chrome's compositor, which never draws Ray: that's why it failed).
  `ShareSources`: ScreenCaptureKit lists and pictures, only with Screen Recording permission (else a line and Open
  Settings); test builds fake them (`share permission on|off`). `ScreenShares` (app-wide) follows the engine's
  `didChangeMediaAccess` `screen`, with what Ray granted: kind, origin, the shared tab; Share This Tab Instead
  (`shareThisTabInstead`) restarts the capture, so an end counts after 1.5 s. `ChromeShareBar` hides Chrome's floating
  bar (borderless views widget, status level, all Spaces) for 4 s after a window or screen share starts.
  `ShareIndicators`: the held `screenShare` note at the top centre (Stop Sharing, Share This Tab, ✕; gives way to a
  panel, back when it closes), `SharedPageRing` over the shared page card, and the rows' share marks
  (`SidebarView.share(for:)`, in the sound mark's slot; click stops). Test commands `share segment|pick|double <n>`,
  `share audio`, `share press share|cancel|settings`, `share escape|stop|fakebar|mark <id>`, `share snap|windowsnap
  <path>`; state log `screenShare`, `sidebarFrames.shareMarks`; check `screen-share` (pictures with `SNAP_DIR`).
- `TabSwitcher` (`Host/TabSwitcher.swift`, `BrowserWindowController` `// MARK: Tab switcher`): Arc's ⌃Tab switcher
  (sizes from Cra's measurements of Arc 1.170 and the owner's recording; look B of the mocks, owner 2026-11-04). With
  `recentTabCycling` on, ⌃Tab opens a walk over the up to 5 most recent tabs (current first, as many as fit the
  window; `switcherOrder`, Ardia's `recentTabIds`: a tab opened behind and never shown comes right after its opener,
  newest first, so one ⌃Tab after a ⌘-click goes to it; state log `recentOrder`) on card 1 (⌃⇧Tab: the last); the panel (`TabSwitcherView`, on `SurfaceBackdrop`, 22 pt corners, 180×158
  cards on a 182 pitch, 158×105 pictures, the selected card `SelectedRow`'s wash)
  shows after 0.15 s, centred on the whole window, below `floating`, with no animation (Arc has none). Tab / ⇧Tab and
  ← → move and wrap; the pointer picks a card (once it has moved since the panel showed); releasing Control (the
  `flagsChanged` monitor's `endTabCycle`), Return or a click switch through `select`; Escape, a click outside, any
  other key, another switch or the window resigning cancel. ⌃W (Arc's, after Circa's) closes the chosen card's tab
  through `closeByUser` (Recently Closed, ⇧⌘T); its card leaves and the walk goes on from the next one, ending with no
  card left, or at once if Control is no longer down (`TabSwitcher.controlIsHeld`, read from the keyboard; test
  builds' synthetic keys hold it until `key ctrlup`). A tab closed otherwise leaves its card (`removed`). The page never changes during the walk, and a quick tap
  switches with no panel. One press can arrive by the switcher's key monitor, the menu's ⌃Tab and Chrome's redispatch
  of an unused key: `tabPressed` moves once per event timestamp. Off, ⌃Tab walks the sidebar at once (`cycleTab`).
  `TabPictures`: the tab left is pictured in `select` and the current one when a walk starts (engine
  `copyPicture`, only a shown page has a surface; scaled to 316×210 px, top of the page); tabs never shown this run
  get Arc's empty card. A tab is copied once however many callers ask (a switch from Ray's own command reaches
  `select` twice; 2 s before it asks again) and the page's bitmap is fitted to the card off the main thread (a
  utility queue), in the page's own colour space (converting every pixel to sRGB was two thirds of 10 ms): the
  full-size picture on the main thread was half of a tab switch's CPU. State log `tabSwitcher.pictureCopies`. A picture lives only while its tab is open (`drop` in `didRemove`; a copy that comes back
  after the tab closed is refused; state log `tabPictures`, check `tab-pictures-dropped`). Test commands `key ctrltap`, `key left|right|return`, `tabswitcher hover|click <n>`; state log
  `tabSwitcher` (`open`, `shown`, `items`, `titles`, `pictures`, `index`, `style`, `closed`, `last` with
  `how`/`chosen`/`closed`); test command `key w ctrl keywin` for ⌃W;
  checks `tab-switcher` (photos with `SNAP_DIR`), `settings-recent-tab-cycling`.
- `Notes` (`Host/Notes.swift`): short messages on the page at one of six `NoteSpot`s (corners, top and bottom
  centre), one note per spot, never stacked; notes in different spots show together. Any feature:
  `controller.notes.show(Note(text, detail:, icon:, figure:, actions:, spot:, lasts:, key:, asks:))`, which returns a
  `NoteHandle` (`update`, `dismiss`); `notes.update(key:)`, `dismiss(spot:)`, `dismiss(key:)`. A new note in a taken
  spot reshapes the one there (box on the spring, words crossfade 120/180 ms); a same-shaped update (a download's
  bytes) changes in place; a `figure` ("110%") rolls only the digits that changed. A key lives in one spot. A centre
  note that would meet a corner note moves one row in. Motion is the sidebar's spring (response 0.26, damping 0.86;
  no bounce, scale or blur): 8 pt in from the spot's edge with a 160 ms fade, 160 ms out; Reduce Motion fades only.
  `lasts` `.auto` (2.4–6 s by length, 6 s with a button, 1.4 s for a figure), `.seconds`, `.held`; hovering holds.
  Copy: a label of what just happened is Title Case as Arc's ("Copied Current URL", "Password Saved"); longer is a
  sentence in sentence case, no full stop.
  `asks`: buttons ignore clicks for 0.5 s, the last one is the primary (profile colour). Look: Settings › Appearance ›
  Panels and notes (`surfaceStyle`, `SurfaceBackdrop`).
  Spots in use: ⇧⌘C's "Copied Current URL" (3 s, Share), "Opened in Background Tab" (a link the page opened
  behind it, key `backgroundTab`) and the zoom level (never when Ray applies the default zoom)
  top right, below the find bar while it's open; downloads bottom left (progress, then "Downloaded", Show); Cast
  errors bottom; Cleared Site Data and JumpCloud (key `jumpcloud`, each replacing the last) top. State log `notes`
  (`spots` with text, frame, target size, style, truncated; `steps` entered/reshaped/rolled/madeWay/left;
  `pressed`, `tooEarly`, `shift`) and `noteText` (every shown note's text); test command `note
  show|ask|press|dismiss|hover|progress <spot> …`; check `notes`.
- `SurfaceBackdrop` (`Host/Surface.swift`): the look notes, panels, permission prompts and the downloads panel
  share: Settings › Appearance › Panels and notes (`surfaceStyle`, Glass default; 0.6.0's `noteStyle` loads into it
  through `aliases`). Glass is an `NSVisualEffectView` (`.popover`, within the window) under a wash; Solid is the card
  colour (`SurfaceBackdrop.solidFill`, also what accents are measured against). A 0.5 pt edge; the owner view's
  layer carries the shadow (`SurfaceBackdrop.shadow(on:radius:)`, in its `layout`). It follows the setting itself.
- `Panels` (`Host/Panels.swift`): anything that opens from a button over the page, one per window (opening another
  closes the open one). `panels.open(PanelSpec(name:, content:, anchor: PanelAnchor(rect:, below:, trailing:,
  button:, hold:), closesOn:, origin:, asks:, onClose:))` returns a `PanelHandle` (`show(newContent)`,
  `contentChanged()`, `close()`). The content sizes itself (its frame); the panel hangs 6 pt from the anchor rect
  (asked again on every layout), its trailing or leading edge on the button's, kept 8 pt inside the window, below
  `floating`. It grows out of the button (8 pt, 97 % scale about the button's corner) on the sidebar's spring with a
  140 ms fade; reshapes on the spring when its content changes (old content out in 110 ms, new in over 170 ms, held at
  the button's corner); closes in 140 ms toward the button (90 ms when another takes its place). Closes on a click
  outside (not on its button), Escape, a tab switch, the window resigning key, or `.otherSite` (the active tab
  committing another origin); `asks` never closes on an outside click. `PanelAnchor.align` is leading, centre or
  trailing; `overSidebar` puts it above a peeking sidebar and keeps the peek out; `onReturn` is Return's answer. Notes under a panel that opens leave (`Panels.onOpen` → `notes.dismiss(overlapping:)`).
  Return and waiting, one rule: a prompt a page brought (permission, extension install, password save, held
  download) has no `onReturn` (Return does nothing to it); a question before something destructive or that gives
  something away cancels on Return and its action takes no click for 0.5 s (`SettingsConfirm`, site controls' Clear,
  state log `siteControls.clearReady`); only the quit and close warnings confirm on Return.
  `PanelKit`: `stack`, `header`, `row` (`SettingRow`), `choice` (a ticked list row), `back`, `separator`;
  `PanelButton` (28 pt, primary in the profile colour, destructive in red); `ButtonLook` is the look every button of
  Ray's own shares (`PanelButton`, `NoteButton`, `AccentButton`, the welcome's 30 pt `OnboardingButton`): 8 pt
  corners, grey wash or filled, darker under the pointer and pressed, 0.45 disabled; `PanelQuestion` (title, optional site
  (full origin), wrapping message, optional icon (`tile` puts a symbol on a tile), a `PanelQuestionAccessory` at full
  width (the save prompts' well) and "Don't ask again", buttons that wait each time it appears). Site controls' pages: "…", a permission's
  choices (`choices:<type>`), Clear Site Data's question (`clearData`). Permission prompts keep
  their per-tab queue and top-left spot (`PermissionPrompts`) on the same surface, `PanelButton`s and spring. State
  log `panels` (`open` with name, frame, anchor, target size, style; `steps` opened/reshaped/closed;
  `lastClosedBy`); check `panels`.
- `LinkPreview` (`Host/LinkPreview.swift`, `BrowserWindowController` `// MARK: Link preview`): the hovered link's
  address (`tab:didChangeStatusText:`, active tab only) in a pill at the page's bottom left (owner's pick, Ardia's
  size: 6 pt in, 22 pt tall, 12 pt text; 8 pt corners and the surfaces' shadow on `SurfaceBackdrop`; mock
  `docs/mocks/tab-details.html`). Chrome's timing, as layer animations: shows after 80 ms (120 ms fade), waits 250 ms
  after the link is left and fades over 200 ms, swaps text in place; a third of the page wide, grown to the page's
  width after 1.6 s on one link (at once); moving over a note rides the notes' spring. Text from `LinkPreview.parts` (`AddressInput.addressParts`: host leads in medium, `user:pass@` hidden,
  percent-encoded; mailto/tel/sms whole; `javascript:` and the like their scheme only), cut at 2,048 characters.
  The pointer within 20 pt of it (a local mouse-moved monitor, only while it shows) sends it to the bottom right; it
  sits on a bottom corner note (`Notes.settledFrame`, the downloads note) instead of under it; never takes a click;
  a tab switch hides it (`Panels.onTabSwitch`). Test command `linkpreview status <url>|clear|pointer <x> <y>|hide`;
  state log `linkPreview`; check `link-preview` (a real hover through DevTools).
- `SwipeIndicator` (`Host/SwipeIndicator.swift`, `BrowserWindowController` `// MARK: Swipe indicator`): the back/forward
  swipe's chip, Dia's (owner's pick A of `docs/mocks/swipe-indicator.html`, sizes from Ardia's `SwipeOverlay.tsx`): the
  panels' frosted surface as a 72 pt circle with a bold chevron at half strength, sliding in from the page's edge with
  Chrome's progress and stopping 14 pt in; armed (letting go navigates) it grows to 82 pt on the sidebar's spring, the
  chevron goes solid, a white wash in light mode and a `.levelChange` haptic. Let go: shrinks and fades if Chrome
  navigated, else slides back out (1 s deadline); Reduce Motion fades in place. In a clip view on the page's rect,
  below `floating`; a tab switch hides it. Chrome still recognises the gesture (`HistorySwiper`); `ChromeSwipeHook`
  wraps `HistoryOverlayController`'s `showPanelForView:`, `setProgress:finished:` and `dismiss` and
  `ChromeRenderWidgetHostViewMacDelegate`'s `navigateInDirection:onWindow:` through the Objective-C runtime (installed
  with the first window's indicator) and hides Chrome's half-circle view; if an engine bump renames them, Chrome's
  overlay comes back and `swipe-indicator` fails. Test command `swipe start back|forward|progress <n> [finished]|
  navigate|dismiss` (Chrome's real overlay on the active tab, its real delegate navigating), `swipe reducemotion
  on|off|system`; state log `swipeIndicator` (`target` is the settled frame, `steps`, `haptics`, `chromeHidden`).
- Sound mark (`SidebarView.sound(for:)`, `BrowserWindowController` `// MARK: Tab sound`): `tabDidChangeAudio`
  refreshes the entry; a row shows Ardia's 12 pt `speaker.wave.2` / `speaker.slash` button right after the favicon
  (title and slash move over 18 pt) while the tab is audible (the engine holds it 2 s after sound stops) or muted, and
  its click is the row menu's Mute; a favorite shows an 8 pt filled speaker in its bottom right, no click. Test
  command `soundclick <id>`; state log `sidebarFrames.sounds`, `audible` per entry; check `tab-sound` (muting only:
  test instances run with `--mute-audio`, so no page is ever audible there).
- `AutoPictureInPicture` (`Host/AutoPictureInPicture.swift`): Settings › Tabs › Automatic Picture in Picture (Arc's,
  on by default) is Chrome's own automatic PiP (`AutoPictureInPictureTabHelper`, with the engine's host-visibility
  hook): `RayCoreEngine.setAutoPictureInPicture` (Chrome's content setting plus the engine's switch), started from
  the first window's `observeSettings`. Chrome reads which page the user sees from `noteShown(byHost:)`:
  `PageContainerView` notes a page left 0.3 s after a tab switch, and (`// MARK: Window sight`, Ardia's
  `seenByUser`) the shown page of a window that's covered, minimised or on another Space, never during a full-screen
  transition or on a locked screen; a test window counts as seen. main.swift's `// MARK: Picture in picture` passes
  `BrowserInitiatedAutomaticPictureInPicture` (Ardia's flag: any page's one playing video, not only pages with an
  `enterpictureinpicture` handler). Chrome's rules stand (https, playing with sound, or a call on camera/microphone);
  Chrome closes its own auto PiP when the tab shows again. `tab(_:didChangePictureInPicture:)`
  (`// MARK: Picture in picture`) logs `pictureInPicture` (`steps` with entry, kind, active, `tabShown`, `auto`;
  `windowSeen`). Test command `sight hidden|visible|off`; `RAY_FAKE_MEDIA=1` (test builds) gives a hidden instance
  Chrome's fake camera and `--ray-background`, under which the engine keeps PiP windows invisible. Check
  `auto-picture-in-picture` (a call on the HTTPS fixture: `--mute-audio` keeps the video route from firing).
- `HistoryList` (`Host/HistoryList.swift`, `BrowserWindowController` `// MARK: History list`): back's and forward's
  lists (owner's pick: a `Panels` panel). `HistoryButton.onHistory` (page bar and sidebar back/forward; its own class, since overriding `mouseDown` on every
  `HoverIconButton` changed AppKit's tracking and hung synthetic presses): right-click,
  ⌃-click, a 0.5 s hold (its own tracking loop; a quick click still goes) or a drag down 5 pt. The engine's
  `navigationEntries`, nearest first, at most 12, a title or the address, favicons through `ac_favicons_get`, then
  Show Full History with its live key (not in private windows); 300 pt wide, 32 pt rows, the profile colour's wash
  on the lit row. Click goes (`userGoToOffset`, only if the entry still has that URL), ⌘-click opens an http(s) page
  in a background tab, ↑ ↓ ⏎ Escape; the same button again closes it. Test command `navhistory open|press
  back|forward toolbar|sidebar [click|hold|drag|right|control]`, `navhistory pick <n> [cmd]`, `navhistory key
  up|down|return`; state log `historyList`; check `back-forward-list`.
- `LinksFromApps`: Ray as a web browser to macOS. Info.plist (`build-app.sh`) declares http/https and HTML, XHTML,
  PDF (`AddressInput.documentTypes`; no `file` scheme), so Ray can be picked as the default browser. Ray installs its
  own GetURL and Open Documents Apple Event handlers on willFinishLaunching (AppKit's never reached the delegate);
  links go through `AddressInput.link(fromOtherApp:)` (http(s) only), files only from Open Documents through
  `document(fromOtherApp:)` (real local files of those types). Each opens as a Today tab in the normal window, the
  last one active; links open in `LittleRay` instead while its setting is on. A launch by a link waits for AppKit's launch to finish (its event comes after the engine starts)
  and opens the links in place of the start page. Test command `appopen link|files|direct`; checks
  `open-from-other-apps` and `open-from-other-apps-launch` (a cold start through `open -g -n`, its own data dir).
- `JumpCloudRelay`: JumpCloud Go through Google Chrome (docs/MISSING.md #15: JumpCloud's native helper serves only
  browsers on its signature list). Setting `jumpCloudRelay` (Settings › Passwords, group "Signing in", off) read at
  trigger time; `tabDidCommitDocument` of a normal tab whose engine `committedOrigin` is https
  console(.eu)/sso(.eu).jumpcloud.com (no port) and path `/login` (`JumpCloudLogin.match`) starts Ray's own Chrome:
  `RelayChromeApp` finds `com.google.Chrome` and checks its signature (`identifier "com.google.Chrome" and anchor
  apple generic and certificate leaf[subject.OU] = "EQHXZ8M8AV"`, resources not hashed) before every launch;
  `RelayChrome` posix_spawns it with only fds 0–4 (`--user-data-dir=<data>/JumpCloud Relay` made 0700,
  `--remote-debugging-pipe`, `--no-first-run`, `--no-default-browser-check`, `--no-startup-window`; never a port),
  CDP as NUL-separated JSON on fds 3/4, reaped on exit, Browser.close then SIGTERM/SIGKILL. A relay runs headless
  first: `--headless=new` (Chrome's new headless is the full browser on that profile, extensions and native
  messaging included; no window, no Dock icon) and `--user-agent=` ordinary Chrome's reduced UA for the bundle's
  `CFBundleShortVersionString` (`RelayUserAgent`; no version, no headless), then `Target.createTarget` about:blank,
  `Target.attachToTarget` (flat), `Emulation.setUserAgentOverride` with Chrome's own brand list (no
  HeadlessChrome) and `Page.navigate` to the console's own `/login` (never the app's SAML/OIDC URL). Never activated,
  so a full-screen Ray keeps its Space and Ray never takes focus back. Not signed in within `headlessDeadline` (10 s
  from Chrome's answer), or headless Chrome quit, lost its page or never answered: it's closed and the relay starts
  again in a visible Chrome, 440×620 over Ray's window, brought forward as before unless Ray's window is full screen;
  then a note "Finish signing in to JumpCloud in Chrome" whose button (`showChrome`) brings it forward. A
  `/userconsole` URL (`Target.targetInfoChanged`) is signed in: `Storage.getCookies`, only jumpcloud.com and
  subdomains (`isJumpCloudDomain`, dot boundary), `ac_site_data_clear` on jumpcloud.com (the import keeps cookies Ray
  has) then `ac_cookies_import` through `callWithSecret`, and the tab reloads if still on that login page, or, signing in for an app (`context=sso|oauth` with `redirectTo`),
  goes on as the login page would after its own sign-in (`JumpCloudLogin.continuation`: `ssoRedirectUrl`
  https://sso(.eu).jumpcloud.com/ or `oauthRedirectUrl` …/userconsole/oauth2/, then `redirectTo`; that host only;
  read from the address the page committed with, since signed out it can rewrite itself to bare `/login`),
  since the page never forwards a session it didn't make. Step-up: `/login/stepup` asking for JumpCloud Go
  (`factors`/`mfaType` with `durt`; an app's policy wants a fresh check on a session Ray has, which Ray can't answer)
  relays too (`Match.stepUp`, also when a signed-in login page moved on to it by itself before the relay started):
  Chrome opens the step-up page (only `factors`, `step`, `mfaType`), and after the import the tab goes on to the
  app's pending sign-in (the committed login page's, else the nearest console `/login` with one in the tab's
  history, `JumpCloudLogin.afterStepUp`), else back to the app's own page before JumpCloud's, else reloads; state log
  `stepUps`, `backToApp`. Ray comes
  back to the front only after a relay that brought Chrome forward. Deadlines: 15 s for each Chrome's first answer (a
  policy may forbid the pipe), 120 s to sign in overall; one relay at a time. With the setting off, a JumpCloud login page gets a note once per launch ("JumpCloud Go works in Ray: turn it on in
  Settings", its button opens Passwords at the switch; test command `jumpcloud opensetting`). While it runs, a held note says "Signing in with JumpCloud Go…" (its result replaces it). A login page relays unless the tab has
  reached the console (`/userconsole`) 1.5 s after it commits (signed in, JumpCloud's script moves on by itself); a tab that relayed twice in
  60 s gets a note on its next login page, not another relay (a retry relays, a page that keeps coming back stops).
  Set Up… (Passwords' own row,
  `SettingsJumpCloud.swift`) opens a visible Chrome on JumpCloud Go's Web Store page (a relay while it's open uses a
  window in it); Chrome quits when its last window closes. Never the Keychain, never the user's Chrome profile; logs
  only the result name. Test builds use only `RAY_JUMPCLOUD_RELAY_CHROME` (a stand-in, unchecked; never real Chrome),
  `RAY_JUMPCLOUD_RELAY_CHROME_VERSION`, `RAY_JUMPCLOUD_RELAY_DEADLINE` and `RAY_JUMPCLOUD_RELAY_HEADLESS_DEADLINE`;
  test command `jumpcloud setup|verify <app>|fullscreen on|off|showchrome`; state log `jumpCloudRelay` (`mode`,
  `lastMode`, `activations`, `fallbacks`); check `jumpcloud-relay` (own instance, `MAP console.jumpcloud.com` to a
  fixture, `tests/jumpcloud-chrome-standin.mjs` as Chrome).
- Import: `Importer/` is Ardia's import core (Apache-2.0, `swift test --package-path Importer`, fixtures only, never a
  real profile), compiled into the app. `ImportSession` (the contract the screens use: `ImportItem`, `ImportSource`,
  `sources()`/`preview`/`run`) and `ImportWriter` (reading off the main thread, one Keychain prompt for the source's
  "<Name> Safe Storage" only when passwords/cookies/autofill are chosen, writing the sidebar through
  `addImported`, history through `ac_history_import` in 1,000-row batches, passwords/cookies/autofill through
  `EngineCalls.callWithSecret`, which wipes the bytes as soon as the engine has parsed them, bookmarks into one
  "Imported from <Browser>" folder with `ac_bookmarks_apply`). Never another browser's settings. Test builds read
  only `RAY_IMPORT_SOURCE_DIR` (fixtures) and `RAY_IMPORT_SECRET`, never the Keychain (checks `import-browser`).
- `Onboarding`: the first-run overlay (welcome, where you're coming from, what to bring, moving in, open links in Ray
  (`defaultBrowser`: Make Default is `GeneralSystem.makeDefaultBrowser`, the flow moves on at macOS's answer; "Not
  Now" skips; left out when Ray already is the default), your colour, three keys), shown until "Start browsing" sets `onboarded` in Settings.json: on a new data dir and, once, on every
  profile from Ray 0.2.0 and earlier (no key),
  File › Import from Browser… (import steps only) and Ray › Show Welcome Again (⌥, also ⌥⌘,). Test builds show it
  only with `RAY_ONBOARDING=1` (check `onboarding`). `ProfileColor.visible(on:)` keeps accent marks at 3:1 against
  their background (a black profile colour on a dark card).
- `DefaultBrowserAsk` (`Host/DefaultBrowserAsk.swift`): the note that asks to be the default browser (Chrome's infobar,
  rarely), bottom right, 3 s after the launch's first normal window: "Ray isn't your default browser" with Never and
  Make Default (`GeneralSystem`, macOS's confirmation), a 10 s question. Never over the onboarding or in a private
  window; 14 days after the last ask (the onboarding's step counts), 3 asks at most; Never, or Ray being the default
  at a launch, ends it for good (Settings.json state `defaultBrowserAsks`, `defaultBrowserAskedAt`,
  `defaultBrowserNever`). Test builds never ask by themselves unless `RAY_DEFAULT_BROWSER_ASK=1`; test command
  `defaultask run|reset|days <n>` (run applies the rules now and answers why); state log `defaultBrowserAsk`; check
  `default-browser-ask`.
- Page commands (`BrowserWindowController` `// MARK: Page commands`): Print, Save Page As and Task Manager run
  Chrome's own commands (`executeChromeCommand`, ids from chrome_command_ids.h); View Source opens a `view-source:`
  tab; History and Clear Browsing Data open (or switch to) Chrome's pages. Check `page-commands`.
- `ClosedTabs`: ⇧⌘T and History › Recently Closed (`ClosedTabsMenu.shared` is their menu target, which `BarActions`
  also accepts). Records ⌘W / row Close / Clear Today, tags normal tabs with `ac_tab_restore_tag` so Chrome's tab
  restore keeps their history (`ac_tab_restore_take` + `coreWindow.restoreTab` put them back in their sidebar place);
  private windows keep their own in-memory list. Check `reopen-closed-tab`. `UndoCloseTab` (`// MARK: Undo close
  tab`) is always Edit › Undo's and Redo's target: outside text ⌘Z takes the newest of the window's last sidebar edit
  (below), a Clear Today batch and, with Settings › Reopen closed tabs with ⌘Z on, any closed tab (`ClosedTab.closedAt`,
  `nextUndo(reopeningClosedTabs:)`), reopening through `ClosedTabsMenu`; ⇧⌘Z redoes edits. In Ray's text fields or an
  editable page element (the page view's `textInputType`, as Ardia reads it), or with nothing of Ray's to undo, it
  sends `undo:`/`redo:` on down the responder chain. The items' titles name the step ("Undo Pin Tab", "Undo Clear
  Today", "Redo Move Tab"). Check `settings-undo-reopens`.
- `SidebarUndo` (`Host/SidebarUndo.swift`, `BrowserWindowController` `// MARK: Sidebar undo`; Arc's ⌘Z, the timeline
  after Circa's `SidebarUndoRouter`): each organisation edit (pin/unpin, favorites, moves and drags, Move to ▸ (a Space too), new,
  nested and deleted folders, tab and folder names, icons, colours) runs in `sidebarUndo.edit(name, state:)`, which
  keeps a `SidebarSnapshot` (every Space's pinned and Today and each profile's favorites, by key: each row's place, kind,
  parent, pinned URL, name, icon, colour; never the page) before and
  after; nested calls fold into the outermost, an edit that changes nothing records nothing, a new edit clears redo.
  Names: `undoName(_:_:)`. Undo restores the before shape (`SidebarSnapshot.restore`): rows the edit made go unless
  live, rows opened since stay in place, a pinned row, favorite or folder gone since comes back unloaded with its id
  (`SidebarEntry.init(…id:)`), a closed Today tab doesn't (Recently Closed has it), a Today folder leaving Today is
  released from its Chrome group; a list whose Space was deleted since is left as it is. Per window, in memory, 100 deep. Closing, Clear Today and duplicates aren't edits.
  Test command `sidebarundo clear`; state log `sidebarUndo` (`undo`, `redo`, `steps`) and `undo` (`title`,
  `enabled`, `redoTitle`, `redoEnabled`); checks `sidebar-undo`, `spaces` (Move to › a Space).
- Closing and Back (`BrowserWindowController` `// MARK: Closing`, `// MARK: Back and forward`): the tab shown after
  the active one closes is the one used before it (Arc's, Ardia's PR #416): `successor(closing:)` takes Back's opener
  first, else the most recently used awake tab, never a tab closing with it (`closingTogether`), one opened behind and
  never shown (`SidebarEntry.unseen`, which `lastUsed` ranks last for the command bar) only if nothing else is open, the
  nearest for ties. `closeByUser` selects it **before** `tab.close()`: Chrome activates its own pick (opener or next
  in its strip) and reports it before `didRemove`. A tab its page or an extension closes keeps Chrome's pick.
  `SidebarEntry.openerID` (never saved) is the tab whose page opened it; Back on such a Today tab with no history of
  its own closes it and shows the opener (Ardia's "Close Tab and Go Back", the Back buttons' tooltip, `backCloses`);
  typing an address into it drops the opener. ⌘-click or a middle click on Back or Forward
  (`HistoryButton.onNewTab`) opens that page in a new tab behind. Clear Today (⇧⌘K) keeps the active tab and tabs
  playing sound; its tabs share a `ClosedTab.batch`, which ⇧⌘T (and ⌘Z) bring back at once. Arc's keys: ⌥⌘↓/↑
  (hidden aliases of Show Next/Previous Tab), ⌥⌘V Paste URL as New Tab, ⇧⌥⌘C Copy URL as Markdown. State log
  `back` (`enabled`, `tooltip`, `lastPress`); test commands `navhistory press back|forward toolbar|sidebar
  command|middle`, `key up|down|v`. Checks `close-shows-last-used`, `back-closes-link-tab`,
  `clear-today-keeps-current`, `arc-keys`.
- Page full screen (`BrowserWindowController` `// MARK: Page full screen`): the engine's
  `window:tab:didChangeFullscreen:` (a video's button, YouTube's F). While that tab shows, the page fills the window
  (`pageFillsWindow`: no sidebar, address bar, resize strip or peek), and the window goes full screen if it wasn't
  (`fullScreenForPage`, out again when the page leaves). Escape (`preHandleKeyEvent`), a tab switch or leaving the
  window's full screen end it. Test instances never take the window full screen. State log `pageFullscreen`; check
  `page-fullscreen`.
- Sidebar list (`SidebarView` `// MARK: Active tab in view`): a change of active tab scrolls its row into view when
  it's out of it (Arc's; 0.22 s, none with Reduce Motion), and a double click on the list's empty space opens a new
  tab (Arc's). Test command `sidebarlist scroll <y>|doubleclick`; state log `sidebar.activeInView`,
  `sidebar.emptyDoubleClicks`; check `sidebar-follows-active`.
- `PopupWindow` (`Host/PopupWindow.swift`, `BrowserWindowController` `// MARK: Pop-up windows`): a page's sized
  pop-up (the engine's `popup` disposition with an opener: OAuth sign-ins) gets a small window of its own at the size
  and place it asked for (`popupFeatures`, kept on the opener's screen), never a tab. Owner's pick B of
  `docs/mocks/popup-window.html` (2026-11-23): Ray's sidebar colour, one 38 pt row with Ray's `WindowLights`, the
  engine's address centred (`PopupAddressView`: a lock for https, Ray's marks otherwise, host medium, path grey) and
  Open as Tab (`adoptFromPopup`: a Today tab right after the opener, shown), the page a card 6 pt in with 9 pt
  corners. Its own `RayCoreWindow` adopts the tab on the next run-loop turn (Ardia's `ArdiaPopupWindow`); a page that
  closes itself takes the window; ⌘W (the page's key or the menu's, `PopupWindow.key`) closes it; tabs it opens go to
  Ray's window (`popupAdoptions` binds them), pop-ups it opens get windows. It's a child window of the window that
  opened it (`.fullScreenAuxiliary`): above it and on its Space, so a full-screen Ray keeps it there instead of macOS
  sending it to the desktop's Space (state log `child`, `fullScreenAuxiliary`). Test command `popup opentab|close|snap
  <path>`; state log `popupWindows`; check `popup-window`.
- `LittleRay` (`Host/LittleRay.swift`): Arc's Little Arc as a quick look at a link from another app, not a mini browser
  (owner 2026-11-24: no ⌥⌘N, back/forward, address field, command bar or site controls). Owner's picks A, 1, 2 of
  `docs/mocks/little-ray.html`: `PopupWindow`'s look (one 38 pt row in the sidebar colour, `WindowLights`, the engine's
  address centred in `PopupAddressView`, Copy Link, `OpenInRayButton` "Open in Ray ⌘O" with the menu item's live key;
  the page a card 6 pt in), 900×640 then the last size you gave one (Settings.json state `littleRaySize`), at most
  80 % of the screen (Ardia's `FitSide`), centred on the pointer's screen, 24 pt cascade. Its own `RayCoreWindow` opens
  the tab on the normal profile (never private) and is never shown: the page sits in `LittleRayPanel`, a
  non-activating `NSPanel` (`.moveToActiveSpace`, `.fullScreenAuxiliary`; `noteShown(byHost:)` tells Chrome it shows),
  so it opens on the Space you're on, over another app's full screen too, as Arc's does. `LinksFromApps.receive` sends links (not files, not the launch's
  queued ones) there while `littleRayLinks` (Settings › General › Links, on) is on. File › Open in Ray (⌘O,
  `openLittleRayInRay`, enabled only while one is key) moves the live page through `adoptFromPopup` to the top of
  Today; ⌘W, Escape the page didn't use (`handleKeyEvent`) or the close light (`windowShouldClose`) put it in
  Recently Closed (`ac_tab_restore_tag`, so ⇧⌘T brings back its history); ⇧⌘C while key is its Copy Link (a tick on
  the button). Tabs its page opens go to Ray's window, pop-ups get `PopupWindow`s. `LinkActivationOrder` (same file,
  Ardia's): macOS activating Ray for the link raises all its windows, so Ray's other windows go back under the other
  app's window that was above each (noted at `willBecomeActive`; hidden until then when the link came first), and only
  the Little Ray comes forward; state log `linkActivationRestores` (hidden instances never activate: checked by hand). Test command `littleray open
  <url>|openinray|close|closelight|escape|copy|snap <path>|size <w> <h>|reset`; state log `littleRays`,
  `littleRaySteps`; check `little-ray` (`open-from-other-apps` and `warn-before-quitting` turn the setting off).
- Sidebar drops (`SidebarView` `// MARK: Drops from elsewhere`, `BrowserWindowController` `// MARK: Sidebar drops`):
  a link dragged from a page, a file from Finder or text from anywhere opens as a tab where it lands, with the gap a
  dragged tab opens (a placeholder `SidebarDrag`); links only http(s) (`AddressInput.link(fromOtherApp:)`), files only
  `document(fromOtherApp:)`, text through `url(for:)` but only to an http(s) page or a search, 20 items at most. ⌥-drag
  on a row leaves it and drops a copy with its history (`sidebar(_:duplicate:to:)`, Arc's). Test commands
  `sidebarlist drop <x> <y> link|text|file <value>`, `release x y opt`; state log `lastDrop`; check `sidebar-drops`.
  Drag to peek (`// MARK: Drag to peek`, `SidebarView` `// MARK: Drop edge`): Ray gets no pointer moves during a drag,
  so with the sidebar hidden `SidebarDropEdge` (the window's left 8 pt, a drop target, only while hidden and not
  peeking) brings the sidebar out when such a drag reaches it; the peek stays while the drag is over the sidebar
  (`hasExternalDrag`) and the pointer decides after. Test commands `sidebarlist dragedge`, `sidebarlist dragto <x>
  <y>` (the view AppKit's `_hitTest:dragTypes:` gives a drag there, test builds only); state log `dragPeek`; check
  `drag-to-peek`.
- History (`main.swift` `// MARK: History`): `--keep-old-history` (Helium's switch, Ardia passes it): without it
  Chromium refuses visits older than 90 days at import (`IsExpiredVisitTime`) and deletes old ones 30 s after the
  history database opens, so imported Arc history lost everything past three months. Test builds drop it with
  `RAY_HISTORY_EXPIRES=1`; test command `importcheck oldvisit <url> <days>`; check `keep-old-history`.
- `Bookmarks` (`Host/Bookmarks.swift`): Chrome's bookmark model, the normal profile's (private windows show the same):
  `Bookmarks.shared` reads the tree (`ac_bookmarks_tree`, roots "bar" and "other"), changes it with ops
  (`ac_bookmarks_apply`; add, update, move, remove; ids are lowercase UUIDs Ray makes) and reloads on
  `bookmarks.changed` (`ac_bookmarks_watch`), posting `Bookmarks.didChange`. Only http(s), chrome and about bookmarks
  open or pin (`Bookmark.opens`; a bookmarklet stays greyed). `BookmarksMenu`: the menu bar's Bookmarks menu (its four
  commands are AppController's, so Shortcuts and the bar list them: Bookmark This Tab…, Bookmark All Tabs…, Show
  Bookmarks ⌥⌘B, Bookmark Manager = chrome://bookmarks), then the bar's bookmarks and Other Bookmarks, folders as
  submenus ending in Open All / Add to Pinned, rebuilt only after a change. `BookmarksPanel.swift`: the owner's pick
  (`docs/mocks/bookmarks.html` B), the Library sheet's Bookmarks tab (above): search (it has the keys; ↑ ↓ Return, → ← open and close folders, Escape clears
  then closes, so the spec leaves Escape out of `closesOn`), rows with Ray's folder icon, a click opens a new Today tab
  and closes it, ⌘-click behind; row menus (Open in New Tab, Copy Link, Add to Pinned, Rename… in the row, Delete with an Undo
  note; folders Open All, which asks past 15, and Add to Pinned). `BrowserWindowController` `// MARK: Bookmarks`:
  the panel, `bookmarkTab` (a page already bookmarked is revealed, else added to the bar with its name field open),
  `bookmarkAllTabs`, `openBookmark(s)`, `pinBookmark` (skips pages already pinned or favorites, not open Today tabs).
  The command bar's `.bookmark` rows ("Bookmark" on the right; a bookmark's frecency lift is an open tab's).
  Test command `bookmarks state|open|toggle|search|key|click|menu|press|rename|renameto|add|remove|folder|addtab|
  alltabs|tree|menubar|menubarpress|openall`; state log `bookmarks`; check `bookmarks` (and `surfaces-snap` photographs
  the panel). Leftovers: MISSING Known limitations 48.
- Address display: `AddressInput.addressParts(for:)` (lead / host / trail, fragment kept, percent-encoded),
  `unwrapped`/`innerURL(of:)` for `view-source:`, `blob:`, `filesystem:` (one level, like Chrome; the security icon
  judges the inner URL); hosts shown as punycode until Ray has an IDN spoof checker (Ardia's `idn.ts`). Check
  `address-fragment`.
- `LoadSweep` + `LoadingWash` (PageToolbar): the address field's loading glow, Dia's measured shape, one sweep per
  main-frame navigation the user started or the page committed (Chrome's frame-level loading/progress would
  restart it); check `load-sweep-once`. A tab the engine hands over already loading (a new tab on an address, a
  pinned or sleeping tab's first visit) never reports its load starting: `catchUp` starts it at its first progress
  or commit (check `new-tab-sweep`). The engine reports a URL change only when a navigation finishes, so
  `showPendingAddress` (after the sweep update) shows a starting navigation's address, as Chrome's omnibox does
  (checks `pending-address`, `pending-security`).
- Tab-modal dialogs (print preview…) are centred on the page with rounded corners: `engine-ray/fixups/0004`
  (raycore's `DialogPositionInHostView`, and `chromium-web-dialog-rounded-corners.patch`).
- `ProfileDefaults` (`Host/ProfileDefaults.swift`, main.swift's `// MARK: Profile defaults`): Chrome's defaults the
  engine (Helium's `inox-patchset/modify-default-prefs.patch`) changed and RayCore can't set (it sets booleans only).
  Third-party cookies: Chrome allows them outside private windows (`profile.cookie_controls_mode` 0), Helium blocks
  them, which broke Teams' app tabs (cross-site iframes). Before the engine starts, Ray adds 0 to
  `Default/Preferences` when the user has no value (only those bytes: a JSONSerialization round trip rewrites doubles
  as integers), never makes a missing file (`ProfileImpl::IsNewProfile`), so a new data dir gets it at its second
  launch. The engine's own default is `engine-ray/fixups/0011` (`chromium-third-party-cookies-allowed.patch`).
  Unit tests `tests/ProfileDefaultsTests.swift`; check `third-party-cookies` (relaunched, a cross-site frame on the
  HTTPS fixture keeps its cookie).
- `Spring`: a CADisplayLink spring. `dockSpring` (⌘S) and `peekSpring` drive `layout()` every frame.
  `Spring.response` / `dampingRatio` (0.26 s, 0.86) are the sidebar's spring that notes, panels, prompts, the find
  bar and the command bar share; `Spring.caAnimation(keyPath:from:to:)` is it as a `CASpringAnimation` for a layer.
  ⌘S on a peeking sidebar docks it in place (owner 2026-11-12; `dockingFromPeek` in `// MARK: Sidebar
  visibility`): it stays in `floating`, whose card flattens (`FloatingSidebarFrame.flatten`: inset, corners, edge and
  shadow go with the dock spring) while the page makes room, and moves into the root when the spring settles; beside
  the page's address bar the sidebar's own goes at once and the rows slide up (`animateNextChange`). State log
  `sidebar.dockFromPeek` (`docking`, `frames`, `leftmost`); check `peek-dock`.
  A hidden sidebar peeks only at the window's edge (its first 5 pt, or up to 24 pt past it on the same screen
  while Ray is active; Arc's and Ardia's, check `peek-zones`), and stays out to 24 pt past its own edge.
- `Branding/alternates/<name>.icon`: Icon Composer documents (icon.json + Assets: Background, Glyph, a white
  TintedGlyph for macOS 26's Clear and Tinted looks, Decor on themed ones; light tiles take macOS's dark fill in
  Dark; no masks or filters, the glow is the glyph group's layer-colour shadow; not yet opened in Icon Composer by the owner): the Neon CRT mark (owner's pick for the new
  logo, `docs/mocks/logo-scanline.html`) in each app icon style, theme and colour (`crt` the default, `classic` the
  old sun; themed ones are original moods, never a game's or brand's name or art), made by `tools/alternate-icons.py`
  (which also fills `docs/mocks/app-icons.html`). `Branding/Ray.icon` is a copy of `crt.icon` (re-copy it if `crt`
  changes). `scripts/build-app.sh` exports each alternate once per change with Icon Composer's `ictool` (412 px PNG,
  the artwork alone, `build/alternates`) into `Contents/Resources/AppIcons/<name>.png`, and builds the Dock tile
  plug-in once per change of `DockTile/` (`build/docktile`), into `Contents/PlugIns/RayDockTile.docktileplugin`
  signed with the app's identity before the app, named by the app's `NSDockTilePlugIn` key.
- `AppIconSet` (`Host/AppIcon.swift`, with `Host/AppIconCanvas.swift` and `DockTile/DockTilePlugIn.swift`): the
  `appIcon` setting (an icon's name, `colour` for the colour nearest the theme colour, `default` = `crt`; Settings ›
  Appearance › App icon, owner's layout B of `docs/mocks/app-icons.html`: `AppIconControl`, a `.custom` wide control of
  `PictureChoiceControl`'s `PictureCard`s, 16 styles and themes then Colour, four to a row, and, only while Colour
  is chosen, an "Icon colour" line of swatches: Match theme colour then each profile colour). `AppIconSet.start()` (engine
  start, `AppLook`'s neighbour in `engineDidStart`) applies it at every launch and on each change: `crt` is the bundle's
  own icon (`applicationIconImage = nil`, so macOS 26's Dark and Tinted looks work), another is its PNG drawn on
  macOS's icon grid (`AppIconCanvas.dockImage`: 824 of 1024 with a soft shadow, compiled into the app and the
  plug-in). It also writes the resolved icon's name to the app's own preference `appIcon` (CFPreferences, the bundle
  id's domain) and posts the distributed notice `<bundle id>.appIconChanged` (`userInfo["icon"]`) once per change;
  the plug-in reads the preference when the Dock asks for the tile while Ray isn't running and redraws on the notice
  (named after the bundle id: a test build never reaches the real plug-in; it never writes anything). The signed bundle is
  never written, so Finder and Launchpad keep the default (MISSING 79). `colour` follows `ProfileColor.didChange`.
  Test command `appicon state|press <value>|colour <name|match>` (open `settings open appearance` first); state log
  `looks.appIcon` (`chosen`, `resolved`, `applied` "bundle" or a name, `posts`, `prefs`, `files`, `plugIn`,
  `plugInKey`); check `app-icon`.
- `Branding/Ray.icon` (Icon Composer; `actool` builds Assets.car + Ray.icns) and `tools/rebrand-pak.py` (renames
  "Ardia" to "Ray" and swaps Ardia's logos in the engine's .pak files at build time) and
  `tools/trim-settings-pak.py` (takes Profiles, Appearance and behavior and Search engine out of the engine's chrome://settings page in
  `resources.pak`, also at build time; Ray's own Settings window has the first two, and `AddressInput.nativeSettingsPane`
  sends those addresses there; `/search` and `/searchEngines` open Settings › Search).
- `Resources/page_script.js`: runs in every frame; iframes return on its first line. Only `hello` today.
- `tests/`: `checks.mjs` (DevTools + `[ray-state]` log checks on a hidden instance), `AddressInputTests.swift`,
  `affected.mjs` (which checks each file or `// MARK:` section can affect) and `changed.mjs` (diff → checks).
- `Host/TestCommands.swift`: with `RAY_TEST_COMMANDS=1`, stdin lines drive the real UI (`menu <action>`,
  `type <text>`, `enter`, `escape`) through the same code paths as the keyboard. DevTools can't reach native UI, so
  checks for the sidebar and address field go through this. Settings: `setting <id> <value>` (any catalog id, parsed
  by its type; same call as the window's controls), `settings open [pane]|close|return|link|press <id> [n]|snap <path>|catalog`
  (the window's controls are named by setting id in `settingsWindow.controls`), `settings search <text>`,
  `settings choose <n>`, `settings key up|down|enter|escape` (the sidebar's search), `settings asapp on|off` (list
  panes and rows as Ray.app does: unbuilt rows and empty panes hidden), `searchpane state|default <id>|add|edit <kw>|
  remove <kw>|fill <json>|save|cancel` (Settings › Search's own controls), `tab` / `backspace` (in the field, as the
  keys), `zoom in|out|reset`, and
  `key tab ctrl keywin` / `key ctrlup` for ⌃Tab walks, `key z cmd keywin` for ⌘Z. The command bar's state has its `scope` and each search
  row's `url`. `onscreen on|show|off` puts the hidden window on the shown Space
  (accessory policy, nearly transparent, click-through, not activated) for checks of what pages draw; `show` makes it
  opaque for screenshots: the check `surfaces-snap` (only with `SNAP_DIR`) photographs every note, panel and question
  into that folder with `screencapture -l` of the state log's `windowNumber`. The state log
  has `settings`, `settingsWindow` (pane, panes listed, rows per pane by id, search results, `flashing` /
  `lastFlash` / `flashVisible`, the selected row's colours and contrast, live pictures, `hiddenRows` (none expected)),
  `menuKeys`, `recentOrder`, `tabSwitcher`, `looks` (app and window appearance, scroller style), `undo` (Edit › Undo's
  target, what ⌘Z would do, the focus), `hapticTicks`, `sidebarFrames.toggleShown` / `fadedIcons`, each tab's `zoom`
  and `pages.switches`
  (per display frame of each tab switch: `o` old page, `n` new page drawn, `b` both, `-` blank; check
  `switch-no-blank`).
- `engine/`: Ray's engine source (Phase B), generated: `tools/engine/sync-engine.sh` renames Ardia's `engine/`
  (`rename-ardia.py`: ArdiaCore→RayCore, bundle id, "Ray Safe Storage", links) and applies `engine-ray/` (dropped
  patches, removed files, fixups). Never edit `engine/` by hand. Its public API is
  `engine/raycore/src/ray/core/public/RayCore.h`. Built in `~/chromium-build` (steps 1, 3, 4, 2, 5 of
  `engine/patches/build/`, under `scripts/locked chromium`; never clean that build cache).
- `engine.lock`: `source=local` builds against `~/chromium-build/…/out/Release_GN_arm64/Chromium Framework.framework`
  (`RAY_ENGINE_FRAMEWORK` overrides); `ardia_tag` is the Ardia source `engine/` was made from (v0.2.48,
  Chromium 158.0.8127.36 on Helium 0.22.1, since 0.10.0). `scripts/fetch-engine.sh` resolves it. The state log's `engine.chromium` is
  the version the engine reports (check `engine-version`). Memory Saver is on by default (Helium's; test command
  `memorysaver`, check `memory-saver-default`).
- `engine-ray/fixups/0005`: Ardia made every engine delegate method required (and calls them unconditionally); this
  fixup keeps the six Ray doesn't answer optional with their `respondsToSelector` checks (Cast dialog and routes,
  device chooser, extension side panel and shortcut, reserved key), so Chrome's own Cast dialog and WebUSB/Bluetooth
  pickers show. Implementing one in Swift switches Chrome's off for it.
- `engine-ray/fixups/0006`: `ac_preconnect` (`{"url"}` → `{"started"}`), Chrome's omnibox preconnect for the
  command bar's top row (`LoadingPredictor::PrepareForPageLoad`, `HintOrigin::OMNIBOX`), gated on network
  prediction as Chrome's is. The bar's side: Preconnect under `CommandBarView` above.
- `engine-ray/fixups/0010`: `ACTabDialogHost` is a `WebContentsObserver` and closes its tab-modal dialogs in
  `WebContentsDestroyed()`, while the tab is whole (a sign-in dialog closed from `~WebContentsImpl` read the freed
  NavigationController: a crash when an extension closed its tab). `0011`: third-party cookies allowed by default
  (Chrome's `kIncognitoOnly` over Helium's block).
- `engine-ray/fixups/0008`: keeps `RayCoreTab.canShareThisTabInsteadFor:` (Ardia dropped it in v0.2.48), which
  `ScreenShare` asks before offering Share This Tab. `0009` keeps `autoPictureInPictureIsChromes` (the state log's
  `pictureInPicture` `auto`; v0.2.48's event carries it only when a window closes).
- `chromium-devtools-control-token.patch` stays in the series (since 0.10.0): Ardia's `chromium-drag-always-ends.patch`
  is built on its hooks, which stay unset because `remove-files.txt` drops the control server, the only code that
  sets them (fixup 0002 takes it out of BUILD.gn and `ac_seams.mm`).
- `engine-ray/fixups/0007`: network prediction on by default (owner, 2026-11-04): one FIXUPS entry in
  `03-helium.py` puts `preloading_prefs.h`'s `kDefault` back to Chrome's standard over Helium's off, which
  `ac_preconnect` needs (the profile's `preloadPages` is the user's switch; Ardia keeps it off). A tree step 3 already ran on needs its `fixups` stage again (its record refuses a rerun).
- Engine bumps (v0.2.48's scripts): step 1 refuses while `src/out` exists (move it aside for the sync and back
  after; a hook may leave an empty `src/out`); googlesource rate-limits a 16-job sync (HTTP 429): rerun `gclient sync
  -j 4`; step 3 checks `~/chromium-build/helium` and `helium-macos` are at `helium-pins.ini`'s commits (check them
  out first); step 5 needs `JOBS` set under macOS's bash 3.2 (an empty array trips `set -u`). Chrome's settings page
  is Lit since 158 (`trim-settings-pak.py`'s Search section pattern). M158's engine answers an identical login added
  again as saved: Settings › Passwords' CSV import tells "already saved" from its list taken first.
- A fixup that only changes `engine/chromium` or `engine/raycore` on an already-prepared tree: run that layer's
  `apply.sh` under the chromium lock, not step 4 again, which stops at `chromium-main-frame-throttle-after-show.patch`
  (the next patch edits the same header, so its already-applied test fails).
- `SafeStorage` (`Host/SafeStorage.swift`): before the engine starts, moves a Ray 0.1 data dir from the mock
  keychain's key to "Ray Safe Storage" in the login keychain (once; marker `Chromium/Ray Safe Storage`, originals a
  week in `Safe Storage Migration/backup`), and decides `--use-mock-keychain`: only test builds and a launch whose
  move couldn't start keep it. State log `safeStorage`; test builds use the engine's file keychain with
  `RAY_KEYCHAIN=file` (check `safe-storage-migration`), never the login keychain.
- `sparkle.lock`: the pinned Sparkle 2 release (version, URL, sha256); `scripts/fetch-sparkle.sh` downloads, checks
  and unpacks it into `build/sparkle/<version>` (tarball cached in `~/Library/Caches/Ray/sparkle`). Never committed.
  `VERSION` (`version=`, `build=`) is the one place the app's version comes from; `Branding/sparkle-public-key.txt`
  is the EdDSA public key `build-app.sh` writes into `SUPublicEDKey`.
- `Host/Updater.swift`: Ray › Check for Updates… (`SPUStandardUpdaterController`). It starts only in the real app and
  only with a real `SUPublicEDKey`; the test app never creates it (state log `updater`, check `updater-config`).
- `scripts/release.sh <version> [--notes file] [--deltas n]`: builds, zips, signs and writes the appcast under
  `build/release/` with Sparkle delta updates from the last `n` (3) published releases (`# MARK: Deltas`: their zips
  from GitHub through `gh`, signed by the same team, cached in `~/Library/Caches/Ray/releases`; each delta applied and
  checked to rebuild this app's exact code hash), then the DMG (`scripts/make-dmg.sh`) and the Homebrew cask pointing at it (`ray.rb`, from `scripts/ray-cask.rb`).
- `scripts/make-dmg.sh <Ray.app> <out.dmg>`: the first-install DMG. Built-in tools only: `hdiutil` (HFS+, LZFSE),
  `tools/dmg-window.swift` (the background, drawn at 1x and 2x, joined by `tiffutil`; and the `.DS_Store`, written
  directly: window size, icon view, icon spots, the background's alias record, which it resolves before writing),
  Ray's .icns as the volume icon. Signed with the app's own certificate (its leaf by SHA-1), then mounted hidden
  (`-nobrowse`, a private mount point) to verify the app (`codesign --verify --deep --strict`), the Team IDs and the
  window's files. The window is "Ocean", minimal (sunrise over the sea, the icon's glyph as the sun, its shimmer, a thin
  arrow from Ray to Applications, a sandy shore); its design lives in that file. Finder draws icon names in black over any
  background picture, dark mode included (checked on macOS 27), so the names must sit on something light (the
  sand). Its window bounds include the 32 pt title bar, and its status and path bars (when shown) cover the bottom 50 pt. Never mark Ray.app's extension hidden:
  that writes Finder info on the bundle, which `codesign --strict` rejects (Finder hides ".app" by default anyway).
  Look at a change in real Finder: `open` a test image, `screencapture -l`.
- `third_party/ardia/`: read-only reference clone of Ardia at `ardia_tag` (gitignored). Read it for behaviour; don't
  build from it.
- `third_party/crest/`: read-only reference clone of Crest (gitignored), another native-Mac Chromium browser.
- Upstream watch: `docs/ARDIA-WATCH.md` (Ardia's releases reviewed, newest first, "Last reviewed" line, a "Ray
  should" list) and `docs/CHROMIUM-WATCH.md` (Chrome stable and Helium releases vs `engine.lock`'s Chromium, security
  fixes first). Two daily scheduled tasks in the owner's Claude app (`ardia-watch-daily` 10:00,
  `chromium-watch-daily` 10:15) append to them and commit only that file; they never touch engine files or builds.
- `third_party/circa/`, `third_party/open-arc/`, `third_party/phi/`: read-only reference clones (gitignored, shallow;
  `git -C third_party/<dir> pull` to refresh), other Arc replacements on Chromium. Their code may be copied with its
  copyright line in the file header and `NOTICE`; UI stays AppKit + Core Animation whatever theirs is.
  - Circa (github.com/okafrancois/circa, MIT): AppKit on CEF, the closest UI stack; Spaces, Peek, Little Circa,
    Boosts, a blocker, Air Traffic Control, Arc import with the archive.
  - Open Arc (github.com/St0neWan9/open-arc-browser, BSD-3): Swift with its own Chromium patches; the most of Arc's
    features (Archive, Split View of 2–4, Air Traffic Control, Easel, Library, Profiles).
  - Phi (github.com/phibrowser/phibrowser-mac, Apache-2.0): AppKit on a real Chromium framework; polish, Profiles,
    URL rules.

## Build and run
- `scripts/build-app.sh` → `build/Ray.app` (the user's app) and `build/RayTests.app` (same code compiled with
  `-D RAY_TEST_HOOKS`, bundle id `….tests`). Test hooks, `RAY_*` overrides, URL logs and the DevTools port exist
  only in the test app; checks and `run-hidden.sh` use it, `relaunch.sh` opens the real one.
- Quit the user's Ray before building: macOS App Management blocks rewriting a running bundle (EPERM, a half-built
  app, a broken icon). `osascript -e 'tell application id "<CFBundleIdentifier of build/Ray.app>" to quit'`.
- While the user is trying a build, don't quit their Ray to test the next change: build and test in a temporary
  worktree (`git worktree add --detach .claude/worktrees/<name> HEAD`, `git diff | git -C <wt> apply`), commit in
  the main checkout, and relaunch only when they're ready.
- `scripts/run-hidden.sh <throwaway data dir> [port] [url]` launches hidden and prints DevTools' page list.
- `scripts/test.sh [check …]`: unit tests (address parsing, the keychain move, the importer's XCTest suite against
  `Importer/fixtures`), then `tests/checks.mjs` (hidden instance, own data dir, local fixture pages). Add a check for
  every behaviour you add or fix.
- The engine delegate's methods are required (since 0.10.0), except fixup 0005's six; a missing one fails the build.
  Tab and window delegate methods are `@optional`: a Swift name that's slightly off compiles with only a "nearly
  matches" warning and is never called. Treat those warnings as errors. Ray leaves `tab:shareFromContextMenu:` out
  for now, so the page menu has no Share… items.

## Shipping to friends
Ray updates itself with Sparkle 2: the feed is `https://github.com/shanuflash/ray/releases/latest/download/appcast.xml`
(each release carries its own `appcast.xml` next to `Ray-<version>.zip`, and GitHub's `latest` redirect serves the
newest release's). No Developer ID and no notarization (the owner decided on 2026-11-03 not to pay for the Apple
Developer Program): the app is signed with the owner's free Apple Development certificate (below), and trust for
updates comes from Sparkle's EdDSA signature: the archive must verify against the `SUPublicEDKey` baked into the
*installed* Ray (Sparkle's `SUUpdateValidator`; the code signature isn't what's trusted, it only has to be valid
and not removed). First installs come from a DMG or the owner's Homebrew tap; homebrew/cask itself is out, since it
takes no app that fails Gatekeeper (docs.brew.sh/Acceptable-Casks).
- **One-time key setup:** run `build/sparkle/<version>/bin/generate_keys` (after any build). The private key goes into
  your login keychain (item "Private key for signing Sparkle updates"); it prints the public key, which you put in
  `Branding/sparkle-public-key.txt`. The private key never leaves the keychain: not in the repo, not in logs, not in
  CI; back it up only with `generate_keys -x` into a password manager, never a commit. If it's lost, installed copies
  can't be updated and friends must reinstall by hand. Until the real public key is in, builds warn and the updater
  stays off.
- **Cut a release:** commit everything, then `scripts/release.sh 0.2.0 --notes notes.md`. It bumps `VERSION`, builds
  `build/Ray.app`, zips it with `ditto` (a zip serves both first installs and Sparkle), signs it from the keychain,
  writes and checks `build/release/0.2.0/appcast.xml`, then makes and checks `Ray-0.2.0.dmg` and writes `ray.rb`
  (the cask with its version and sha256), and prints the `git commit` (VERSION), `gh release create …` (zip,
  appcast, DMG and the `.delta` files: an update that leaves the engine alone is a few hundred KB, not 146 MB) and, after the release is up, the tap's copy, commit and push. It publishes nothing; run those yourself after
  trying the DMG (open it once: the window's layout and background are only visible in Finder).
- **Homebrew tap:** `shanuflash/homebrew-tap` (its own GitHub repo, the owner's; the cask at `Casks/ray.rb`, copied
  from `build/release/<version>/ray.rb` each release). Friends run `brew install shanuflash/tap/ray`: Homebrew taps
  it by itself and trusts it because the name is in full (Homebrew 7; `brew tap` alone doesn't trust). Never tell
  anyone `brew install --cask ray`: homebrew/cask's `ray` is Spatie's debugger. Push the cask only after its GitHub
  release exists, or installs fetch a 404. The source is `scripts/ray-cask.rb` in this repo.
  The cask has `auto_updates true` (Sparkle updates Ray; `brew upgrade` leaves it), arm64 and Sonoma, a `zap` for
  the data dir, caches and prefs, and the Open Anyway caveat. Lint a change in a throwaway local tap: `brew tap-new
  --no-git <you>/check`, copy the cask in, `brew trust --tap`, `brew style` and `brew audit --cask --strict`, then
  `brew untap` and `brew untrust --tap`.
- **First install is not notarized:** friends open the DMG and drag Ray to Applications (not run from the DMG or
  Downloads: macOS runs those translocated, read-only, and Sparkle can't replace them), or use the tap; then
  right-click › Open (macOS 14), or on macOS 15+ try to open it once and use System Settings › Privacy & Security ›
  Open Anyway. The DMG's window and the cask's caveat say so. Updates after that install without the prompt.
- From the Phase B engine on, cookies and passwords are under "Ray Safe Storage" in the login keychain.
- **Signing identity:** builds are signed with the owner's **Apple Development** certificate ("Apple Development:
  shanuflash@gmail.com (945WS636RB)", free Personal Team, Team ID `96AWMN4CQ6`, created in Xcode › Settings › Apple
  Accounts › Manage Certificates on 2026-10-29, expires 2027-10-29: renew it there). Its chain needs Apple's "WWDR CA
  G3" intermediate in the login keychain (without it codesign signs with no Team ID and fails `errSecInternalComponent`).
  The Team ID matters: the "Ray Safe Storage" item's partition list names an app by `teamid:`, or, with none, by each
  build's cdhash, which meant a password prompt on every build and update. The designated requirement (`anchor apple
  generic and certificate leaf[subject.CN] = "Apple Development: …"`) also survives a renewal, and keeps privacy
  permissions. `build-app.sh` (`# MARK: Signing`) picks the first valid Apple Development identity, else "Ray Code
  Signing" (the old self-signed certificate, no Team ID: permissions kept, keychain asks per build), else ad-hoc;
  `RAY_SIGN_IDENTITY` overrides. `release.sh` refuses an app with no Team ID; `updater-config` checks it. Sparkle
  accepts identity changes because the EdDSA key is unchanged; each change costs installs one more keychain prompt
  and permission prompts. Never export a signing key into the repo; back keys up only into a password manager.

## Testing
- Per change: `scripts/build-app.sh && scripts/test.sh --changed`. It runs the unit tests, then only the checks the
  working tree's diff (plus untracked files) can affect, printing the reason per file. `--changed <base>` diffs
  against another commit. The whole suite (`scripts/test.sh`) runs only before a push, never per change: the user
  asked for this and gets annoyed by repeated full runs. If `--changed` says "all" for a small edit, the map is too
  coarse: give the file or section its own entry instead of running everything. Running checks by name skips their
  setup: `needs` in `tests/affected.mjs` lists them (`--changed` adds them itself).
- Keep `tests/affected.mjs` honest: a new Host file, a new `// MARK:` section in a big file, or a new check gets its
  entry in the same change. Unmapped files run everything (safe, slow). A section runs from its MARK to the next
  MARK or top-level declaration. Changes inside a check in `checks.mjs` run that check; changes to shared helpers
  run everything.
- Tab switch and ⌘S cost (docs/PERFORMANCE.md "Tab switch and sidebar"): a switch re-shows the sidebar's rows, so
  symbol images come from `RowSymbols` (one `NSImage` per symbol; `NSImageView.setImage` sets only a different one;
  state log `sidebar.iconSets`). While the dock spring, the width spring or a drag of the sidebar's edge moves the
  page card, `PageContainerView.defersHiddenPages` leaves hidden pages at their old size (Chrome resizes each page's
  views in step otherwise); they take the settled size in the layout after, or in `show` before Chrome is told
  (state log `pages.hiddenResizes`, `hiddenPagesFit`). `LoadingWash` draws its bitmap only for a sweep that shows
  (`washPictures`), and the page address field's label is as wide as its text when that fits and its host width is
  measured once per address, not per frame (CoreText was a quarter of a ⌘S frame); 4 pt past its own size, which
  left the medium host's last glyph short and cut it ("beam.shanu.d…"; test command `toolbarfit <url>`, state log
  `toolbar.field.clipped`, check `address-not-clipped`). Check `sidebar-motion-cheap`;
  profile with `PERF_SAMPLE=<dir> scripts/locked perflab -- node tests/perf.mjs …` (`sample` over the measured loops).
- Performance (PLAN.md: measured every release, never regressing silently): `tests/perf.mjs` (+ `tests/perf-rusage.py`:
  proc_pid_rusage CPU, wakeups, footprint per process; `ps -M` for the main thread) on hidden instances, scenarios
  `launch idle tabswitch commandbar sidebar drag resize iframes memory`, medians over `--runs`; timing instances run
  without `RAY_LOG_STATE` (only frame counts come from a logged instance). Always under the lock, in the background:
  `scripts/locked perflab --wait 3000 -- node tests/perf.mjs --app <RayTests.app> --label <name> --out <json>`. Numbers
  and how to compare builds: `docs/PERFORMANCE.md`.
- Animations: record what happened app-side (e.g. `navigationSteps` in the state log) instead of polling; a command
  round trip is slower than a 0.26 s spring.
- OS re-auth (Touch ID or the login password) in tests: `RAY_REAUTH=granted|denied` on a hidden instance makes
  main.swift pass `--ray-background` and `--ray-test=reauth=…` (compiled only into the test app), and the engine
  answers at once with no prompt. A test instance without it never makes a re-auth call (`settingsReauthAllowed`).
  Secrets for the panes' test commands come from `RAY_TEST_SECRETS` (JSON, by index), never a command line, which
  stderr echoes. `ownInstance(name, env)` in checks.mjs starts such an instance on its own data dir.
- With `sidebarShortcut` off, ⌘S is Save Page As: a check that presses it opens Chrome's save panel over the test
  window, which nothing closes and which swallows every later check's keys. Assert `menuKeys` instead.
- Multi-window checks: `state()` is whichever window logged last; poll `command("state")`, which logs the current one.
- Known environment noise. Spring checks skip while the display sleeps (`needsFrames`). Some checks only run when the
  hidden test window happens to land on the visible desktop: `switch-back-latency` then fails (on older commits
  too) and leaves state that breaks `private-window`, `arc-import` and `close-last-window` after it. A subset run
  can also fail from what earlier checks left behind: `pin-unload-restore` leaves its tab pinned, so `favorites` and
  `reopen-closed-tab` fail right after it (on main too); run those alone. `background-tab` needs `page-channel navigate` before it
  (`needs` adds them), and `link-preview` fails right after
  `reopen-closed-tab` (on main too). A Chrome log line can land inside a long `[ray-state]`
  line (pipe writes over 512 bytes aren't atomic) and the runner dies on `JSON.parse`; run the checks it didn't reach. Before blaming a change, run the same command on the
  previous commit (`git stash -u`, build, run, `git stash pop`) and compare.

## Gotchas (learnt the hard way)
- Memory (docs/PERFORMANCE.md "Idle and memory"): the host's footprint steps up about 21 MB once, after roughly 40-60
  tabs have been opened and closed (v0.7.0 too: the engine's allocator, not Ray's objects), then grows about 0.4 MB
  per 12-tab cycle. `perf.mjs`' memory "growth per cycle" (cycle 4 minus 1) lands on that step: read 10 cycles. Ray's
  Swift objects are in the engine's allocator, so `heap`/`leaks` see none of them (8,988 nodes, 0.7 MB): to count
  what Ray holds, put a count in the state log. Chrome keeps a 10,000-object zombie treadmill in the browser process.
- A page view hidden in Ray is hidden to Chrome: `BrowserCompositorMac` drops its compositor at once (the GPU
  clears its content, possibly before Ray's own commit lands) and makes a new one on show, so the page shows only
  its background colour until a new CALayerHost arrives. Never hide the page on screen before its replacement has
  drawn, and never move a page view out of the tree to reorder it (Chrome sees hide + show): use `sortSubviews`.
- A window that should open where the user is (Little Ray) can't be an ordinary `NSWindow`: macOS keeps it off another
  app's full-screen Space (`.canJoinAllSpaces` or not) and swipes to Ray's own full-screen Space or to the desktop to
  show it. A non-activating `NSPanel` with `.moveToActiveSpace` + `.fullScreenAuxiliary` shows on the Space in front;
  the engine's window can stay hidden and lend its tab's view (as extension popups do). Activation for a link from
  another app comes before the GetURL event and doesn't swipe by itself.
- A test window on another app's full-screen Space isn't on screen: Chrome draws nothing and display links don't
  tick. Checks of frames use `onscreen on` (only an accessory app's window can join that Space); `isOnActiveSpace`
  stays false for a window on all Spaces, so go by `occlusionState`.
- Setting observers run on the next turn of the run loop, not inside `set`: code that changes a setting and needs the
  result at once reads `RaySettings.shared[.key]` itself. An `observe` whose `SettingsObservation` isn't kept stops at
  once.
- The settings-page trim (`tools/trim-settings-pak.py`) edits minified code of one engine version, matched by exact
  patterns, and the build stops with a message naming the pattern when one moves. On an engine bump, run the build, and
  if it stops, re-read `shared.rollup.js` (the resource that holds `function createPageVisibility()`; decompress it
  from resources.pak) and fix the patterns, then run `settings-trimmed`. The bare `/` route's top-level page must be one
  that draws on `/` (Performance); Privacy draws nothing there.
- When the active tab closes, Chrome activates its own pick and reports it (`didActivate`) before `didRemove`: a
  successor Ray wants must be selected before `tab.close()` (`closeByUser`). Ray's old `activateNeighbor` never ran.
- A tab switch the engine reports (`window(_:didActivate:)`) is never sent back to it (`select(_:fromEngine:)`): two
  tabs opened in front at once (Open on two blocked pop-ups) leave a stale activation of each in flight, and echoing
  them flipped the two forever, each flip copying a page picture for ⌃Tab until the app ran out of memory.
- Chrome 158 grants a page's full screen only while its view has keyboard focus (`SuppressFullscreenFromUnfocusedView`):
  hidden test windows never do, so test builds turn that off (`main.swift`). Escape leaves a page's full screen from
  `AppController`'s key monitor too, whatever has focus (`exitPageFullscreen(on:)`).
- Shifted menu key equivalents must be uppercase ("C" for ⇧⌘C); real and synthetic ⇧-keys arrive uppercase.
- Chrome's window swallows reserved shortcuts (⌘W with no tab) before the menu sees them: `AppController` routes
  `Shortcuts.isReserved` keys to the main menu from an app-local keyDown monitor. A menu item that
  `validateMenuItem` disables never fires its shortcut either.
- Info.plist needs the privacy usage strings (camera, microphone, location, Bluetooth, audio capture): without them
  TCC kills Ray the moment a site asks.
- The launch's open event (a link or file that started Ray) is dispatched after `engineDidStart` (the engine's start
  runs on the main loop before AppKit's launch finishes), and AppKit's own handlers never reached
  `application(_:open:)` in Ray, even with the delegate set on willFinishLaunching: `LinksFromApps` installs Ray's
  handlers there and holds the first window until didFinishLaunching (13 ms on a link launch, none otherwise).
- The engine silently cancels insecure downloads (HTTPS page → HTTP file); Keep/Discard only shows for files Chrome
  holds as dangerous. Ardia 0.2.42's "insecure download waits for Keep" is its app UI over the same engine tree
  (`ac_downloads_command` `keep` already handles insecure ones), so on this engine nothing changes.
- NSPopover is Liquid Glass on macOS 26+, and on macOS 27 it blanks Chrome's content: the popover composites its
  material with what it hosts and an opaque view behind a render view occludes the renderer's remote layer, so an
  extension popup in one showed plain white though its page had drawn (Crest found the same). Never host a page in
  an NSPopover or over an opaque view of Ray's: extension popups are a borderless child window with nothing behind
  the page (its white base is the page's own `contentsBackgroundColor`). The user dislikes popovers for Ray's own UI
  too: build in-window panels (downloads, site controls) that close on an outside click, Escape and tab switches.
- Extension action icons can be empty (they load late, or only the background page sets one): fall back to the
  manifest icon from `ac_extensions_list`, as Chrome's toolbar does.
- `NSTextField` labels draw from the top of their frame: make the frame exactly one line tall
  (`intrinsicContentSize.height`) and centre that, or text rides 1–2 pt high.
- Chrome's content layer follows the page by CALayer autoresizing, which rounds each step: keep page frames on whole
  points or the page creeps a little on every ⌘S.
- Chrome that moves with the sidebar takes `dockSpring.value` in `layout()`; never switch it on
  `state.sidebarHidden`, which flips before the animation starts.
- Subview order in the window's root: pages < toolbar < sidebar / floating peek < panels and notes. New UI over the
  page goes below `floating`, so a peeking sidebar covers it.
- Security icon (`ConnectionLook`): nothing on dev hosts (localhost, 127/8, ::1, `*.localhost`, `*.test`), a grey
  open lock for plain http, red only for a certificate error on a real site. The user hated Dia's red lock on dev.
- Scripted edits: assert the old text matches exactly once before replacing; an empty-string replace once corrupted
  `checks.mjs`.
- A Node test helper on an inherited pipe fd (the Chrome stand-in's fds 3/4) must use `net.Socket({ fd })`: an `fs`
  stream on a pipe blocks a worker thread in read() and the process can then never exit, not even on SIGTERM.

## Security checklist (every change)
Web pages are hostile; Chromium sandboxes them, but Ray's chrome must not hand them anything back.
- **Identity comes from the engine, never the page.** Use the verified `origin` the engine passes with page messages
  and the tab's `committedOrigin`; ignore any URL or origin a page reports about itself.
- **Page channel:** `Resources/page_script.js` runs in every frame; iframes return on its first line unless a feature
  needs them. Treat every message as untrusted: check kind, types and sizes; never act on it across tabs.
- **URLs from anywhere** (address field, command bar, history, suggestions, drag and drop, `Sidebar.json`, popups,
  other apps) go through `AddressInput`. Never load `javascript:`. Load `data:`/`file:` only when the user typed it,
  or (`file:` only) opened that file with Ray from Finder; another app's links are http(s) only.
- **Address display:** the host leads and stands out (any path after it is grey and is what gets cut when long),
  long hosts elided from the start, `user:pass@` hidden, port shown, paths kept percent-encoded; never show
  page-controlled text where the address goes.
- **Prompts** (permissions, external apps, downloads, extension installs, password save): deny or close by default,
  show the full origin, ignore clicks for the first 0.5 s, never auto-accept, never show over another tab's page.
- **No string-built code:** JSON through `JSONSerialization` only (`EngineCalls`); never build JS for
  `evaluate`/`executeJavaScript` from untrusted text.
- **Test and debug hooks** (`TestCommands`, `[ray-state]` logs, DevTools port, `RAY_*` overrides) work only when
  their `RAY_*` variable is set, and are never reachable from a page or a normal launch.
- **Logs:** no URLs, titles, page messages, cookies or credentials in `NSLog` in normal runs.
- **Secrets:** never in `Sidebar.json`, logs or tests. Test builds run on the mock keychain (or the engine's file
  keychain); never let a test instance read or write the login keychain.
- **Monitors:** global event monitors watch pointer position only, never keys; none in test instances.
- **Engine:** on every Chromium bump (`engine.lock`'s `chromium`), note it against current Chrome stable.
- **Every security-relevant behaviour gets a check** in `tests/checks.mjs`.

## Key routing
- `preHandleKeyEvent` runs only Chrome's reserved set (`Shortcuts.isReserved`: by default ⌘T ⌘W ⌘N ⌘Q ⌘, ⇧⌘T ⇧⌘W
  ⇧⌘N ⇧⌘[ ⇧⌘] ⌃Tab) before the page. It is the reserved commands' keys as the menu has them now
  (`MenuShortcuts.isReserved`), so a key changed in Settings › Shortcuts moves with its command. Everything else reaches the page first; `handleKeyEvent` (page didn't use it) sends it to
  the main menu.

## Rules
- **Settings copy is Arc's, not Ardia's** (owner 2026-10-29): a row is its title; a grey line only to warn or clear up
  something unclear, a few words, never menu cross-references or "as in Arc". Longer wording goes in `about:`
  (search only), never on screen. Pane subtitles are search-only.
- **Docs stay current, in the same commit as the change** (the owner's rule for this repo): a new Host file, MARK
  section, engine fixup, setting, test hook or check gets its line in CLAUDE.md's Layout (and Testing/Gotchas when
  it teaches something); a feature that lands moves to `docs/MISSING.md`'s "Done" table with date and commit; a
  roadmap step or decision that changes is updated in PLAN.md; anything a user would notice updates README's "What
  works", "Coming" or "Privacy and security". Subagents do this for their own change; when merging, check it was done.
- Don't push until the user has tried the build and says so: commit locally, relaunch, wait. Commit only when the
  checks you ran pass (look for FAIL in the output first).
- Match Arc and Dia from the user's screenshots and recordings. For exact sizes and spacing read Ardia's source
  (same design lineage) instead of measuring pixels.
- Commit messages: caveman style, one short line like `feat: arc like sidebar` or `fix: sidebar opening too quickly`
  (conventional prefix, lowercase, no body unless the why is non-obvious). No Co-Authored-By or other attribution.
- Before any design or behaviour decision, check the references and say what each does: Chromium's source
  (Chrome's behaviour), Ardia (`third_party/ardia`, same engine: engine calls, patches, exact sizes), Circa and Open
  Arc (Arc's features), Phi and Crest (`third_party/crest`; a polished native Mac app on Chromium). Only these.
  None is automatically right; weigh them, and where they disagree pick on evidence. Don't narrate the checking.
- Never steal focus with test instances: test only through `scripts/run-hidden.sh` / `tests/checks.mjs`
  (`RAY_BACKGROUND=1`, own data dir).
- After a build the user should look at, run `scripts/relaunch.sh` once checks pass: it quits their running Ray with
  a normal macOS quit, installs build/Ray.app as /Applications/Ray.app (their one copy, the one in the Dock) and
  opens it in front on their default data dir. The user asked for both; they can't easily run commands themselves.
  Never run build/Ray.app directly for them: two copies on one profile make the Dock icon hand off and quit.
- Every test instance gets its own throwaway `RAY_DATA_DIR`; never the default data dir, never a real browser profile.
- Quit the instances you start (`kill -TERM <pid>`), and only those.
- Every wait has a deadline.
- Verify before calling something done: build, run hidden, check over DevTools (port) and the stderr log; say what
  still needs a visual check.
- UI hot paths (sidebar, tab rows, window chrome) and Settings are AppKit + Core Animation, never SwiftUI. Animations run on
  layers, not main-thread timers. A tab switch shows the page before any store update.
- No WebKit, no Ardia performance messages in the page script. Peek and a built-in content blocker are open
  decisions (PLAN.md, "Open decisions"): don't build either until the owner decides.
- Ray's keychain item is "Ray Safe Storage" (account "Ray"). Never let Ray read "Ardia Safe Storage" (the user's real
  Ardia) or any other browser's item, except as an explicit import the user asks for. Test builds stay on
  `--use-mock-keychain`.
