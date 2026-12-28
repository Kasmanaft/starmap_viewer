# Starmap Wiki

A small Mac app for reading and editing the Starmap folder: linked Markdown pages with their pictures, plans and Blender files. [SPEC.md](SPEC.md) describes what it should do.

**Status:** milestone 1, the reader. Pages, links, pictures, models and plans work. Editing is switched off until milestone 2.

## Build and run

You need macOS 15 or later on Apple silicon, the Xcode command line tools, Node, and [Blood](https://github.com/anomalyco/blood) 0.0.25 (set in `workspace.blood`). Release builds also need LLVM: `brew install llvm@20`.

Put a copy of the Starmap folder in `Starmap copy`. The app is not allowed near the original until milestone 2 passes, and Git ignores the copy.

```sh
./build.sh
open "build/Starmap Wiki.app"
./test.sh
```

## Where things are

| Folder | What it holds |
|---|---|
| `core/` | The rules for reading and saving files, in Blood, with no interface code |
| `app/main.blood` | The window: sidebar, toolbar and the program itself |
| `app/web_view.m` | The web view, menus, Quick Look and thumbnails, in Objective-C |
| `app/testing.m` | Drives the real window with clicks and keys, for the tests |
| `editor/` | Everything inside the web view: the Milkdown editor, the picture grid and viewer, the lists, and their styles |
| `tests/` | The steps and expected answers of the reader test |

`test.sh` opens the app's window for about half a minute. Leave the mouse and keyboard alone while it runs.

`editor/src/keep.js` keeps edits small: a block that was not edited keeps its original text, byte for byte.
