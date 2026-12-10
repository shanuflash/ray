# Ray

A macOS 14+ (Apple Silicon) Chromium browser with Arc's sidebar, Spaces, pinned tabs and favorites. Native AppKit
and Core Animation on Ardia's engine.

**Name:** Ray, with the stingray icon ("From Below"). 0.15.x was called Stingray (owner renamed it 2026-12-01 and
back 2026-12-10; the icon stayed): every UI string, `Ray.app`, the DMG, the cask (`ray`) and the repo
(`shanuflash/ray`) say Ray again. Internal names never changed: the executable (`Contents/MacOS/Ray`), the bundle id
`dev.shanus.ray`, the data dir, "Ray Safe Storage", `RayCore`, `RAY_*`, `[ray-state]`. 0.15.x copies live in
`Stingray.app`: the app renames itself to `Ray.app` on first launch (`Host/BundleRename.swift`), and docs/RELEASING.md
"The name" says what each release's update zip must hold. The icon's own name stays `stingray`.

**Read first, every session:** PLAN.md's "Goal and roadmap" and "Open decisions (owner)". The goal: the most
Arc-feeling browser on real, de-Googled Chromium for Mac, launching into Arc's shutdown on 2026-12-22. Weigh every
choice against Arc's feel, real Chromium with working extensions, and painless switching from Arc.

- `docs/ARCHITECTURE.md`: how each part works, with its test commands, state-log keys and checks.
- `docs/MISSING.md`: the gap list against Arc and Chrome, and "Known limitations and follow-ups". When a feature
  lands, move it to "Done"; when you find a limitation, add it. Answer "what's pending" from this file.
- `docs/RELEASING.md`: signing, Sparkle, the DMG, the Homebrew tap.
- `docs/PERFORMANCE.md`: measured numbers and how to compare builds.

Never post publicly or create accounts.

## Rules

- **Mocks before UI.** Any new or changed UI starts as an HTML mock (light and dark) in `docs/mocks/`; wait for the
  owner's pick before writing UI code. No exceptions for "it reuses an existing look".
- **Settings copy is Arc's, not Ardia's.** A row is its title; a grey line only to warn or clear up something
  unclear, a few words, never menu cross-references or "as in Arc". Longer wording goes in the catalog's `about:`
  (search only). Pane subtitles are search-only.
- **Docs stay current, in the same commit.** A new Host file, MARK section, engine fixup, setting, test hook or check
  gets its line in `docs/ARCHITECTURE.md` (and here under Testing or Gotchas when it teaches something). A feature
  that lands moves to MISSING's "Done" with date and commit. A changed roadmap step or decision goes in PLAN.md.
  Anything a user would notice updates README. Subagents do this for their own change; when merging, check it.
- **Commits.** Commit only when the checks you ran pass (look for FAIL first). Don't push until the owner has tried
  the build and says so: commit locally, relaunch, wait. Messages are one caveman line with a conventional prefix,
  lowercase (`fix: sidebar opening too quickly`), no body unless the why is non-obvious, no Co-Authored-By.
- **References.** Before a design or behaviour decision, check what each does: Chromium's source (Chrome's
  behaviour), Ardia (`third_party/ardia`: same engine, engine calls, patches, exact sizes), Circa and Open Arc (Arc's
  features), Phi and Crest (polished native Mac apps on Chromium). Only these. None is automatically right; where
  they disagree, pick on evidence. Don't narrate the checking.
- **Match Arc and Dia** from the owner's screenshots and recordings. For exact sizes read Ardia's source instead of
  measuring pixels.
- **UI stack.** AppKit + Core Animation everywhere, Settings included; never SwiftUI. Animations run on layers, not
  main-thread timers. A tab switch shows the page before any store update. No WebKit. Never use
  `NSColor.controlAccentColor` (`scripts/test.sh` fails on it): accents come from `ProfileColor`.
