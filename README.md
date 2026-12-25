# CrossOver GPTK

> [Version française](README.fr.md)

A small Mac app that puts Apple's newest D3DMetal, from the Game Porting Toolkit, in [CrossOver](https://www.codeweavers.com/crossover), and puts it back after CrossOver updates.

- **Tells you when a new version is out**, and takes you to Apple's download page.
- **Finds the download** in your Downloads folder, or drop Apple's disk image on the window.
- **Installs any version**, and goes back to the one CrossOver came with.
- **Safe:** only files signed by Apple are used, and CrossOver always has a complete D3DMetal, even if something fails halfway.
- **Keep GPTK in CrossOver** does it all in the background, once CrossOver is closed.

The Game Porting Toolkit isn't included: download the "Evaluation environment for Windows games" from [Apple](https://developer.apple.com/download/all/?q=Game%20Porting%20Toolkit) with a free developer account.

Apple has no public feed for these versions, so the app asks [mac-emu.net](https://mac-emu.net/en/utilities/game-porting-toolkit) once a day for the newest version number. Nothing about you or your Mac is sent, no file comes from there, and Settings can turn it off.

macOS asks for two permissions: Downloads, to find new versions, and App Management, to change CrossOver.

## Build

macOS 26 and Swift 6.2: `./build.sh --open`

Not affiliated with Apple or CodeWeavers. MIT license.
