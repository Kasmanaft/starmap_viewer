# Starmap Wiki: initial specification

Version 0.4, 27 December 2026. "Starmap Wiki" is a working title. Changes since 0.1: the app is written in Blood instead of Swift, with Blood's own interface library (section 6), and milestones 0 to 4 have results (section 8). Leo asked for two controls in the toolbar: text size, and light or dark (section 5).

## 1. What we are building

A small, native-looking Mac app for reading and editing the Starmap project: linked pages about ships and technology, with their pictures, plans and Blender files.

The app is a window onto an ordinary folder, `~/Documents/Starmap`. There is no database. Leo reads and edits the pages in the app, and AI agents read and edit the same files directly. If the app disappears, the folder is still a complete, readable project.

**One user, one Mac, one folder.**

### Status of the decisions

| Decided by Leo | Proposed here, can be changed |
|---|---|
| Our own app, not an existing one | |
| Written in Blood, with Blood's own interface library | |
| Clean Mac look | Every specific layout and type choice in section 5 |
| Edit pages as they look (WYSIWYG first) | Milkdown as the editor library |
| Pages are Markdown files in a folder | The `Pages` and `Reference` folder names |
| Proofreading and a picture viewer | Which proofreading tool |
| Reference and rendered pictures kept apart | How they are kept apart |
| Blender files easy to find and open | Preview pictures for them |
| Works as a knowledge base for agents | `AGENTS.md` and its contents |

### What Leo tried first

| App | Problem |
|---|---|
| Obsidian | Did not like it |
| Eigma | Quizzes attached to every page |
| Notion | Looks ugly |

Appearance is therefore a requirement, not a finishing touch. When a feature and a calm window conflict, choose the calm window.

## 2. The folder

### What exists today

Checked on 27 December 2026.

```
~/Documents/Starmap/
├── Models/      7 .blend files, 0.4 to 23 MB
├── Pictures/    28 PNG files, up to 2.7 MB, in 6 topic folders
│   ├── Cargo ship/            3
│   ├── Constructor ship/      1
│   ├── Containers and base/   7
│   ├── Scout/                10
│   ├── Shuttle/               4
│   └── Star gate/             3
├── Plans/       4 self-contained .html files
└── 2026-12-27/  empty, ignore it
```

There are **no Markdown pages yet**. The seven documents currently live in Leo's Claude project and in Notion (see section 9).

### What we add

```
├── Pages/
│   ├── Home.md
│   ├── Ships/        Constructor ship, Pole cargo ship, Two-crew lander
│   └── Technology/   Star gates, Featherdrive, Antigravity plate, Containers
├── Reference/        pictures that inspire Starmap, in any subfolders
├── Models/Previews/  one PNG per .blend file
├── AGENTS.md         rules for AI agents
└── CLAUDE.md         one line: @AGENTS.md
```

`Pictures` keeps its name and structure and holds everything we rendered. `Reference` holds everything from elsewhere. No existing file moves.

### File rules

- **The file name is the page title.** `Star gates.md` is shown as "Star gates". The first `# heading` matches it, and the app does not show the title twice.
- **Links are standard relative Markdown,** with spaces written as `%20`:
  - Page: `[Star gates](../Technology/Star%20gates.md)`
  - Picture: `![Scout in flight](../../Pictures/Scout/scout-in-flight.png)`
  - Model: `[Blender file](../../Models/scout-ship.blend)`
  - Plan: `[Scout plans](../../Plans/scout-plans.html)`
- **No `[[wiki links]]` in the files.** Typing `[[` in the editor is only a shortcut for inserting a standard link.
- **Supported Markdown:** headings, paragraphs, bold, italic, inline code, code blocks, links, pictures, bullet and numbered lists (nested), checkboxes, tables, quotes and dividers.
- **Anything the editor does not understand is preserved as it is,** including front matter and HTML.
- Only `Pages`, `Pictures`, `Reference`, `Models` and `Plans` appear in the app. Ignore everything else, plus hidden files, `.DS_Store` and `.blend1` backups.

## 3. Features for version 1

