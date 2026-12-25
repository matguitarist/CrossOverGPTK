# CrossOverGPTK

A native macOS app in SwiftUI that puts Apple's newest D3DMetal (from the Game Porting Toolkit) in
CrossOver, puts it back after CrossOver updates, and restores CrossOver's own version. Shown as
"CrossOver GPTK". It replaced a zsh script in an app bundle (`local.crossover-gptk`).

Shared rules for my Mac apps (build and check, design rules, skills, git):
@~/.claude/mac-app-conventions.md

Shared rules for how every project is laid out and named:
@~/.claude/project-layout.md

## Layout

- `Sources/GPTKKit/` the engine: no SwiftUI, no app settings, everything it touches comes in through `GPTKConfiguration`. It is a library product so Hangar can use it; when Hangar does, move it to `macos/kits/GPTKKit`. Its visible words use `String(localized:bundle: .main)`, so they live in the app's catalog.
- `Sources/CrossOverGPTK/` the app: one window, a Log window, Settings. `AutoUpdate.swift` is the login agent, which runs this same app with `--auto`.
- `build.sh` builds, signs, and installs `~/Applications/CrossOverGPTK.app`. Release: `tools/release.sh <version>` (mac-release skill).
- `docs/FIXLOG.md` bugs and the rule each one teaches.

## Rules of the engine

- CrossOver always has a complete D3DMetal: copy beside it, check the copy, then swap both folders in one step (`renamex_np` with `RENAME_SWAP`). Never delete first.
- Nothing is imported or installed without Apple's own signature (`anchor apple`): versions are picked up from Downloads on their own.
- A copy gets its version's name only once it's complete, so an interrupted one never counts.
- Auto-update never installs something older than what CrossOver has, never quits CrossOver, and leaves CrossOver's own version alone once restored.
- Every framework and dylib in Apple's `external` folder is checked and copied, not only the two known ones. When importing learns more, raise `GPTKState.currentImporter` so older copies are completed.
- `Releases.swift` takes only a version number from mac-emu.net (schema.org `softwareVersion`), once a day, and the site being down or wrong changes nothing else. Never download a file from there.
- Apple's license is accepted by the person, once, never by the app.
- A refused permission is always said, with the button that fixes it. EPERM inside CrossOver means App Management.
- The library is `~/Games/D3DMetal`: one folder per version, `Originals/` for CrossOver's own copies, `state.json`. The script's `.original`, `.seen` and `.mode` are only read.

## Checks specific to this app

- `APP_STORE` in /tmp gives a pretend CrossOver (`GPTKSample`). Tests, snapshots, and the self-test never touch `/Applications/CrossOver.app`, never write to the real library, and never register the agent.
- `--auto` refuses to run with `APP_STORE` set.
