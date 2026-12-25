# Fix log

## 2026-12-25 New versions in Downloads were never found (the script)

- **Seen:** beta 4 was in Downloads, and the app said 4.0b3 was the latest. Its log had nothing.
- **Cause:** the app was a zsh script, so macOS judged `/bin/zsh`, a part of the system, which is refused Downloads without a question ("Platform binary prompting is 'Deny'" in tccd's log). launchd's `WatchPaths` on Downloads is refused too. `nullglob` made a folder that can't be read look empty.
- **Fix:** a signed app with its own identity, whose agent runs the same program; a timer instead of watching Downloads; a refused folder is shown.
- **Rule:** a tool that needs a macOS permission must be a signed app, and an unreadable folder is never treated as an empty one.

## 2026-12-25 Move to Trash did nothing

- **Cause:** two URLs of the same folder compared as different, one ending with a slash. The guard returned in silence.
- **Fix:** compare paths. Test: `aRemovedVersionStaysAway`.
- **Rule:** compare folders by path, never by URL.
