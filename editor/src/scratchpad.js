// The scratchpad window: the same editor for one text that isn't a page yet. The text stays until it
// is cleared or becomes a page.
import { openDocument } from './document.js'
import { formatBar } from './formatbar.js'
import { el } from './library.js'
import { groupOf, isPage, nameOf, resolve } from './links.js'
import { TAKEN, pathFor } from './organize.js'
import { findBar } from './search.js'

/** The same name as in core/scratchpad.blood. Links are written as in a page beside Home. */
const PATH = '/Pages/.Scratchpad.md'
const act = message => webkit.messageHandlers.act.postMessage(message)
const write = (how, path, text) => webkit.messageHandlers.write.postMessage({ how, path, text, opened: '' })
let files = [], doc = null
const find = path => files.find(f => f.path === path)
const visible = () => doc?.source.on ? null : doc?.editor
const bar = formatBar(visible), finder = findBar(visible)

const button = (name, label, run) => {
  const b = el('button', { type: 'button', class: name }, label)
  // The cursor stays in the text.
  b.addEventListener('mousedown', e => e.preventDefault())
  b.onclick = run
  return b
}
const copy = button('main', 'Copy', copyAll), keep = button('', 'Save as Page…', () => savePage()), empty = button('', 'Clear', () => clear())
const foot = el('footer', { role: 'toolbar', 'aria-label': 'Scratchpad' }, empty, keep, copy)
function look() {
  const none = !doc.editor.markdown().trim()
  for (const b of [copy, keep, empty]) b.disabled = none
  doc.source.draw()
}

async function loadFiles() {
  const reply = await fetch('/library.json')
  if (reply.ok) files = await reply.json()
}

async function load() {
  await loadFiles()
  const old = doc
  doc = await openDocument(PATH, { exists: to => !!find(to), files: () => files, bringIn: from => act({ do: 'take', from }), edited: () => setTimeout(look), gone: load, reopen: load, stays: true, name: 'The scratchpad' })
  old?.close()
  document.querySelector('main').replaceChildren(doc.node)
  document.body.append(foot)
  look()
}

let copied
async function copyAll() {
  await act({ do: 'copyText', text: doc.editor.markdown().trimEnd() })
  copy.textContent = 'Copied'
  clearTimeout(copied)
  copied = setTimeout(() => { copy.textContent = 'Copy' }, 1500)
}

/** Undo brings the text back. After the app was closed, there is still a copy in the backups. */
async function clear() {
  if (await write('aside', PATH, doc.editor.markdown())) { act({ do: 'ask', title: 'The scratchpad couldn’t be cleared', info: 'No copy could be made for the backups.' }); return }
  doc.editor.clear()
  await doc.save()
  doc.editor.view.focus()
}

/** The first line with text, as a name for a file. */
function suggestion() {
  let first = ''
  doc.editor.view.state.doc.descendants(node => { if (!first && node.isTextblock) first = node.textContent.trim(); return !first })
  return first.replace(/[/:]/g, ' ').replace(/^\.+/, '').replace(/\s+/g, ' ').slice(0, 60).trim()
}

async function savePage() {
  const groups = [...new Set(files.filter(f => isPage(f.path)).map(f => groupOf(f.path)).filter(Boolean))]
  let name = suggestion(), group = ''
  for (;;) {
    const answer = await act({ do: 'ask', title: 'Save as Page', ok: 'Save', name, groups, group })
    if (!answer) return
    ;({ name, group } = answer)
    const path = pathFor(group, name), unlock = doc.lock(), text = doc.editor.markdown()
    const result = await write('fill', path, text.endsWith('\n') ? text : text + '\n')
    if (!result) {
      doc.editor.clear()
      unlock()
      await doc.save()
      act({ do: 'show', path })
      return
    }
    unlock()
    const taken = result === TAKEN
    await act({ do: 'ask', title: taken ? `A page named “${nameOf(path)}” already exists${group && ` in “${group}”`}` : `“${name}” couldn’t be saved`, info: taken ? 'Choose another name.' : 'The text is still in the scratchpad.' })
    if (!taken) return
  }
}

let pressed = [0, 0]
document.addEventListener('mousedown', e => { pressed = [e.clientX, e.clientY] }, true)
document.addEventListener('click', e => {
  const link = e.target.closest('a'), picture = e.target.closest('.picture img')
  if (!link && !picture || Math.hypot(e.clientX - pressed[0], e.clientY - pressed[1]) > 4) return
  e.preventDefault()
  const to = link ? resolve(link.getAttribute('href'), PATH) : decodeURIComponent(new URL(picture.src).pathname)
  if (!to) act({ do: 'browse', url: link.getAttribute('href') })
  else if (find(to) || isPage(to)) act({ do: 'show', path: to })
})
document.addEventListener('contextmenu', e => {
  const can = !!visible()?.editable
  if (can && !getSelection().toString().trim()) visible().cursorAt(e.clientX, e.clientY)
  act({ do: 'point', file: null, table: can && !!e.target.closest('td, th'), picture: false, style: can && !!e.target.closest('.ProseMirror') && !e.target.closest('td, th, li, pre, .picture') })
})
addEventListener('scroll', () => document.documentElement.classList.toggle('scrolled', scrollY > 0))
// Before another app is used, everything is on disk.
addEventListener('blur', () => doc?.save())
// In the meantime, another app may have changed the text.
addEventListener('focus', () => doc?.check())
const ready = load()
// The window asked for the cursor before this page was there.
ready.then(() => wiki.begin())

// The same commands as in the main window, as far as they make sense here.
globalThis.wiki = {
  /** The window came to the front: typing goes on where it stopped, or at the end. */
  async begin() {
    await ready
    if (visible() && !visible().view.hasFocus()) visible().end()
  },
  format(name) { if (name === 'link') bar.askLink(); else if (name === 'quote') bar.askQuote(); else if (visible()?.editable) visible().format(name) },
  find(what) { if (what === 'page') finder.open(); else finder.step(what === 'next' ? 1 : -1) },
  async source() { await doc.source.toggle(); act({ do: 'state', source: doc.source.on }) },
  /** Something in the folder changed. A page that moved takes the links here along. */
  async changed() {
    await ready
    await loadFiles()
    await doc.check()
    doc.refresh()
  },
  async finish() {
    await ready
    await doc.save()
    return doc.unsaved() ? [{ path: '/Scratchpad.md', trouble: doc.trouble }] : []
  },
  async resolve(path, how) {
    await doc[how]()
    return !doc.unsaved()
  },
}