### Pages

- Open, edit, create, rename and move pages, and move pages to the Trash.
- Edit directly in the formatted page. There is no preview mode and no split view.
- Type Markdown shortcuts (`## `, `- `, `**bold**`) or use the Format menu. Selecting text shows a small format bar with H1 to H4, bold, italic, strikethrough, quotes and links. Leo doesn't need code, so that is only in the Format menu. A right click offers the paragraph styles, also on an empty line.
- A quote can have an author, a web address, or both. They are written as its last line, `> — [Author](https://example.com)`, because Markdown has no field for them.
- Tables are edited in place: move with Tab, and add or remove rows and columns.
- Click a link to open it. Links to missing pages look different and offer to create the page.
- Drag a picture from the app or Finder into a page. A picture from outside the Starmap folder is copied into `Reference` first.
- Renaming or moving a page updates every link to it.
- "Linked from" lists the pages that link to this one.
- "Show Markdown Source" in the View menu, for the rare time it is needed. The source can be read and copied, but not edited.
- "Edit Caption…" changes the text below a picture. It is in the Format menu and in the menu of a right click.

### Pictures

- Two sections, **Rendered** (`Pictures`) and **Reference** (`Reference`), grouped by subfolder.
- A grid of thumbnails with whole pictures, not cropped squares.
- Open one to see it large: fit to window, zoom with a pinch, and use the arrow keys to move through the group.
- Space opens Quick Look, as in Finder.
- Shows the name, size in pixels and the pages that use the picture. Actions: Show in Finder, Copy Markdown Link.

### Models

- A list with preview, name, size, date changed and the pages that link to it.
- Double-click opens the file in Blender.
- **Previews need our own pictures.** All seven `.blend` files store the same generic 128 × 128 placeholder icon instead of a view of the model, so Quick Look and Finder previews are useless here. The app shows `Models/Previews/<name>.png`, or a plain file icon if there is none.
- "Set Preview Picture…" lets Leo choose any picture and copies it there. Section 9 lists starting previews.
- The app never writes to a `.blend` file.

### Plans

- Opens the `.html` files inside the app. They work offline. Three support dark mode, and `planet-star-map.html` contains a script.
- Block network access for this view.

### Search

- One search field for page titles, page text and file names, with results grouped by type.
- Quick Open (⌘O): type part of a name, press Return.
- Find in page (⌘F).
- Plain text search in memory is enough. No embeddings and no index files.

### Proofreading

- The Mac's own spelling and grammar checking, on by default, with its usual underlines and right-click corrections.
- On Macs with Apple Intelligence, Writing Tools (including Proofread) works in the editor.
- Default language is **Canadian English**. The pages use "colour" and "armoured", but also "pressurized".
- Starmap words (Featherdrive and others) can be learned with the standard Learn Spelling command.
- Later, if the Mac's grammar checking is too weak: add a panel using Harper (`harper.js`), which runs offline.

### Working beside agents

- Watch the folder. When a file changes outside the app, update the window without losing the scroll position.
- If the open page has unsaved edits when it changes on disk, never overwrite either version. Show a quiet bar: "This page was changed by another app", with **Keep Mine**, **Use Theirs** and **Compare**.

## 4. Protecting the files

These rules outrank every feature.

1. **Opening a page never changes it.** The file is written only after a real edit.
2. **A small edit makes a small change.** Fixing one word must not reformat tables, lists or spacing elsewhere. A `diff` should show only the edited block.
3. **Saving is automatic,** about one second after typing stops, and when switching pages or quitting. Write to a temporary file, then replace the original.
4. **Check before writing** that the file on disk is still the version that was opened.
5. **Keep backups.** Before the first change to a page each day, copy it to `~/Library/Application Support/Starmap Wiki/Backups`. Keep 30 days.
6. **Deleting means moving to the Trash.**
7. **No network access,** apart from opening an external link in the browser.

## 5. Design

**Reference point:** Apple Notes and Finder on current macOS. It should look as if it came with the Mac.

