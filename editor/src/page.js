// Shows whatever the address after # names: a page, a picture, a plan or one of the lists. WebKit
// keeps the history, so back, forward and the two-finger swipe work as in Safari.
import { open as openPage } from './milkdown.js'
import { grid, list, missing, plan, viewer } from './library.js'
import { encode, isPicture, markdownLink, resolve } from './links.js'

const editable = new URLSearchParams(location.search).has('edit')
const native = (what, path) => webkit.messageHandlers.act.postMessage({ do: what, file: path ? describe(path) : null })
const here = () => decodeURIComponent(location.hash.slice(1))
let files = [], shown = {}, close = () => {}

const find = path => files.find(f => f.path === path)
const inside = folder => files.filter(f => f.path.startsWith(folder + '/'))
/** What the Mac's own commands need to know about a file. A model's own Quick Look picture is useless. */
const describe = path => ({ path, look: find(path)?.preview || path, link: markdownLink(path) })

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
  const node = document.createElement('article')
  const source = await (await fetch(encode(path))).text()
  const editor = await openPage(node, source, { editable, from: path, exists: to => !!find(to) })
  return { node, close: editor.close, ready: Promise.all([...node.querySelectorAll('img')].map(i => i.decode().catch(() => {}))) }
}

async function view(path) {
  const file = find(path)
  if (path === '/Pictures' || path === '/Reference') return grid(inside(path), app)
  if (path === '/Models') return list(inside(path), app, { empty: 'No Models', pictures: true })
  if (path === '/Plans') return list(inside(path), app, { empty: 'No Plans' })
  if (!file) return missing(path)
  if (isPicture(path)) return viewer(file, files, app)
  if (path.startsWith('/Plans/')) return plan(file)
  return page(path)
}

let turn = 0
async function show() {
  const mine = ++turn, path = here(), { y = 0, picked } = history.state ?? {}
  files = await (await fetch('/library.json')).json()
  const next = await view(path)
  // The old page stays until the pictures of the new one are ready, so nothing jumps or flashes.
  await Promise.race([next.ready, new Promise(r => setTimeout(r, 600))])
  if (mine !== turn) { next.close?.(); return }
  document.querySelector('main').replaceChildren(next.node)
  close()
  close = next.close ?? (() => {})
  shown = next
  scrollTo(0, y)
  if (next.select && picked) next.select(picked)
  else native('pick', find(path) ? path : null)
}

/** The file under the pointer, for a click or a context menu. */
function fileAt(target) {
  const a = target.closest?.('a')
  if (a) return resolve(a.getAttribute('href'), here())
  const img = target.closest?.('.picture img')
  if (img) return decodeURIComponent(new URL(img.src).pathname)
  return target.closest?.('[data-path]')?.dataset.path ?? (target.closest?.('.stage') ? here() : null)
}

document.addEventListener('click', e => {
  const link = e.target.closest('a'), to = fileAt(e.target)
  if (!to || !(link || e.target.closest('.picture'))) return
  e.preventDefault()
  if (find(to)) app.open(to)
})
document.addEventListener('contextmenu', e => { const to = fileAt(e.target); native('point', find(to) ? to : null) })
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
addEventListener('hashchange', show)
history.scrollRestoration = 'manual'
show()

// Called from the menus.
globalThis.wiki = { here, go: app.go, open: app.open, arrow: name => shown.key?.(name) }