- **Open decisions.** Peek and a built-in content blocker wait for the owner (PLAN.md): don't build either. No Ardia
  performance messages in the page script.
- **Keychain.** Ray's item is "Ray Safe Storage" (account "Ray"). Never let Ray read "Ardia Safe Storage" (the
  owner's real Ardia) or any other browser's item, except in an import the user asks for. Test builds stay on the
  mock (or the engine's file) keychain.
- **Code comments** explain a non-obvious why in a line or two. No history, dates or "owner's pick" in code: design
  decisions live in `docs/ARCHITECTURE.md` and the mocks.

## Build and run

- `scripts/build-app.sh` builds `build/Ray.app` and `build/RayTests.app` (same code with `-D RAY_TEST_HOOKS`, bundle
  id `….tests`). Test hooks, `RAY_*` overrides, URL logs and the DevTools port exist only in the test app.
- Don't quit the owner's Ray to build: builds write `build/`, not the running `/Applications/Ray.app`. Quit it only
  when a build would rewrite the running bundle (macOS App Management blocks that with EPERM and leaves a half-built
  app).
- After a build the owner should look at, once checks pass, run `scripts/relaunch.sh`: it quits their Ray
  normally, installs `build/Ray.app` as `/Applications/Ray.app` (their one copy, in the Dock) and opens it
  in front on their data dir (an old `/Applications/Stingray.app` is updated in place and renames itself, so the Dock
  keeps one item). Never run `build/Ray.app` directly for them: two copies on one profile make the Dock icon hand off and
  quit.
- While the owner is trying a build, build and test the next change in a temporary worktree
  (`git worktree add --detach .claude/worktrees/<name> HEAD`, `git diff | git -C <wt> apply`), commit in the main
  checkout, and relaunch only when they're ready.
- `scripts/run-hidden.sh <throwaway data dir> [port] [url]` launches the test app hidden and prints DevTools' pages.
- The engine delegate's methods are required, except fixup 0005's six; a missing one fails the build. Tab and window
  delegate methods are `@optional`: a Swift name that's slightly off compiles with only a "nearly matches" warning
  and is never called. Treat those warnings as errors.
- Engine: `engine/` is generated (`tools/engine/sync-engine.sh`); never edit it by hand. It builds in
  `~/chromium-build` (steps 1, 3, 4, 2, 5 of `engine/patches/build/`, under `scripts/locked chromium`); never clean
  that build cache. Details in ARCHITECTURE.md's Engine section.

## Testing

- **Per change:** `scripts/build-app.sh && scripts/test.sh --changed`. It runs the unit tests, then only the checks
  the diff (plus untracked files) can affect, printing why per file. `--changed <base>` diffs against another commit.
- **The whole suite** (`scripts/test.sh`) runs only before a push or for a refactor that touches everything, never
  per change: the owner gets annoyed by repeated full runs. If `--changed` says "all" for a small edit, the map is too
  coarse: give the file or section its own entry.
- **Keep `tests/affected.mjs` honest.** A new Host file, a new `// MARK:` section in a big file, or a new check gets
  its entry in the same change. Unmapped files run everything. A section runs from its MARK to the next MARK or
  top-level declaration. Checks named on the command line skip their setup: `needs` in `affected.mjs` lists it
  (`--changed` adds it).
- **Add a check for every behaviour you add or fix** in `tests/checks.mjs`. Checks drive a hidden test instance on
  its own data dir through stdin test commands (`Host/TestCommands.swift`) and read the `[ray-state]` log;
  DevTools can't reach native UI.
- **Test instances:** never steal focus (only `run-hidden.sh` / `checks.mjs`, `RAY_BACKGROUND=1`). Each gets its own
  throwaway `RAY_DATA_DIR`, never the default one or a real browser profile. Quit the ones you start
  (`kill -TERM <pid>`) and only those. Every wait has a deadline.
- **Verify before calling something done:** build, run hidden, check over DevTools and the stderr log, and say what
  still needs a visual check.
- **Animations:** record what happened app-side (e.g. `navigationSteps` in the state log) instead of polling; a
  command round trip is slower than a 0.26 s spring.
- **Multi-window checks:** `state()` is whichever window logged last; poll `command("state")`, which logs the current
  one.
- **OS re-auth** (Touch ID or password) in tests: `RAY_REAUTH=granted|denied` makes the engine answer at once with no
  prompt. Without it a test instance never re-auths. Secrets for test commands come from `RAY_TEST_SECRETS` (JSON),
  never a command line, which stderr echoes. `ownInstance(name, env)` in `checks.mjs` starts such an instance.
- **⌘S with `sidebarShortcut` off** is Save Page As: a check that presses it opens Chrome's save panel, which
  swallows every later check's keys. Assert `menuKeys` instead.
- **Performance** is measured every release and never regresses silently: `tests/perf.mjs` under
  `scripts/locked perflab`, in the background. See `docs/PERFORMANCE.md`.
- **Known noise.** Spring checks skip while the display sleeps. `switch-back-latency` fails when the hidden window
  lands on the visible desktop (on older commits too) and then breaks `private-window`, `arc-import` and
  `close-last-window`. `pin-unload-restore` leaves its tab pinned, so `favorites` and `reopen-closed-tab` fail right
  after it: run those alone. `link-preview` fails right after `reopen-closed-tab`. In a full run, `page-commands` once hung for an hour
  (it passes alone in 10 s), and `sidebar-undo` failed right after `row-menus` (passes alone). A Chrome log line can land inside
  a long `[ray-state]` line and kill the runner on `JSON.parse`: rerun the checks it didn't reach. Before blaming a
  change, run the same command on the previous commit and compare.

## Layout

| Path | What |
|---|---|
| `Host/` | The app: Swift + AppKit. `Bridging.h` exposes the engine API (`engine/raycore/src/ray/core/public/RayCore.h`). |
| `Host/BrowserWindowController*.swift` | One window: its tabs, sidebar state, layout and every per-window feature, split by area. |
| `Host/SidebarView*.swift`, `SidebarModel.swift` | The sidebar view and its saved model (`Sidebar.json`). |
| `Host/AppController.swift`, `MainMenu.swift`, `Shortcuts.swift`, `MenuShortcuts.swift` | App lifecycle, menus, key routing. |
| `Host/Settings*.swift`, `RaySettings.swift` | The settings catalog, values and the Settings window. |
| `Host/EngineCalls.swift` | The engine's `ac_*` C calls (JSON in, JSON out). |
| `Host/TestCommands.swift`, `TestEnvironment.swift` | Test hooks, compiled only into the test app. |
| `Importer/` | Ardia's import core (Apache-2.0), compiled into the app; `swift test --package-path Importer`. |
| `DockTile/` | The Dock tile plug-in for alternate app icons. |
| `Resources/page_script.js` | Runs in every frame; iframes return on its first line. |
| `engine/` | Ray's engine source, generated from Ardia's by `tools/engine/sync-engine.sh` plus `engine-ray/`. |
| `engine-ray/` | Ray's own engine fixups and dropped patches. |
| `tests/` | `checks.mjs`, `affected.mjs`, `changed.mjs`, `perf.mjs`, Swift unit tests. |
| `scripts/`, `tools/` | Build, test, release, DMG; pak rebranding, icon export. |
| `third_party/` | Read-only reference clones (gitignored): ardia, crest, circa, open-arc, phi. |

Each area's details are in `docs/ARCHITECTURE.md`.

## Key routing

`preHandleKeyEvent` runs only the reserved commands (`MenuShortcuts.isReserved`: by default ⌘T ⌘W ⌘N ⌘Q ⌘, ⇧⌘T
⇧⌘W ⇧⌘N ⇧⌘[ ⇧⌘] ⌃Tab) before the page, with their current keys, so a key changed in Settings › Shortcuts moves with
its command. Everything else reaches the page first; `handleKeyEvent` (the page didn't use it) sends it to the menu.

## Gotchas

### Chromium and the engine

- **A page view hidden in Ray is hidden to Chrome.** `BrowserCompositorMac` drops its compositor at once (the GPU may
  clear the content before Ray's own commit lands) and makes a new one on show, so the page shows only its
  background colour until a new CALayerHost arrives. Never hide the page on screen before its replacement has drawn,
  and never move a page view out of the tree to reorder it (Chrome sees hide + show): use `sortSubviews`.
- **Closing the active tab:** Chrome activates its own pick and reports it (`didActivate`) before `didRemove`, so a
  successor Ray wants must be selected before `tab.close()` (`closeByUser`).
- **Never echo an engine activation back.** A switch the engine reports (`window(_:didActivate:)`) is never sent back
  (`select(_:fromEngine:)`): two tabs opened in front at once leave a stale activation of each in flight, and
  echoing them flipped the two forever, each flip copying a ⌃Tab picture until the app ran out of memory.
- **Tab strip reentrancy:** a change made from inside Chrome's tab-strip notification (a tab just inserted) hits
  TabStripModel's reentrancy CHECK. `TabGroupSync` pushes its changes on the next run-loop turn for this reason.
- **Security level:** read a tab's level with `ConnectionLook.level(tab.securityInfo)`, never
  `securityInfo["level"]`: the engine calls a pending https page a certificate error, which flashed the broken lock
  on every new tab.
- **URL changes** arrive only when a navigation finishes; `showPendingAddress` shows a starting navigation's address.
- **Page full screen** (Chrome 158) is granted only while the page's view has keyboard focus
  (`SuppressFullscreenFromUnfocusedView`). Hidden test windows never have it, so test builds turn that off in
  `main.swift`. Escape leaves a page's full screen from `AppController`'s key monitor whatever has focus.
- **Reserved shortcuts** (⌘W with no tab) are swallowed by Chrome's window before the menu sees them: `AppController`
  routes `Shortcuts.isReserved` keys to the main menu from an app-local keyDown monitor. A menu item that
  `validateMenuItem` disables never fires its shortcut either.
- **Delegate names:** tab and window delegate methods are `@optional`, so a slightly wrong Swift name compiles with a
  "nearly matches" warning and is never called. Treat those warnings as errors.
- **Insecure downloads** (HTTPS page → HTTP file) are cancelled silently by the engine; Keep/Discard shows only for
  files Chrome holds as dangerous.
- **Extension action icons** can be empty (they load late, or only the background page sets one): fall back to the
  manifest icon from `ac_extensions_list`, as Chrome's toolbar does.
- **Chrome's content layer** follows the page by CALayer autoresizing, which rounds each step: keep page frames on
  whole points or the page creeps on every ⌘S.
- **The settings-page trim** (`tools/trim-settings-pak.py`) matches exact patterns in one engine version's minified
  code and stops the build naming the pattern that moved. On an engine bump, re-read `shared.rollup.js` (the
  resource with `function createPageVisibility()`, decompressed from resources.pak), fix the patterns, run
  `settings-trimmed`. The bare `/` route's top page must draw on `/` (Performance); Privacy draws nothing there.
- **Engine bumps:** step 1 refuses while `src/out` exists (move it aside and back; a hook may leave an empty
  `src/out`). googlesource rate-limits a 16-job sync (HTTP 429): rerun `gclient sync -j 4`. Step 3 checks
  `~/chromium-build/helium` and `helium-macos` are at `helium-pins.ini`'s commits. Step 5 needs `JOBS` set under
  macOS's bash 3.2. A tree step 3 already ran on needs its `fixups` stage again for a new FIXUPS entry.
- **One fixup on a prepared tree:** run that layer's `apply.sh` under the chromium lock, not step 4 again, which
  stops at `chromium-main-frame-throttle-after-show.patch` (the next patch edits the same header).
- **Memory:** the host's footprint steps up about 21 MB once after 40–60 tabs opened and closed (the engine's
  allocator), then grows about 0.4 MB per 12-tab cycle; read 10 cycles of `perf.mjs` memory, not 4. Ray's Swift
  objects live in the engine's allocator, so `heap`/`leaks` don't see them: count in the state log instead.

### AppKit and macOS

- **Windows that open where the user is** (Little Ray) can't be ordinary `NSWindow`s: macOS keeps them off another
  app's full-screen Space and swipes away to show them. A non-activating `NSPanel` with `.moveToActiveSpace` +
  `.fullScreenAuxiliary` shows on the Space in front; the engine's window stays hidden and lends its tab's view.
- **NSPopover** is Liquid Glass on macOS 26+ and on macOS 27 blanks Chrome's content: an opaque view behind a render
  view occludes the renderer's remote layer. Never host a page in an NSPopover or over an opaque view of Ray's
  (extension popups are a borderless child window). The owner dislikes popovers for Ray's own UI too: build
  in-window panels that close on an outside click, Escape and tab switches.
- **Launch by a link or file:** its open event arrives after `engineDidStart`, and AppKit's own handlers never reached
  `application(_:open:)`. `LinksFromApps` installs Ray's Apple Event handlers on willFinishLaunching and holds the
  first window until didFinishLaunching.
- **Info.plist privacy strings** (camera, microphone, location, Bluetooth, audio capture) are required: without them
  TCC kills Ray the moment a site asks.
- **Shifted key equivalents** must be uppercase ("C" for ⇧⌘C); real and synthetic ⇧-keys arrive uppercase.
- **`NSTextField` labels** draw from the top of their frame: make the frame exactly one line tall
  (`intrinsicContentSize.height`) and centre that, or text rides 1–2 pt high.
- **Layer transforms:** AppKit undoes transforms on a view's own layer, and a snapshot of rows made for an animation
  came out blank: `SpaceSlide` pictures existing layers instead.
- **Overriding `mouseDown`** on every `HoverIconButton` changed AppKit's tracking and hung synthetic presses;
  `HistoryButton` is its own class for that reason.
- **Setting observers** run on the next run-loop turn, not inside `set`: code that needs the new value at once reads
  `RaySettings.shared[.key]`. An `observe` whose `SettingsObservation` isn't kept stops at once. Every setting's
  value is written, so a changed default never reaches an existing profile by itself.
- **Sidebar motion:** chrome that moves with the sidebar reads `dockSpring.value` in `layout()`; never switch it on
  `state.sidebarHidden`, which flips before the animation starts.
- **Subview order** in the window's root: pages < toolbar < sidebar / floating peek < panels and notes. New UI over
  the page goes below `floating`, so a peeking sidebar covers it.
- **Security icon:** nothing on dev hosts (localhost, 127/8, ::1, `*.localhost`, `*.test`), a grey open lock for
  plain http, red only for a certificate error on a real site. The owner hated Dia's red lock on dev.

### Tests and tooling

- **A test window on another app's full-screen Space** isn't on screen: Chrome draws nothing and display links don't
  tick. Frame checks use `onscreen on` (only an accessory app's window joins that Space). `isOnActiveSpace` stays
  false for a window on all Spaces: go by `occlusionState`.
- **Scripted edits:** assert the old text matches exactly once before replacing; an empty-string replace once
  corrupted `checks.mjs`.
- **Node helpers on an inherited pipe fd** (the Chrome stand-in's fds 3/4) must use `net.Socket({ fd })`: an `fs`
  stream on a pipe blocks a worker thread in read(), and the process can then never exit, not even on SIGTERM.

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
  show the full origin, ignore clicks for the first 0.5 s, never auto-accept, never show over another tab's page. A prompt a page brought has no
  Return answer; a question before something destructive or that gives something away cancels on Return; only
  the quit and close warnings confirm on Return.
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
