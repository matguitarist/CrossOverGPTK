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

## 2026-12-25 A silent site held up the import for 20 seconds

- **Cause:** the version check ran before the import and was waited for. A firewall such as LuLu holds an app's connection until its alert is answered, which looks like a site that never answers.
- **Fix:** `checkRelease` runs on its own, after everything else is usable.
- **Rule:** nothing local waits for the network.

## 2026-12-25 4.0 beta 4 was imported without CrossArchitecture.framework

- **Cause:** the copy took two parts by name, and beta 4 added a third, for Arm.
- **Fix:** every framework and library in the folder is checked and copied; older copies are completed from the image. Tests: `everyPartIsCopied`, `anIncompleteOlderImportIsCompleted`.
- **Rule:** copy what Apple ships, not a list of what it shipped before.