Blood draws the sidebar and the toolbar itself, so they are not Apple's own controls. They use the system font, SF Symbols, the accent colour and the real translucent sidebar material. Where a drawn control still looks or behaves differently from Finder, fix that before adding features.

```
┌──────────────┬──────────────────────────────────────────────┐
│ ● ● ●        │ ‹ ›   Star gates                     ⌕   ◨   │
│              ├──────────────────────────────────────────────┤
│ Home         │                                              │
│              │      Star gates                              │
│ Ships        │                                              │
│   Construct… │      Reference for the gates that connect    │
│   Pole cargo…│      Starmap stars…                          │
│   Two-crew…  │                                              │
│ Technology   │      ┌────────────────────────────────┐      │
│   Star gates │      │                                │      │
│   Featherdr… │      │            picture             │      │
│   …          │      │                                │      │
│              │      └────────────────────────────────┘      │
│ Library      │      The 16-container ship at the gate       │
│   Rendered   │                                              │
│   Reference  │      Size                                    │
│   Models     │      Part ........................ Size      │
│   Plans      │      Opening ..................... 35 m      │
└──────────────┴──────────────────────────────────────────────┘
```

### Window

- Two columns: sidebar and content. The sidebar uses the standard Mac translucent material and can be hidden.
- An optional inspector on the right, **closed by default**: page outline, "Linked from", and the models and plans used on the page.
- The toolbar holds only back, forward, title, search, text size, light or dark, and the inspector button. Everything else lives in the menus.
- Text size has seven steps, from 85 % to 200 %. It also makes the sidebar a little larger. The page stays at the same place while its size changes.
- Remember the window size and place, last page, scroll position, and whether the sidebar and the inspector are open.

### Page

- System font (San Francisco). Body about 15 pt with line height about 1.55. Text column no wider than about 700 pt.
- Hierarchy comes from size, weight and space, not from colour or lines.
- Pictures fill the text column, with slightly rounded corners and the alt text as a small grey caption. Click to open the viewer.
- Tables: thin horizontal lines only, a quiet header row, and digits that line up (`tabular-nums`). Wide tables scroll inside their own area.
- Light and dark mode follow the system. One button switches to the opposite, and once more switches back. Use system colours and the user's accent colour.

### Avoid

- Emoji or coloured icons for pages. Use plain SF Symbols in the sidebar, or none.
- Dashboards, cards, gradients, banners, badges and welcome screens.
- Hover handles and "+" buttons beside every paragraph.
- Text that explains the interface. Use standard Mac names for commands.

### Keyboard

| Keys | Action |
|---|---|
| ⌘N | New page |
| ⌘O | Quick Open |
| ⌘F / ⇧⌘F | Find in page / search everything |
| ⌘G / ⇧⌘G | Find next / find previous |
| ⌘+ / ⌘− / ⌘0 | Larger, smaller or normal text |
| ⌘[ / ⌘] | Back / forward |
| ⌘K | Add link |
| ⌃⌘S / ⌥⌘I | Show or hide the sidebar / the inspector |
| ⌥⌘↓ / ⌥⌘↑ | Next / previous in the sidebar |
| ⌥⌘U | Show or hide the Markdown source |
| Space | Quick Look for a selected picture, model or plan |

Every action is also in the menu bar. Support VoiceOver labels, full keyboard navigation and Reduce Motion.

## 6. Technical design

| Part | Choice | Reason |
|---|---|---|
| App | **Blood** 0.0.25, with its `ui` library for the window, sidebar and toolbar | Leo wants to use it |
| Mac features | A few small Objective-C files | Blood's library has no web view, Quick Look or custom menus |
| Editor | A ProseMirror-based editor in a `WKWebView`, bundled with the app | Good WYSIWYG tables and lists are very hard to build natively |
| Editor library | **Milkdown** | Won the test in milestone 0 |
| Files | Blood's `std.sys.Fs`, and its `watch` library for changes made outside the app | No database |
| Target | Apple silicon, macOS 15 or later | Leo's Mac has Apple silicon and macOS 27 |
| Distribution | Built locally and signed to run on this Mac. No App Store, no sandbox | Personal tool |

