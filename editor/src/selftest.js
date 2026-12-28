// Milestone 0: opens every page, changes one word in every block and checks what a save would change.
import { open } from './milkdown.js'
import { undo } from '@milkdown/kit/prose/history'

const PAGES = ['Home', 'Ships/Constructor ship', 'Ships/Pole cargo ship', 'Ships/Two-crew lander', 'Technology/Star gates', 'Technology/Featherdrive', 'Technology/Antigravity plate', 'Technology/Containers']

// Uneven on purpose, with things the editor cannot edit.
const MESSY = `---
title:   "Messy"
---
# Messy

*  uneven bullet
*  another
    - nested   item with words

1) first thing
2) second thing

| Part | Size |
|:--|--:|
| Opening   | 35 m |
| Ring | 7 m \\| 8 m |

<div class="keep">raw   HTML</div>

Some <kbd>inline</kbd> words, a footnote[^1] and a line break.\x20\x20
Second line with \\*stars\\* and snake_case_name.

- [ ] Still open
- [x] Done already

> A quote
  that continues

Setext heading
--------------

\`\`\`js
const   code = 1
\`\`\`

* * *

[^1]: The footnote text.


Last paragraph after two blank lines.
`
// Files that need special care, by name.
const SPECIAL = {
  Messy: MESSY,
  Windows: MESSY.replace(/\n/g, '\r\n'),
  Definitions: '\uFEFF# Links\n\nSee [the gate][gate] here.\n\n[gate]: Star%20gates.md "Gate"\n\nThe middle paragraph.\n\n[scout]: Scout.md\n\nAnother paragraph with [a scout][scout].\n\n[last]: Last.md\n',
  Empty: '',
}
const url = page => '/Pages/' + page.split('/').map(encodeURIComponent).join('/') + '.md'
const root = document.querySelector('main')

/** Lines that differ, after removing the shared start and end. */
function changed(a, b) {
  const x = a.split('\n'), y = b.split('\n')
  let s = 0, e = 0
  while (s < x.length && s < y.length && x[s] === y[s]) s++
  while (e < x.length - s && e < y.length - s && x[x.length - 1 - e] === y[y.length - 1 - e]) e++
  let n = Math.abs(x.length - y.length)
  if (n === 0) { for (let i = s; i < x.length - e; i++) if (x[i] !== y[i]) n++ } else n = Math.max(x.length, y.length) - s - e
  return { lines: n, first: s, before: x.slice(s, x.length - e), after: y.slice(s, y.length - e) }
}

/** The position of the first plain word inside every top-level block. */
function words(doc) {
  const found = []
  doc.forEach((block, offset, index) => {
    let hit
    block.descendants((node, pos) => {
      if (hit || !node.isText || node.marks.some(m => /link|code/i.test(m.type.name))) return !hit
      const m = /[A-Za-z]{4,}/.exec(node.text)
      if (m) hit = { index, type: block.type.name, from: offset + 1 + pos + m.index, word: m[0] }
    })
    if (hit) found.push(hit)
  })
  return found
}

export async function selftest() {
  const report = { pages: {}, edits: 0, oneLine: 0, more: [], failed: [] }
  for (const page of [...PAGES, ...Object.keys(SPECIAL)]) {
    const special = page in SPECIAL
    const source = special ? SPECIAL[page] : await (await fetch(url(page))).text()
    let editor
    try { editor = await open(root, source) } catch (e) { report.failed.push(`${page}: ${e.message}`); root.replaceChildren(); continue }
    await new Promise(r => setTimeout(r, 30))
    const { view } = editor
    const loaded = view.state
    const p = report.pages[page] = { special, editable: editor.editable, blocks: loaded.doc.childCount, untouchedIsIdentical: editor.markdown() === source, reformattedWithoutKeeping: changed(source, editor.plain()).lines }
    if (page === 'Empty') {
      view.dispatch(view.state.tr.insertText('First words', 1))
      p.typed = editor.markdown()
      view.updateState(loaded)
      editor.close(); root.replaceChildren(); continue
    }
    // The special lines that must survive every edit.
    const kept = text => (source.includes('\r\n') ? !/[^\r]\n/.test(text) : !text.includes('\r')) && [...source.matchAll(/^\[\w+\]: .*$/gm)].every(([line]) => text.includes(line)) && text.startsWith('\uFEFF') === source.startsWith('\uFEFF')
    p.kept = true
    const list = words(loaded.doc)
    p.wordsChanged = list.length
    for (const w of list) {
      view.dispatch(view.state.tr.insertText('Zebra', w.from, w.from + w.word.length))
      const c = changed(source, editor.markdown())
      p.kept &&= kept(editor.markdown())
      report.edits++
      if (c.lines === 1 && c.before[0].replace(w.word, 'Zebra') === c.after[0]) report.oneLine++
      else report.more.push({ page, type: w.type, lines: c.lines, before: c.before.slice(0, 3), after: c.after.slice(0, 3) })
      view.updateState(loaded)
    }
    // Adding, deleting and undoing.
    const { schema } = view.state
    const middle = Math.floor(loaded.doc.childCount / 2)
    let at = 0
    for (let i = 0; i < middle; i++) at += loaded.doc.child(i).nodeSize
    view.dispatch(view.state.tr.insert(at, schema.nodes.paragraph.create(null, schema.text('A new paragraph.'))))
    p.addedLines = changed(source, editor.markdown()).lines
    view.updateState(loaded)
    view.dispatch(view.state.tr.delete(at, at + loaded.doc.child(middle).nodeSize))
    const cut = changed(source, editor.markdown())
    p.deletedOnly = cut.after.length <= 1 && cut.before.length >= 1
    p.kept &&= kept(editor.markdown())
    view.updateState(loaded)
    view.dispatch(view.state.tr.insertText('Zebra', list[0].from, list[0].from + list[0].word.length))
    undo(view.state, view.dispatch)
    p.undoIsIdentical = editor.markdown() === source
    view.updateState(loaded)
    // Another app changes two places. The editor follows, and can still write the new file exactly.
    const newer = source.replace(list[0].word, 'Yak') + (source.includes('\r\n') ? '\r\nA new end.\r\n' : '\nA new end.\n')
    editor.update(newer)
    p.follows = editor.markdown() === newer && view.state.doc.lastChild.textContent === 'A new end.'
    editor.update(source)
    p.followsBack = editor.markdown() === source
    if (special) { editor.close(); root.replaceChildren(); continue }
    // One real save per page, through Blood.
    const w = list[Math.floor(list.length / 2)]
    view.dispatch(view.state.tr.insertText('Zebra', w.from, w.from + w.word.length))
    p.saved = await webkit.messageHandlers.write.postMessage({ how: 'save', path: decodeURIComponent(url(page)), opened: source, text: editor.markdown() })
    p.savedTwice = await webkit.messageHandlers.write.postMessage({ how: 'save', path: decodeURIComponent(url(page)), opened: source, text: source + 'x' })
    editor.close()
    root.replaceChildren()
  }
  return report
}
globalThis.wiki = { selftest }
