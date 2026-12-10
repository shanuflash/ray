# Releasing Ray

How Ray updates itself and how to cut a release. For the code side (`Host/Updater.swift`), see
`docs/ARCHITECTURE.md` under Updates. The working rules and build commands are in `CLAUDE.md`.

## How updates work

Ray updates itself with Sparkle 2. The feed is
`https://github.com/shanuflash/ray/releases/latest/download/appcast.xml`. Each release carries its own `appcast.xml`
next to `Ray-<version>.zip` (`Stingray-<version>.zip` in 0.15.x), and GitHub's `latest` redirect serves the newest
release's. 0.15.x copies ask `shanuflash/stingray`'s feed, which GitHub redirects (see "The name").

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
`scripts/release.sh <version> [--notes file] [--deltas n] [--delta-from version]… [--sparkle-folder Ray.app|Stingray.app]`.
It:

1. Bumps `VERSION` and builds `build/Ray.app`.
2. Zips it with `ditto`. One zip serves both first installs and Sparkle.
3. Signs the zip from the keychain, then writes and checks `build/release/0.2.0/appcast.xml`.
4. Adds Sparkle delta updates from the last `n` (default 3) published releases, and from each `--delta-from`
   release (`# MARK: Deltas`). The previous
   zips come from GitHub through `gh`, signed by the same team and cached in `~/Library/Caches/Ray/releases`. Each
   delta is applied and checked to rebuild this app's exact code hash. An update that leaves the engine alone is a
   few hundred KB instead of 146 MB.
5. Makes and checks `Ray-0.2.0.dmg` (`scripts/make-dmg.sh`), then writes `ray.rb`, the Homebrew cask with its
   version and sha256 (from `scripts/ray-cask.rb`).

It then prints the `git commit` for `VERSION`, the `gh release create …` command (zip, appcast, DMG and the `.delta`
files), and, for after the release is up, the tap's copy, commit and push. It publishes nothing. Run those commands
yourself after trying the DMG. Open it once: the window's layout and background are only visible in Finder.

`release.sh` refuses an app with no Team ID (see Signing identity).

## Homebrew tap

The tap is `shanuflash/homebrew-tap`, its own GitHub repo and the owner's. The cask is `Casks/ray.rb`, copied from
`build/release/<version>/ray.rb` each release. Its source is `scripts/ray-cask.rb` in this repo. It was `stingray` in
0.15.x: the tap's `cask_renames.json` (`{ "stingray": "ray" }`, which replaces 0.15.0's `{ "ray": "stingray" }`)
moves those installs over, and release.sh prints the commands that remove `Casks/stingray.rb` and write it.

Friends run `brew install shanuflash/tap/ray`. Homebrew taps it by itself and trusts it because the name is in full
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

`scripts/make-dmg.sh <Ray.app> <out.dmg>` makes the first-install DMG with built-in tools only:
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

Never mark Ray.app's extension hidden. That writes Finder info on the bundle, which `codesign --strict` rejects
(Finder hides ".app" by default anyway).

To look at a change in real Finder, `open` a test image and use `screencapture -l`.

## The name

The app is Ray. 0.15.0 to 0.15.2 were called Stingray (owner renamed it 2026-12-01 and back 2026-12-10); the stingray
icon stayed. Finder, the Dock, Launchpad and Spotlight name an app by its folder, so the folder changed with the name,
and 0.15.x copies live in `Stingray.app`. Internal names never changed (bundle id, data dir, keychain item).

Sparkle installs an update over the running app's path, and a full zip only when its folder is named like the
installed app's folder or display name (Sparkle's `installSourcePathInUpdateFolder`; sparkle-project/Sparkle#400,
#1442). A delta patches the installed folder whatever its name. So each kind of install updates like this:

| Installed | Folder | Updates from |
|---|---|---|
| 0.13 and older | `Ray.app` | DMG only: no release since 0.15.0 has a zip or delta they can use |
| 0.14.0 | `Ray.app` | a delta from 0.14.0 (0.15.2 had one; the first Ray release adds one with `--delta-from 0.14.0`) |
| 0.15.x | `Stingray.app` | the first Ray release's full zip (folder `Stingray.app`) or its deltas, then a `--delta-from 0.15.2` |
| the first Ray release and later | `Ray.app` | the default zip |

`Host/BundleRename.swift` (check `bundle-rename`) renames `Stingray.app` to `Ray.app` on the first launch after such an
update and starts again from there. The Dock keeps its items as plain paths, so the rename points the Dock's item at
`Ray.app` (`com.apple.dock` `persistent-apps`), drops the Dock's icon cache and restarts the Dock; without that the item shows a question mark. It stays in
every release, so a 0.15 copy that updates late still moves. The DMG and the cask install `Ray.app`.

Releases:
- **The first Ray release** (0.16.0): `scripts/release.sh 0.16.0 --sparkle-folder Stingray.app --delta-from 0.14.0`.
  The zip's folder is `Stingray.app` for 0.15.x copies; the default deltas cover 0.15.2, 0.15.1 and 0.15.0, and
  `--delta-from 0.14.0` the 0.14.0 copies.
- **Every release after it:** the default zip (`Ray.app`) plus `--delta-from 0.15.2`, so a 0.15 copy that skipped
  0.16.0 still updates (on a delta that can't apply, Sparkle falls back to the full zip, which those copies can't
  use). Drop `--delta-from 0.15.2` once no 0.15 copy is left.

The GitHub repo went `shanuflash/ray` → `shanuflash/stingray` (0.15.0) → `shanuflash/ray` again. GitHub redirects a
renamed repo's old URLs, release downloads included; renaming back gives `ray` its repo again and adds a redirect from
`stingray`. So 0.14.x feeds (`shanuflash/ray/…/appcast.xml`) load directly, and 0.15.x feeds
(`shanuflash/stingray/…/appcast.xml`) and the old releases' download URLs redirect. Never create a new repo named
`shanuflash/stingray`: it would break that redirect.

Order for the rename back (the repo and the tap are public; the owner runs these):
1. Rename the repo before the first Ray release, so `release.sh` and `gh release create` talk to `shanuflash/ray`:
   `gh repo rename ray --repo shanuflash/stingray --yes`, then
   `git remote set-url origin https://github.com/shanuflash/ray.git`.
2. Check both feeds still resolve: `curl -sIL https://github.com/shanuflash/ray/releases/latest/download/appcast.xml`
   and the same with `stingray` both end in `200` on the latest release's `appcast.xml`.
3. Release 0.16.0 as above, then the tap as `release.sh` prints it (`Casks/ray.rb`, `Casks/stingray.rb` removed,
   `cask_renames.json` `{ "stingray": "ray" }`).

