# Starmap Wiki

A small Mac app for reading and editing the Starmap folder: linked Markdown pages with their pictures, plans and Blender files. [SPEC.md](SPEC.md) describes what it should do.

**Status:** milestone 2, safe editing. Pages can be read and edited, and are saved automatically. Creating, renaming and searching come with milestone 3.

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
| `core/` | The rules for reading, saving and backing up files, in Blood, with no interface code |
| `app/main.blood` | The window: sidebar, toolbar and the program itself |
| `app/web_view.m` | The web view, menus, Quick Look and thumbnails, in Objective-C |
| `app/testing.m` | Drives the real window with clicks and keys, for the tests |
| `editor/` | Everything inside the web view: the Milkdown editor, the picture grid and viewer, the lists, and their styles |
| `tests/` | The steps and expected answers of the reader and editing tests |

`test.sh` opens the app's window for about 45 seconds. Leave the mouse and keyboard alone while it runs.

`editor/src/keep.js` keeps edits small: a block that was not edited keeps its original text, byte for byte. `editor/src/document.js` decides when to save and what to do when another app changes the same page, and `core/pages.blood` does the writing.

Backups are in `~/Library/Application Support/Starmap Wiki/Backups`, in one folder per day.
