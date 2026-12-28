// Shows whatever the address after # names: a page, a picture, a plan or one of the lists. WebKit
// keeps the history, so back, forward and the two-finger swipe work as in Safari.
import { asLines, detailsOf } from './details.js'
import { openDocument } from './document.js'
import { formatBar } from './formatbar.js'
import { grid, list, missing, plan, viewer } from './library.js'
import { encode, groupOf, isPage, isPicture, markdownLink, resolve } from './links.js'
import { organizer } from './organize.js'
import { quickOpen } from './pick.js'
import { findBar, searchPage } from './search.js'

const act = message => webkit.messageHandlers.act.postMessage(message)
const native = (what, path) => act({ do: what, file: path ? describe(path) : null })
const here = () => decodeURIComponent(location.hash.slice(1))
const HOME = '/Pages/Home.md'
let files = [], shown = {}
/** Pages that were left while a question about them was still open. Their text is not on disk. */
const held = new Map()

const find = path => files.find(f => f.path === path)
const inside = folder => files.filter(f => f.path.startsWith(folder + '/'))
const groups = () => [...new Set(files.filter(f => isPage(f.path)).map(f => groupOf(f.path)).filter(Boolean))]
/** What the Mac's own commands need to know about a file. A model's own Quick Look picture is useless. */
const describe = path => ({ path, look: find(path)?.preview || path, link: markdownLink(path) })
const editor = () => shown.editor
/** The editor while it can be seen. Nothing may change a page that is hidden behind its Markdown source. */
const visible = () => shown.source?.on ? null : editor()
const bar = formatBar(visible), finder = findBar(visible)
/** A page that was just made. The cursor goes below its title. */
let begun = null

function keepPlace(more = {}) {
  try { history.replaceState({ ...history.state, y: scrollY, ...more }, '') } catch { /* WebKit limits how often this can be called. */ }
}

const app = {
  go(path) { if (path !== here()) { keepPlace(); location.hash = encode(path) } },
  replace(path) { location.replace('#' + encode(path)) },
  open(path) { if (path.endsWith('.blend')) native('blender', path); else app.go(path) },
  pick(path) { keepPlace({ picked: path }); native('pick', path); showDetails(path) },
  find,
  look: () => native('look'),
  reveal: () => native('reveal'),
  copy: () => native('copy'),
}

const pages = organizer({
  here,
  find,
  replace: app.replace,
  groups,
  begin(path) { begun = path; app.go(path) },
  lock: () => shown.lock?.() ?? (() => {}),
  finish: () => wiki.finish(),
})
async function create(path) { if (await pages.make(path) !== 2) { begun = path; show() } }

async function page(path) {
  const kept = held.get(path)
  if (kept) { held.delete(path); await kept.check(); return kept }
  const again = () => { keepPlace(); show() }
  return await openDocument(path, { exists: to => !!find(to), files: () => files, bringIn: from => act({ do: 'take', from }), edited, gone: again, reopen: again }) ?? missing(path, create)
}

async function view(path) {
  const file = find(path)
  if (path === '/Pictures' || path === '/Reference') return grid(inside(path), app)
  if (path === '/Models') return list(inside(path), app, { empty: 'No Models', pictures: true })
  if (path === '/Plans') return list(inside(path), app, { empty: 'No Plans' })
  if (path === '/Search' || path.startsWith('/Search/')) return searchPage(path.slice(8), app)
  if (held.has(path)) return page(path)
  if (!file) return missing(path, create)
  if (isPicture(path)) return viewer(file, files, app)
  if (path.startsWith('/Plans/')) return plan(file)
  return page(path)
}