**Blood is young.** Version 0.0.25 is an early preview and later versions may not run this code, so `workspace.blood` names the exact version. Upgrade on purpose, and run every test afterwards. The file rules and the editor don't depend on Blood's interface library, so the window can be replaced without losing them.

**Structure:** keep file handling, link handling and search in a separate Blood package (`core`) with no interface code, so they can be tested alone. The editor knows nothing about files: Blood sends it Markdown, and it sends back changed Markdown.

**Pictures in the editor:** serve them through a custom URL scheme limited to the Starmap folder. Do not give the web view general file access.

**Keeping edits small (rule 2):** Milkdown reformats the whole file when saving. So the app keeps the original source text of each top-level block and rewrites only the blocks that changed. In a table, it rewrites only the rows that changed.

## 7. For agents: `AGENTS.md`

Create this file in the Starmap folder. Starting text:

```markdown
# Starmap knowledge base

Start with Pages/Home.md. Each ship and technology has one page in Pages/.

- "Decided" sections are fixed. Do not change them unless Leo asks.
- "Proposed" sections can change. Mark new ideas as proposed.
- "Still open" lists unanswered questions as checkboxes.
- When a number changes, search all pages and update it everywhere.
- Link with relative Markdown links. Write spaces as %20.
- Pictures/ holds our renders. Files ending in -approved.png show the
  approved look. Reference/ holds pictures from elsewhere.
- Never edit a .blend file without being asked.
- Keep the existing formatting. Change only what the task needs.
- Use Canadian spelling, short sentences and metric units.
```

## 8. Milestones

**Work on a copy of the Starmap folder.** Never develop against the originals. Only the installed app opens the real folder.

### 0. Prove the risky parts

Build throwaway tests, then report the results to Leo before continuing.

- Load all seven pages in the editor, change one word in each and save. **Pass:** `diff` shows only the edited block.
- Check that spelling, grammar and Writing Tools work inside the web view.
- Check that a picture displays through the custom URL scheme.

**Results, 27 December 2026: passed, with one thing left to try by hand.**

| Check | Result |
|---|---|
| Change one word in every block of all eight pages, one at a time | 245 edits. Each changed exactly one line |
| Save one edit per page | `diff` shows one changed line per page |
| Open a page and save it without editing | The file stays identical |
| Save after another program changed the file | Refused, as it should be |
| Pictures through the custom URL scheme | Work |
| Spelling and grammar | Both underlines appear while typing |
| Writing Tools | Switched on, but not tried by hand yet |
| A web view inside Blood's own window | Works, also when the sidebar is hidden and in light and dark mode |

Milkdown and Tiptap did equally well on the real pages. On a page with raw HTML and a footnote, Tiptap lost the HTML and damaged the footnote. Milkdown kept both.

An edited block takes on Milkdown's style: an uneven list, for example, becomes even once a word in it changes.

### 1. A beautiful reader

Sidebar, pages, links, back and forward, pictures, models, plans, light and dark mode. No editing.

**Pass:** Leo looks at Home, Pole cargo ship and the picture grid, and likes them. Stop here for his feedback before building the editor into the app.

**Results, 27 December 2026: passed. Leo likes how it looks.**

- A click selects a picture, model or plan. A double click or Return opens it, and Space opens Quick Look, as in Finder. A picture inside a page opens with one click.
- "Copy Markdown Link" writes the link for a page inside one of the groups, such as `Pages/Ships`. In `Home.md` it needs one `../` less. Since milestone 3, the app corrects that when a link is pasted.
- A picture from the web is shown as a link, because the app has no network access.
- Plans run in a closed frame. A test confirms that a script in a plan can't reach the network, the files, the app or the save command.
- `Pages`, `Models/Previews` and an empty `Reference` folder exist only in the working copy so far.
- Not tried by hand yet: the pinch zoom in the picture viewer and the two-finger swipe for back and forward.

### 2. Safe editing

Editing, autosave, backups, folder watching and the changed-by-another-app bar.

**Pass:** automated tests cover every rule in section 4. An agent can edit a page while the app is open, and nothing is lost.

