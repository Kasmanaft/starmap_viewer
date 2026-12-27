# Starmap Wiki

A small Mac app for reading and editing the Starmap folder: linked Markdown pages with their pictures, plans and Blender files. [SPEC.md](SPEC.md) describes what it should do.

**Status:** milestone 0 is done. The app shows the pages, but links don't open yet and editing is switched off.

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
| `app/web_view.m` | The web view that shows the page, in Objective-C |
| `editor/` | The page inside the web view: the Milkdown editor and its styles |

`editor/src/keep.js` keeps edits small: a block that was not edited keeps its original text, byte for byte.