async function loadFiles() {
  const reply = await fetch('/library.json')
  if (!reply.ok) return
  files = await reply.json()
  act({ do: 'groups', groups: groups() })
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

/** The rows of the inspector: for the open page or picture, or for the selected file in a list. */
let details = [], sent = '', drawing
function showDetails(picked = history.state?.picked) {
  details = detailsOf(editor(), here(), find(here()) ?? find(picked), find)
  const lines = asLines(details)
  if (lines !== sent) { sent = lines; act({ do: 'details', rows: lines }) }
}
/** After every change in the page. */
function edited() {
  clearTimeout(drawing)
  drawing = setTimeout(showDetails, 300)
}
/** What the menus need to know about the page. */
let known = ''
function tellState() {
  const node = visible()?.editable && visible().view.state.selection.node
  const state = { source: !!shown.source?.on, picture: node?.type?.name === 'image' }
  if (JSON.stringify(state) !== known) { known = JSON.stringify(state); act({ do: 'state', ...state }) }
}
document.addEventListener('selectionchange', () => setTimeout(tellState))

/** Where the last page was scrolled to when the app quit. */
let first = act({ do: 'start' })
let turn = 0
async function show() {
  const mine = ++turn, { y = await first ?? 0, picked } = history.state ?? {}
  first = 0
  let path = here()
  bar.hide()
  finder.close(false)
  await shown.save?.()
  await leaving
  await pages.done
  await loadFiles()
  // A page that was renamed in the meantime is found under its new name.
  const now = pages.now(path, to => !!find(to))
  if (now !== path) { app.replace(now); return }
  const next = await view(path)
  // The old page stays until the pictures of the new one are ready, so nothing jumps or flashes.
  await Promise.race([next.ready, new Promise(r => setTimeout(r, 600))])
  if (mine !== turn) { leave(next); return }
  const old = shown
  shown = next
  document.querySelector('main').replaceChildren(next.node)
  if (old !== next) leave(old)
  scrollTo(0, y)
  hold()
  if (next.select && picked) next.select(picked)
  else native('pick', find(path) ? path : null)
  if (begun === path || path.startsWith('/Search')) next.start?.()
  begun = null
  showDetails()
  tellState()
  act({ do: 'place', y: scrollY })
  performance.mark('shown')
}

/** Something in the folder changed, perhaps only because this page was saved. */
async function changed() {
  await pages.done
  const before = JSON.stringify(files)
  await loadFiles()
  const same = before === JSON.stringify(files)
  // Another page is about to be shown.
  if (shown.path && shown.path !== here()) return
  if (!same) showDetails()
  if (shown.check) { if (!same) shown.refresh(); await shown.check() }
  else if (shown.again) await shown.again()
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
  else if (find(to) || isPage(to)) app.open(to)
})
/** The picture that was last under the pointer for a context menu. */
let picture = null
document.addEventListener('contextmenu', e => {
  const to = fileAt(e.target)
  if (!to && visible()?.editable && !getSelection().toString().trim()) visible().cursorAt(e.clientX, e.clientY)
  act({ do: 'point', file: find(to) ? describe(to) : null, table: !!(visible()?.editable && e.target.closest('td, th')), picture: !!(visible()?.editable && (picture = e.target.closest('.ProseMirror .picture'))), style: !!(visible()?.editable && e.target.closest('.ProseMirror') && !e.target.closest('td, th, li, pre, .picture')) })
})
document.addEventListener('keydown', e => {
  if (e.metaKey || e.ctrlKey || e.altKey || e.target.isContentEditable || e.target.localName === 'input') return
  if (shown.key?.(e.key)) e.preventDefault()
})
let timer
addEventListener('scroll', () => {
  document.documentElement.classList.toggle('scrolled', scrollY > 0)
  clearTimeout(timer)
  timer = setTimeout(() => { keepPlace(); hold(); act({ do: 'place', y: scrollY }) }, 150)
})
// With another text size or window width, the part being read stays at the top of the window.
let anchor
function hold() {
  const node = [...document.querySelectorAll('.ProseMirror > *, .cell, .row')].find(n => n.getBoundingClientRect().bottom > 1)
  const box = node?.getBoundingClientRect()
  anchor = scrollY > 0 && node ? { node, part: box.top / box.height } : null
}
addEventListener('resize', () => {
  if (!anchor?.node.isConnected) return
  const box = anchor.node.getBoundingClientRect()
  scrollBy(0, box.top - anchor.part * box.height)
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
  /** A click in the inspector. */
  detail(row) {
    const d = details[row]
    if (!d) return
    if (d.path) { app.open(d.path); return }
    if (shown.source?.on) shown.source.toggle()
    const node = editor()?.view.nodeDOM(d.pos)
    if (node?.nodeType === 1) scrollBy(0, node.getBoundingClientRect().top - 12)
  },
  /** The next or previous entry in the sidebar. */
  beside(way) {
    const all = [HOME, ...files.filter(f => isPage(f.path) && f.path !== HOME).map(f => f.path), '/Pictures', '/Reference', '/Models', '/Plans']
    const at = all.findIndex(p => here() === p || here().startsWith(p + '/')), to = all[at + (way === 'next' ? 1 : -1)]
    if (to) app.go(to)
  },
  async source() { await shown.source?.toggle(); tellState() },
  async caption(which) {
    const view = visible()?.editable && visible().view
    if (!view) return
    const at = which === 'pointed' ? picture?.isConnected ? view.posAtDOM(picture, 0) : -1 : view.state.selection.from
    const old = at >= 0 && view.state.doc.nodeAt(at)
    if (old?.type?.name !== 'image') return
    const answer = await act({ do: 'ask', title: 'Caption', ok: 'Save', name: old.attrs.alt, free: true })
    if (!answer || answer.name === old.attrs.alt || view.state.doc.nodeAt(at) !== old) return
    view.dispatch(view.state.tr.setNodeAttribute(at, 'alt', answer.name))
  },
  menu: path => native('menu', path),
  newPage: pages.newPage,
  rename: pages.rename,
  moveTo: pages.moveTo,
  trash: pages.trash,
  /** Search in this page, in all pages, or for a file by its name. */
  find(what) {
    if (what === 'all') { if (here().startsWith('/Search')) shown.start(); else app.go('/Search') }
    else if (what === 'open') quickOpen(files, app.open)
    else if (what === 'page') finder.open()
    else finder.step(what === 'next' ? 1 : -1)
  },
  format(name) { if (name === 'link') bar.askLink(); else if (name === 'quote') bar.askQuote(); else if (visible()?.editable) visible().format(name) },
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
