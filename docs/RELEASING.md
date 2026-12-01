# Releasing Ray

How Ray updates itself and how to cut a release. For the code side (`Host/Updater.swift`), see
`docs/ARCHITECTURE.md` under Updates. The working rules and build commands are in `CLAUDE.md`.

## How updates work

Ray updates itself with Sparkle 2. The feed is
`https://github.com/shanuflash/stingray/releases/latest/download/appcast.xml`. Each release carries its own `appcast.xml`
next to `Stingray-<version>.zip` (`Ray-<version>.zip` up to 0.14.0), and GitHub's `latest` redirect serves the newest release's.

There is no Developer ID and no notarization. The owner decided on 2026-11-03 not to pay for the Apple Developer
Program. The app is signed with the owner's free Apple Development certificate (see Signing identity). Trust for
updates comes from Sparkle's EdDSA signature: the archive must verify against the `SUPublicEDKey` baked into the
installed Ray (Sparkle's `SUUpdateValidator`). The code signature is not what is trusted. It only has to be valid
and not removed.

First installs come from the DMG or the owner's Homebrew tap. homebrew/cask itself is out, since it takes no app
that fails Gatekeeper (docs.brew.sh/Acceptable-Casks).

Pieces:
- `Host/Updater.swift` is Ray › Check for Updates… (`SPUStandardUpdaterController`). It starts only in the real app,
  and only with a real `SUPublicEDKey`. The test app never creates it (state log `updater`, check
  `updater-config`).
- `sparkle.lock` pins the Sparkle 2 release (version, URL, sha256). `scripts/fetch-sparkle.sh` downloads, checks and
  unpacks it into `build/sparkle/<version>`, and caches the tarball in `~/Library/Caches/Ray/sparkle`. Neither is
  committed.
- `VERSION` (`version=`, `build=`) is the one place the app's version comes from.
- `Branding/sparkle-public-key.txt` is the EdDSA public key that `build-app.sh` writes into `SUPublicEDKey`.

## One-time key setup

Run `build/sparkle/<version>/bin/generate_keys` after any build. The private key goes into your login keychain, as
the item "Private key for signing Sparkle updates". The command prints the public key, which you put in
`Branding/sparkle-public-key.txt`.

The private key never leaves the keychain: not in the repo, not in logs, not in CI. Back it up only with
`generate_keys -x` into a password manager, never a commit. If it is lost, installed copies cannot be updated and
friends must reinstall by hand. Until the real public key is in, builds warn and the updater stays off.

## Cutting a release

Commit everything, then run `scripts/release.sh 0.2.0 --notes notes.md`. Usage is
`scripts/release.sh <version> [--notes file] [--deltas n] [--sparkle-folder Stingray.app|Ray.app]`. It:

1. Bumps `VERSION` and builds `build/Stingray.app`.
2. Zips it with `ditto`. One zip serves both first installs and Sparkle.
3. Signs the zip from the keychain, then writes and checks `build/release/0.2.0/appcast.xml`.
4. Adds Sparkle delta updates from the last `n` (default 3) published releases (`# MARK: Deltas`). The previous
   zips come from GitHub through `gh`, signed by the same team and cached in `~/Library/Caches/Ray/releases`. Each
   delta is applied and checked to rebuild this app's exact code hash. An update that leaves the engine alone is a
   few hundred KB instead of 146 MB.
5. Makes and checks `Stingray-0.2.0.dmg` (`scripts/make-dmg.sh`), then writes `stingray.rb`, the Homebrew cask with its
   version and sha256 (from `scripts/stingray-cask.rb`).

It then prints the `git commit` for `VERSION`, the `gh release create …` command (zip, appcast, DMG and the `.delta`
files), and, for after the release is up, the tap's copy, commit and push. It publishes nothing. Run those commands
yourself after trying the DMG. Open it once: the window's layout and background are only visible in Finder.

`release.sh` refuses an app with no Team ID (see Signing identity).

## Homebrew tap

The tap is `shanuflash/homebrew-tap`, its own GitHub repo and the owner's. The cask is `Casks/stingray.rb`, copied from
`build/release/<version>/stingray.rb` each release. Its source is `scripts/stingray-cask.rb` in this repo. It was
`ray` up to 0.14.0: the tap's `cask_renames.json` (`{ "ray": "stingray" }`) moves old installs over, and release.sh
prints the commands that remove `Casks/ray.rb` and add it.

Friends run `brew install shanuflash/tap/stingray`. Homebrew taps it by itself and trusts it because the name is in full
(Homebrew 7; `brew tap` alone does not trust). Never tell anyone `brew install --cask ray`: homebrew/cask's `ray` is
Spatie's debugger.

Push the cask only after its GitHub release exists, or installs fetch a 404.

The cask has `auto_updates true` (Sparkle updates Ray, and `brew upgrade` leaves it), arm64 and Sonoma, a `zap` for the
data dir, caches and prefs, and the Open Anyway caveat.

To lint a change, use a throwaway local tap:
1. `brew tap-new --no-git <you>/check`
2. Copy the cask in.
3. `brew trust --tap`, `brew style` and `brew audit --cask --strict`.
4. `brew untap` and `brew untrust --tap`.

## First install (not notarized)

Friends open the DMG and drag Ray to Applications. Do not run it from the DMG or from Downloads: macOS runs those
translocated and read-only, and Sparkle cannot replace them. The tap works too. Then:
- macOS 14: right-click, then Open.
- macOS 15 and later: try to open it once, then use System Settings › Privacy & Security › Open Anyway.

The DMG's window and the cask's caveat say so. Updates after that install without the prompt.

Cookies and passwords are under "Ray Safe Storage" in the login keychain from the Phase B engine on.

## Signing identity

Builds are signed with the owner's Apple Development certificate: "Apple Development: shanuflash@gmail.com
(945WS636RB)", a free Personal Team, Team ID `96AWMN4CQ6`. It was created in Xcode › Settings › Apple Accounts ›
Manage Certificates on 2026-10-29 and expires 2027-10-29. Renew it there.

Its chain needs Apple's "WWDR CA G3" intermediate in the login keychain. Without it, codesign signs with no Team ID
and fails with `errSecInternalComponent`.

The Team ID matters. The "Ray Safe Storage" item's partition list names an app by `teamid:`, or, with none, by each
build's cdhash, which meant a password prompt on every build and update. The designated requirement
(`anchor apple generic and certificate leaf[subject.CN] = "Apple Development: …"`) also survives a renewal and keeps
privacy permissions.

`build-app.sh` (`# MARK: Signing`) picks the first valid Apple Development identity. Failing that it uses "Ray Code
Signing" (the old self-signed certificate: no Team ID, permissions kept, keychain asks per build), then ad-hoc.
`RAY_SIGN_IDENTITY` overrides. `release.sh` refuses an app with no Team ID, and the `updater-config` check verifies
it. Sparkle accepts identity changes because the EdDSA key is unchanged, but each change costs installs one more
keychain prompt and permission prompts.

Never export a signing key into the repo. Back keys up only into a password manager.

## The DMG

`scripts/make-dmg.sh <Stingray.app> <out.dmg>` makes the first-install DMG with built-in tools only:
- `hdiutil` (HFS+, LZFSE).
- `tools/dmg-window.swift`, which draws the background at 1x and 2x (joined by `tiffutil`) and writes the
  `.DS_Store` directly: window size, icon view, icon spots, and the background's alias record, which it resolves
  before writing.
- Ray's .icns as the volume icon.

It signs the DMG with the app's own certificate (its leaf by SHA-1), then mounts it hidden (`-nobrowse`, a private
mount point) to verify the app (`codesign --verify --deep --strict`), the Team IDs and the window's files.

