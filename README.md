# Starmap Wiki

A small Mac app for a folder of linked Markdown pages with their pictures, plans and Blender files. There is no database and no account: you edit the pages in the app, and any other app or AI agent can edit the same files.

It was made for Starmap, an imaginary world of ships and star gates, but it opens any folder with the same layout. It is written in [Blood](https://github.com/anomalyco/blood), with [Milkdown](https://milkdown.dev) as the editor.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/page-dark.webp">
  <img src="docs/page.webp" alt="A page about a cargo ship, with a sidebar of pages on the left">
</picture>

## How to use it

### 1. Make a folder

```sh
mkdir -p ~/Starmap/{Pages,Pictures,Reference,Models/Previews,Plans}
echo "# Home" > ~/Starmap/Pages/Home.md
```

| Folder | What goes in |
|---|---|
| `Pages` | Markdown files. The file name is the title, and a subfolder is a group in the sidebar. |
| `Pictures`, `Reference` | Your own renders, and pictures from elsewhere |
| `Models` | `.blend` files. `Models/Previews/ship.png` is the preview of `ship.blend`. |
| `Plans` | HTML files, shown without network access |

### 2. Install the app

You need macOS 15 or later on Apple silicon, the Xcode command line tools, Node, [Blood](https://github.com/anomalyco/blood) 0.0.26 and LLVM 20 (`brew install llvm@20`).

```sh
git clone https://github.com/kasmanaft/starmap_viewer.git
cd starmap_viewer
./build.sh ~/Starmap
```

This builds the app for your folder and moves it to Applications. It replaces a Starmap Wiki that is already there, so quit that one first.

### 3. Write

Click in a page and type. It is saved by itself. Select text for headings, bold, quotes and links, or type Markdown such as `## ` and `- `.

Type `[[` and part of a name to link to a page, picture, model or plan, or to make a new page. The file gets an ordinary Markdown link. You can also drag a picture in from Finder.

![A list of pages and pictures to link to, below the typed text](docs/link.webp)

### 4. Look around

**Rendered** and **Reference** show all pictures. Double-click one to see it large, or press Space for Quick Look.

![A grid of rendered pictures, grouped by folder](docs/pictures.webp)

**Models** opens files in Blender with a double click. The inspector (⌥⌘I) shows where a file is used. For a page, it shows the outline and the page's models and plans.

![A list of Blender files, with the inspector on the right](docs/models.webp)

### 5. Keep notes in the scratchpad

The scratchpad (⇧⌘N, or the pencil in the toolbar) is a small window that stays in front of other apps, for text that isn't a page yet. It is saved by itself and stays until you clear it, also after a restart.

- **Copy** puts everything on the clipboard as Markdown, for example for Claude. Links count from your folder, so an agent can follow them.
- **Save as Page…** asks for a name and a group, makes the page and empties the scratchpad.
- **Clear** empties it. Undo brings the text back, and a copy goes to the backups.

<img src="docs/scratchpad.webp" width="480" alt="The scratchpad: a small window with a few notes, and the buttons Clear, Save as Page and Copy">

### 6. Find and organize

Search everything with ⇧⌘F, or open a file by its name with ⌘O. Right-click a page to rename it, move it or put it in the Trash. Links to it are updated when its name or group changes.

![Search results with the matching lines from each page](docs/search.webp)

| Keys | Action |
|---|---|
| ⌘N | New page |
| ⇧⌘N | Scratchpad |
| ⌘O | Open by name |
| ⌘F / ⇧⌘F | Find in this page / in everything |
| ⌘K | Add a link |
| ⌘+ / ⌘− / ⌘0 | Larger, smaller or normal text |
| ⌘[ / ⌘] | Back / forward |
| ⌥⌘↓ / ⌥⌘↑ | Next / previous in the sidebar |
| ⌃⌘S / ⌥⌘I | Sidebar / inspector |
| ⌥⌘U | Markdown source |

### Your files

- Opening a page never changes it, and a small edit changes only the lines you edited.
- Before the first change to a page each day, a backup goes to `~/Library/Application Support/Starmap Wiki/Backups`. Backups are kept for 30 days.
- If another app changes a page while you are editing it, you choose which version to keep.
- The app uses no network. Links to websites open in your browser.

## For developers

[SPEC.md](SPEC.md) describes what the app should do and why. This is a personal project, built with Claude Code.

| Folder | What it holds |
|---|---|
| `core/` | The rules for reading, saving, moving, searching and backing up files, in Blood, with no interface code |
| `app/main.blood` | The window: sidebar, toolbar and the program itself |
| `app/web_view.m` | The web view, menus, Quick Look and thumbnails, in Objective-C |
| `app/settings.m` | What the app remembers: window, last page, text size, appearance, inspector, and the language for spelling |
| `app/organize.m` | The dialogs for new, renamed, moved and deleted pages, and pictures from outside |
| `app/scratchpad.m` | The scratchpad window |
| `app/testing.m` | Drives the real window with clicks and keys, for the tests |
| `app/icon.swift` | Draws the app icon |
| `editor/` | Everything inside the web view: the Milkdown editor, the picture grid and viewer, the lists, search, what the inspector shows, and their styles |
| `tests/` | The steps and expected answers of the tests in the real window, and the speed test with 100 pages and 500 pictures |

`editor/src/keep.js` keeps edits small: a block that was not edited keeps its original text, byte for byte. `editor/src/document.js` decides when to save and what to do when another app changes the same page, and `core/pages.blood` does the writing. `core/organize.blood` updates the links when a page moves. `core/scratchpad.blood` keeps the scratchpad's text in `~/Library/Application Support/Starmap Wiki/Scratchpad.md`, outside the Starmap folder.

**A separate app for development:** `./build.sh` without a folder makes `build/Starmap Wiki.app` for a folder named `Starmap copy` in the project. It has its own settings, and its backups are in `build/Backups`.

**Tests:** `blood test` checks the rules in `core/`. `./test.sh` also tests the real window, but it needs the original Starmap folder as `Test copy`, which is not in this repository. It takes about four minutes, and the mouse and keyboard have to be left alone meanwhile. `./test.sh organizing` runs only that test in the window.

## License

The code is under the [MIT License](LICENSE). The Starmap texts and pictures in the screenshots and tests are not covered by it.