**Results, 27 December 2026: passed. Leo says editing feels right.** Rule 6 (the Trash) is tested in milestone 3.

- In the hardest test, an agent changes a page 20 times in about 1.5 seconds while someone types in it. Both versions are kept.
- The version that is not chosen, with **Keep Mine** or **Use Theirs**, goes into that day's backup folder with the time in its name.
- Without unsaved edits, a page changed by another app simply updates. The scroll position and the cursor stay.
- Leaving a page while its question is still open keeps the text in memory. When quitting, a standard Mac dialog asks again.
- If saving fails, the bar says "This page couldn't be saved" and offers **Try Again**.
- A page that could not be written back exactly as it was can only be read.
- Finder tags and the creation date of a page stay.
- One gap remains: another app that has the file open at the very moment of saving, and writes a moment later, writes into the old version. This is very unlikely, and accepted.
- The caption of a picture can't be edited in the page yet.

### 3. Organizing

Create, rename, move, Trash, link updates, `[[` shortcut, dragging pictures, preview pictures, search and Quick Open.

**Pass:** renaming "Star gates" updates every link to it, and all links still work.

**Results, 27 December 2026: passed. Leo says it feels right.** All 5 links to "Star gates" follow it, and all 76 links in the pages still work. The same is true after moving it to a new group and back.

- Renaming changes the file name, the links, and the title of the page and the text of a link where they were the same as the old name. Each page is backed up first, as with any other change.
- If an agent changes a page during a rename, the links that it adds are updated too.
- A page with an open question ("This page was changed by another app") has to be answered before anything moves.
- Going back to a page that was renamed opens it under its new name.
- Home can't be renamed, moved or deleted, because the app always opens with it.
- The Trash asks first only if other pages link to the page. Only pages can be deleted in the app, not pictures or models.
- A picture from outside is copied into `Reference` under its own name. The same picture is copied only once, and another picture with the same name gets a number.
- The preview picture that is replaced goes into the backups.
- A group is a folder inside `Pages`. When the last page leaves a group, the empty folder stays on disk, but the app doesn't show it.
- A picture can be dragged in from Finder. The app has one window, so a picture from its own grid can't be dragged into a page. Use Copy Markdown Link and paste, or type `[[` and its name.

### 4. Finishing

Proofreading settings, inspector, keyboard, VoiceOver, app icon, and installing to Applications.

**Pass:** opens to the last page in under a second and stays smooth with 100 pages and 500 pictures.

**Results, 27 December 2026: passed. Leo says it feels right.** The app is installed in Applications and opens the real folder.

| With 100 pages and 500 pictures | Measured |
|---|---|
| From the start to the last page, scrolled to its old place | 0.7 to 0.8 s |
| Another page | 0.2 s |
| The grid of all pictures | 0.1 s |
| Pictures in view after a jump far down the grid | 0.8 to 0.9 s |
| Search | 0.15 s |
| A frame while scrolling the grid, 95 of 100 | 18 ms |

- The inspector shows the outline, "Linked From", and the models and plans used on the page. In a list, it shows where the selected file is used. A click opens the file or scrolls to the heading. The window can't get narrower than 860 points while it is open.
- Spelling and Grammar in the Edit menu has the Mac's own commands. Its Language menu offers Canadian, British and U.S. English, the other languages of this Mac, and Automatic by Language. The first word typed after a start takes about 0.1 s longer, because the Mac starts its spelling checker then.
- As in other Mac apps, text is checked where it is edited. Check Document Now goes through the rest.
- After `---` or Divider, the cursor is on a new line below the divider.
- VoiceOver finds a name for every button, and hears which entry in the sidebar is open. A test reads these names. Nobody has listened to a whole page with VoiceOver yet.
- Nothing in the app moves on its own, so Reduce Motion needs no changes.
- The icon is drawn by `app/icon.swift`.
- Moving to the real folder only added files: the 8 pages, `Reference`, the 7 model previews, the 9 approved pictures, `AGENTS.md` and `CLAUDE.md`. The 42 files that were there before are unchanged, and all 76 links work.
- macOS asks once whether the app may use the Documents folder. It can ask again after a new build, because the app is only signed for this Mac.