The window is "Ocean", minimal: a sunrise over the sea with the icon's glyph as the sun and its shimmer, a thin arrow
from Ray to Applications, and a sandy shore. Its design lives in that file. Finder draws icon names in black over
any background picture, dark mode included (checked on macOS 27), so the names must sit on something light, which
is the sand. The window's bounds include the 32 pt title bar, and its status and path bars, when shown, cover the
bottom 50 pt.

Never mark Stingray.app's extension hidden. That writes Finder info on the bundle, which `codesign --strict` rejects
(Finder hides ".app" by default anyway).

To look at a change in real Finder, `open` a test image and use `screencapture -l`.

## The rename (0.15.0)

Ray became Stingray in 0.15.0, app folder included: Finder, the Dock, Launchpad and Spotlight name an app by its
folder (a localized display name only shows when the folder matches the app's own name). Sparkle installs an update
over the running app's path, and only from a zip whose folder has that name (sparkle-project/Sparkle#400, #1442), so
0.15.0 was released with `--sparkle-folder Ray.app`: 0.14.0 and older update to it in place, and its first launch
renames `Ray.app` to `Stingray.app` and starts again from there (`Host/BundleRename.swift`, check `bundle-rename`).
Every later release uses the default, `Stingray.app`; a copy still on 0.14.0 then needs 0.15.0 first or a new DMG.
The DMG and the cask install `Stingray.app`. The GitHub repo is `shanuflash/stingray`: GitHub redirects the old `shanuflash/ray` URLs, which is how
installs from 0.14.0 and older (their feed URL is the old one) find 0.15.0. Never create a new repo named
`shanuflash/ray`: it would break that redirect.
