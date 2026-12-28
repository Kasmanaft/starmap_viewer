// Shows whatever the address after # names: a page, a picture, a plan or one of the lists. WebKit
// keeps the history, so back, forward and the two-finger swipe work as in Safari.
import { openDocument } from './document.js'
import { formatBar } from './formatbar.js'
import { grid, list, missing, plan, viewer } from './library.js'
import { encode, isPicture, markdownLink, resolve } from './links.js'

const act = message => webkit.messageHandlers.act.postMessage(message)
const native = (what, path) => act({ do: what, file: path ? describe(path) : null })
const here = () => decodeURIComponent(location.hash.slice(1))
let files = [], shown = {}
/** Pages that were left while a question about them was still open. Their text is not on disk. */
const held = new Map()

const find = path => files.find(f => f.path === path)
const inside = folder => files.filter(f => f.path.startsWith(folder + '/'))
/** What the Mac's own commands need to know about a file. A model's own Quick Look picture is useless. */
const describe = path => ({ path, look: find(path)?.preview || path, link: markdownLink(path) })
const editor = () => shown.editor
const bar = formatBar(editor)

function keepPlace(more = {}) {
  try { history.replaceState({ ...history.state, y: scrollY, ...more }, '') } catch { /* WebKit limits how often this can be called. */ }
}

const app = {
  go(path) { if (path !== here()) { keepPlace(); location.hash = encode(path) } },
  replace(path) { location.replace('#' + encode(path)) },
  open(path) { if (path.endsWith('.blend')) native('blender', path); else app.go(path) },
  pick(path) { keepPlace({ picked: path }); native('pick', path) },
  look: () => native('look'),
  reveal: () => native('reveal'),
  copy: () => native('copy'),
}

async function page(path) {
  const kept = held.get(path)
  if (kept) { held.delete(path); await kept.check(); return kept }
  const again = () => { keepPlace(); show() }
  return await openDocument(path, { exists: to => !!find(to), gone: again, reopen: again }) ?? missing(path)
}

async function view(path) {
  const file = find(path)
  if (path === '/Pictures' || path === '/Reference') return grid(inside(path), app)
  if (path === '/Models') return list(inside(path), app, { empty: 'No Models', pictures: true })
  if (path === '/Plans') return list(inside(path), app, { empty: 'No Plans' })
  if (held.has(path)) return page(path)
  if (!file) return missing(path)
  if (isPicture(path)) return viewer(file, files, app)
  if (path.startsWith('/Plans/')) return plan(file)
  return page(path)
}

async function loadFiles() {
  const reply = await fetch('/library.json')
  if (reply.ok) files = await reply.json()
}

/** Saves a page that is no longer shown. If that isn't possible yet, its text stays in memory. */
let leaving = Promise.resolve()
function leave(old) {
  if (!old.save) return
  leaving = leaving.then(async () => {
    await old.save()
    if (old.unsaved()) held.set(old.path, old); else old.close()
  })
}

let turn = 0
async function show() {
  const mine = ++turn, path = here(), { y = 0, picked } = history.state ?? {}
  bar.hide()
  await shown.save?.()
  await leaving
  await loadFiles()
  const next = await view(path)
  // The old page stays until the pictures of the new one are ready, so nothing jumps or flashes.
  await Promise.race([next.ready, new Promise(r => setTimeout(r, 600))])
  if (mine !== turn) { leave(next); return }
  const old = shown
  shown = next
  document.querySelector('main').replaceChildren(next.node)
  if (old !== next) leave(old)
  scrollTo(0, y)
  if (next.select && picked) next.select(picked)
  else native('pick', find(path) ? path : null)
}

/** Something in the folder changed, perhaps only because this page was saved. */
async function changed() {
  const before = JSON.stringify(files)
  await loadFiles()
  const same = before === JSON.stringify(files)
  if (shown.check) { if (!same) shown.refresh(); await shown.check() }
  else if (!same) { keepPlace(); await show() }
}

/** The file under the pointer, for a click or a context menu. */
function fileAt(target) {
  const a = target.closest?.('a')
  if (a) return resolve(a.getAttribute('href'), here())
  const img = target.closest?.('.picture img')
  if (img) return decodeURIComponent(new URL(img.src).pathname)
  return target.closest?.('[data-path]')?.dataset.path ?? (target.closest?.('.stage') ? here() : null)
}

let pressed = [0, 0]
document.addEventListener('mousedown', e => { pressed = [e.clientX, e.clientY] }, true)
document.addEventListener('click', e => {
  const link = e.target.closest('a'), to = fileAt(e.target)
  // Selecting text by dragging also ends with a click.
  if (!(link || e.target.closest('.picture')) || Math.hypot(e.clientX - pressed[0], e.clientY - pressed[1]) > 4) return
  e.preventDefault()
  if (!to) act({ do: 'browse', url: link?.getAttribute('href') })
  else if (find(to)) app.open(to)
})
document.addEventListener('contextmenu', e => {
  const to = fileAt(e.target)
  act({ do: 'point', file: find(to) ? describe(to) : null, table: !!(editor()?.editable && e.target.closest('td, th')) })
})
document.addEventListener('keydown', e => {
  if (e.metaKey || e.ctrlKey || e.altKey || e.target.isContentEditable) return
  if (shown.key?.(e.key)) e.preventDefault()
})
let timer
addEventListener('scroll', () => {
  document.documentElement.classList.toggle('scrolled', scrollY > 0)
  clearTimeout(timer)
  timer = setTimeout(keepPlace, 150)
})
// Before another app is used, everything is on disk.
addEventListener('blur', () => shown.save?.())
addEventListener('hashchange', show)
history.scrollRestoration = 'manual'
show()

// Called from the menus and by the app.
globalThis.wiki = {
  here,
  go: app.go,
  open: app.open,
  arrow: name => shown.key?.(name),
  format(name) { if (name === 'link') bar.askLink(); else if (editor()?.editable) editor().format(name) },
  changed,
  /** Saves everything. Returns the pages for which that wasn't possible. */
  async finish() {
    await shown.save?.()
    await leaving
    return [shown, ...held.values()].filter(d => d.unsaved?.()).map(d => ({ path: d.path, trouble: d.trouble }))
  },
  async resolve(path, how) {
    const d = [shown, ...held.values()].find(d => d.path === path)
    await d[how]()
    return !d.unsaved()
  },
}
