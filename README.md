# Stingray

A Mac browser with Arc's sidebar, built on real, de-Googled Chromium.

<!-- Screenshot or short GIF here: the sidebar, ⌘S hiding it, and the command bar. -->

Arc stops getting updates on December 22, 2026. Stingray keeps what made it good: the sidebar with Favorites, Pinned
and Today, Spaces, the command bar, the ⌃Tab switcher, a small window for links from other apps. It's a native AppKit app on a real Chromium engine, so Chrome
extensions work, and it brings your Arc setup over in one step, still signed in.

[Download](https://github.com/shanuflash/stingray/releases/latest) ·
[Coming from Arc](#coming-from-arc) ·
[Building](#building-from-source) ·
[Contributing](CONTRIBUTING.md)

## Install

macOS 14 or later on Apple Silicon.

```sh
brew install shanuflash/tap/stingray
```

Coming from Ray? Same app, new name: it updates itself, and your tabs, passwords and settings stay.

Or download `Stingray-<version>.dmg` from the [latest release](https://github.com/shanuflash/stingray/releases/latest), open
it and drag Stingray to Applications.

Stingray isn't notarized, so macOS asks once before the first launch:

- **macOS 15 and later:** open Stingray, close the warning, then go to System Settings › Privacy & Security and click
  **Open Anyway**.
- **macOS 14:** right-click Stingray in Applications and choose **Open**.

After that Stingray updates itself (Stingray › Check for Updates…).

## Features

- **Sidebar.** Favorites, pinned tabs and Today, folders with colours and icons, rename any tab, select several,
  drag its edge to resize, ⌘S to hide it and bring it back from the window's edge.
- **Spaces and profiles.** Each Space has its own pinned tabs, colours and, if you want, its own profile with
  separate logins and history. Swipe between them or press ⌃1–9.
- **Command bar.** ⌘T and ⌘L. Open tabs, history, bookmarks, menu commands and settings in one list. Tab to search
  YouTube, GitHub, Wikipedia and other sites.
- **Little Stingray.** Links from other apps open in a small window for a quick look; ⌘O keeps the page.
- **Real Chromium.** Chromium 158 with Helium's de-Googling patches. Chrome Web Store extensions, passwords,
  autofill, screen sharing and picture in picture work as they do in Chrome.
- **A Mac app.** AppKit and Core Animation throughout, no Electron or web UI. Arc's motion, measured on every
  release so it stays fast.

## Coming from Arc

The first launch offers to import from Arc. It brings Spaces, profiles, pinned tabs and folders, Favorites, open
tabs, all of your history (not just the last 90 days), bookmarks, passwords and cookies, so you stay signed in.
Dia, Chrome, Brave, Edge, Helium, Firefox, Zen and Safari work too. File › Import from Browser… runs it again.

Arc's shortcuts work: ⌘S, ⌘T, ⌘L, ⇧⌘C, ⌃Tab, ⌘1–9, ⌃1–9, ⌥⌘↓/↑, ⌥⌘V, ⇧⌥⌘C, ⇧⌘K, ⇧⌘T and ⌘Z for sidebar edits.

Not there yet, or not planned:

- Split View, Air Traffic Control and Peek are next. Boosts come later.
- No archive view, and no Easel.
- No built-in ad blocker: install uBlock Origin Lite from the Chrome Web Store.
- No Widevine, so Netflix and similar sites won't play video.
- Extensions don't come over yet: install them again from the Chrome Web Store.

The full list is in [docs/MISSING.md](docs/MISSING.md).

## Building from source

You need Xcode, Node and Stingray's engine. The engine is a Chromium build: it takes several hours and about 45 GB the
first time, in `~/chromium-build`. Run the steps in `engine/patches/build/` in the order 1, 3, 4, 2, 5, each with
`--apply`. Then:

```sh
scripts/build-app.sh   # build/Ray.app (shown as Stingray), and build/RayTests.app for the tests
scripts/test.sh        # unit tests, then checks on a hidden test build
open build/Ray.app
```

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the app is put together.

## Privacy and security

- Helium's patches, based on ungoogled-chromium, take Google's services out of Chromium. Safe Browsing is
  compiled out.
- Pages run in Chromium's sandbox with site isolation. Stingray's own code never parses web content.
- Passwords and cookies are encrypted with Stingray's own key in your login keychain.
- Imports read another browser only when you ask, and send nothing anywhere.
- Updates are signed with Stingray's key and checked before they install.
- A site that asks to share your screen gets only the tab, window or screen you pick.
- Third-party cookies are allowed outside private windows, as in Chrome and Arc, because sites that embed other
  sites (Teams' app tabs, for one) need them. chrome://settings/cookies blocks them.
- Preloading is on, as in Chrome: Stingray may connect to a site you're about to open before you press Return. Turn it
  off under Preload pages in chrome://settings/performance.

## Status

Stingray is a young project used daily by its author. Releases are frequent and update themselves. The roadmap is in
[PLAN.md](PLAN.md); what's missing compared to Arc and Chrome is in [docs/MISSING.md](docs/MISSING.md).

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License and credits

Stingray is licensed under the [GPL-3.0](LICENSE).

Stingray's engine and importer come from [Ardia](https://github.com/mantrakp04/ardia) (Apache-2.0,
[LICENSE.Apache-2.0](LICENSE.Apache-2.0)). The engine is [Chromium](https://www.chromium.org) with
[Helium](https://github.com/imputnet/helium)'s patches. Some sidebar code is adapted from
[Circa](https://github.com/okafrancois/circa) and [Open Arc](https://github.com/St0neWan9/open-arc-browser). Updates
use [Sparkle](https://sparkle-project.org). [NOTICE](NOTICE) lists each of them and their licences.

Thanks to [Cra](https://github.com/VictorKildahl/cra) and [Crest](https://github.com/pauljoda/Crest), whose work Stingray
learns from.
