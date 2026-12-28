# Starmap Wiki

A small Mac app for reading and editing the Starmap folder: linked Markdown pages with their pictures, plans and Blender files. [SPEC.md](SPEC.md) describes what it should do.

**Status:** version 1 is finished. Everything in the specification for version 1 is built, and the app is installed for the real Starmap folder.

## Build and run

You need macOS 15 or later on Apple silicon, the Xcode command line tools, Node, and [Blood](https://github.com/anomalyco/blood) 0.0.25 (set in `workspace.blood`). Release builds also need LLVM: `brew install llvm@20`.

Put a copy of the Starmap folder in `Starmap copy`. The app that `build.sh` makes opens this copy, not the original. The tests start from a second one, `Test copy`, with the pages as they were on 27 December 2026. Git ignores both.

```sh
./build.sh
open "build/Starmap Wiki.app"
./test.sh
```

`./build.sh ~/Documents/Starmap` makes an app for that folder instead and moves it to Applications. Quit the installed app first. The two have their own settings and backups.

## Where things are

| Folder | What it holds |
|---|---|
| `core/` | The rules for reading, saving, moving, searching and backing up files, in Blood, with no interface code |
| `app/main.blood` | The window: sidebar, toolbar and the program itself |
| `app/web_view.m` | The web view, menus, Quick Look and thumbnails, in Objective-C |
| `app/settings.m` | What the app remembers: window, last page, text size, appearance, inspector, and the language for spelling |
| `app/organize.m` | The dialogs for new, renamed, moved and deleted pages, and pictures from outside |
| `app/testing.m` | Drives the real window with clicks and keys, for the tests |
| `app/icon.swift` | Draws the app icon |
| `editor/` | Everything inside the web view: the Milkdown editor, the picture grid and viewer, the lists, search, what the inspector shows, and their styles |
| `tests/` | The steps and expected answers of the tests in the real window, and the speed test with 100 pages and 500 pictures |

`test.sh` opens the app's window several times, for three to four minutes in all. Leave the mouse and keyboard alone while it runs. `./test.sh organizing` runs only that one test in the window.

`editor/src/keep.js` keeps edits small: a block that was not edited keeps its original text, byte for byte. `editor/src/document.js` decides when to save and what to do when another app changes the same page, and `core/pages.blood` does the writing. `core/organize.blood` updates the links when a page moves.

Backups are in `~/Library/Application Support/Starmap Wiki/Backups`, in one folder per day. Those of the copy are in `build/Backups`.
