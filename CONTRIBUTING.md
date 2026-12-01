# Contributing to Ray

Thanks for helping. Bug reports, small fixes and missing Arc behaviour are the most useful things right now.

## Reporting a bug

Open an issue with your macOS version, Ray's version (Ray › About Ray) and the steps that show the bug. A screen
recording helps for anything about motion or layout. For a security problem, don't open a public issue: use
GitHub's private vulnerability reporting on this repository.

## Before you write code

- For anything a user would see, open an issue first. UI changes start as an HTML mock in `docs/mocks/` that we agree
  on before any Swift is written.
- Ray copies Arc's behaviour. When unsure how something should work, check what Arc does, then how Chromium and
  [Ardia](https://github.com/mantrakp04/ardia) do it.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the app is put together. [CLAUDE.md](CLAUDE.md) holds
  the project's rules, gotchas and security checklist; read those sections even if you don't use an AI agent.

## Building and testing

See [Building from source](README.md#building-from-source) for the engine. Then, for each change:

```sh
scripts/build-app.sh
scripts/test.sh --changed
```

`--changed` runs the unit tests and only the checks your diff can affect (mapped in `tests/affected.mjs`). Run the
whole suite with `scripts/test.sh` before opening a pull request. Tests run a hidden copy of Ray on a throwaway data
directory, so they never touch your own profile or take focus.

Every behaviour you add or fix gets a check in `tests/checks.mjs`.

## Code

- Swift, AppKit and Core Animation. No SwiftUI, no WebKit.
- Animations run on layers, not timers on the main thread.
- Comments explain why, not what. Keep them short.
- A new file or `// MARK:` section gets an entry in `tests/affected.mjs` and a line in `docs/ARCHITECTURE.md`.
- Settings copy is short, like Arc's: a row is its title, with a grey line only to warn.

## Commits and pull requests

One change per pull request. Commit messages are one short line with a conventional prefix, lowercase:
`fix: sidebar opening too quickly`, `feat: tab to search`. Say in the pull request what you tested by hand.

By contributing you agree that your work is licensed under the [GPL-3.0](LICENSE).
