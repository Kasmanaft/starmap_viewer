# Starmap Wiki

A small Mac app for reading and editing the Starmap folder: linked Markdown pages with their pictures, plans and Blender files. [SPEC.md](SPEC.md) describes what it should do.

**Status:** milestone 3, organizing. Pages can be read, edited, created, renamed, moved, deleted and searched, and are saved automatically. Milestone 4 adds the inspector, proofreading settings and an app icon.

## Build and run

You need macOS 15 or later on Apple silicon, the Xcode command line tools, Node, and [Blood](https://github.com/anomalyco/blood) 0.0.25 (set in `workspace.blood`). Release builds also need LLVM: `brew install llvm@20`.

Put a copy of the Starmap folder in `Starmap copy`. The app opens this copy, not the original. The tests start from a second one, `Test copy`, with the pages as they were on 27 December 2026. Git ignores both.

```sh
./build.sh
open "build/Starmap Wiki.app"
./test.sh
```

## Where things are

| Folder | What it holds |
|---|---|
| `core/` | The rules for reading, saving, moving, searching and backing up files, in Blood, with no interface code |
| `app/main.blood` | The window: sidebar, toolbar and the program itself |
| `app/web_view.m` | The web view, menus, Quick Look, thumbnails, text size and appearance, in Objective-C |
| `app/organize.m` | The dialogs for new, renamed, moved and deleted pages, and pictures from outside |
| `app/testing.m` | Drives the real window with clicks and keys, for the tests |
| `editor/` | Everything inside the web view: the Milkdown editor, the picture grid and viewer, the lists, search, and their styles |
| `tests/` | The steps and expected answers of the tests in the real window |

`test.sh` opens the app's window several times, for about two minutes in all. Leave the mouse and keyboard alone while it runs. `./test.sh organizing` runs only that one test in the window.

`editor/src/keep.js` keeps edits small: a block that was not edited keeps its original text, byte for byte. `editor/src/document.js` decides when to save and what to do when another app changes the same page, and `core/pages.blood` does the writing. `core/organize.blood` updates the links when a page moves.

Backups are in `~/Library/Application Support/Starmap Wiki/Backups`, in one folder per day.