## 9. Bringing in the content

### Pages

Export the seven documents from the Claude project (`claude/*.md`) into `Pages`. That is a separate step from building the app, but milestone 0 needs them.

- Turn each "Related documents" list into real links.
- Replace Krea links with the local pictures below.
- Replace the names of Blender files with links to `Models`.
- Turn "Still open" items into checkboxes.
- Write `Home.md`: a short introduction, plus links to every page.
- Afterwards, `Pages` is the main copy. The Notion and Claude project copies become backups.

### Approved pictures to download from Krea

These nine are not in the folder yet. Base address: `https://app-uploads.krea.ai/public/`

| Save in `Pictures/` as | Address ending |
|---|---|
| `Constructor ship/constructor-ship-coasting-approved.png` | `fa039999-03eb-4428-8cd1-18295cc52f34-3839b0e0999a0a8bb7e76e629007d461-image.png` |
| `Star gate/constructor-ship-building-gate-approved.png` | `18dc6c6d-2b76-4ee1-8d39-01ba1e21e5cc-5beb0fb1c0775937eea5d3da7015db91-image.png` |
| `Star gate/cargo-ship-at-gate-approved.png` | `8275510e-ff38-4959-be7f-2407e88604aa-97649820527cc609c93fe4239cdea419-image.png` |
| `Star gate/xl-cargo-ship-at-gate-approved.png` | `8309ffed-8737-4cae-aefc-7f1377d55533-b7fe59dd1ed02f5921c058b464ddd0c0-image.png` |
| `Shuttle/shuttle-ross-128-b-approved.png` | `10acdf06-9c5a-487b-88d0-05a5d6a9ac13-81d78c123622f5acdc894a5264aaa87a-image.png` |
| `Containers and base/container-pressurized-approved.png` | `a50a8aef-d0f4-4673-a00a-662f5a697b24-4bca25f8aef692c36fbf80ebbe00f109-image.png` |
| `Containers and base/container-shelter-approved.png` | `96db1f01-2433-45dd-bb34-05a0eae4a24b-1179f4dbf51d0a360300ebd0884fde14-image.png` |
| `Containers and base/container-unpressurized-approved.png` | `87bdffa1-a57b-4ea0-8a06-96aafbc6fc4c-bfc359718a10027affa31c539d6e0575-image.png` |
| `Containers and base/base-ross-128-b-approved.png` | `0be07ac7-7778-4d4b-96ca-1da11baed302-9e96aefd29d728acc4d27dd693c68362-image.png` |

Do not import the old grey scout picture. The scout has no approved picture yet, but ten current renders are in `Pictures/Scout`.

### Starting previews for the models

Matched by file name, so check them by eye.

| Model | Copy from `Pictures/` |
|---|---|
| `cargo-ship-and-star-gate` | `Star gate/cargo-ship-at-gate-layout.png` |
| `cargo-shuttle` | `Shuttle/shuttle-in-flight.png` |
| `constructor-ship` | `Constructor ship/constructor-ship-in-flight.png` |
| `container-connector` | `Containers and base/connector-closeup.png` |
| `scout-ship` | `Scout/scout-in-flight.png` |
| `scout-ship-realistic` | `Scout/scout-realistic-nose.png` |
| `xl-cargo-ship` | `Cargo ship/xl-cargo-ship-side-view.png` |

## 10. Not in version 1

Accounts, syncing, sharing, iPhone or iPad, Windows, plugins, themes, comments, tags, graph view, a built-in AI chat, 3D viewing of models, picture editing, and several projects at once.

## 11. Questions for Leo

Work can start with the defaults.

| Question | Default |
|---|---|
| App name? | Starmap Wiki |
| Is it fine that `Pictures` means "rendered" and a new `Reference` folder holds the rest? | Yes |
| Should the Starmap folder use Git for full history? | No, daily backups only |
| Are the "layout" pictures worth keeping beside the approved ones? | Keep everything |
