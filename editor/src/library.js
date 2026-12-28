// Pictures, models and plans. `app` is the object made in page.js.
import { encode, isPage, nameOf } from './links.js'

export function el(tag, attrs = {}, ...kids) {
  const e = document.createElement(tag)
  for (const [k, v] of Object.entries(attrs)) e.setAttribute(k, v)
  e.append(...kids)
  return e
}

export const thumb = file => el('img', { src: `/thumb${encode(file.path)}?${file.changed}`, alt: '', loading: 'lazy', decoding: 'async', draggable: 'false' })
const size = bytes => {
  const mb = bytes / 1e6
  return mb < 1 ? `${Math.max(1, Math.round(bytes / 1e3))} KB` : `${mb.toLocaleString(undefined, { maximumFractionDigits: 1 })} MB`
}
const date = ms => new Date(ms).toLocaleDateString(undefined, { dateStyle: 'medium' })
const pageLinks = file => file.used_by.flatMap((path, i) => [i ? ', ' : '', el('a', { href: encode(path) }, nameOf(path))])

/** One item can be selected: with a click or the arrow keys. A double click or Return opens it. */
export function choose(root, app, label) {
  const items = [...root.querySelectorAll('[data-path]')]
  let at = -1
  // VoiceOver reads the selected item, because the list has the focus and names it.
  root.tabIndex = 0
  items.forEach((item, i) => { item.id = `item${i}` })
  const select = (i, scroll) => {
    items[at]?.setAttribute('aria-selected', 'false')
    at = i
    items[at]?.setAttribute('aria-selected', 'true')
    if (items[at]) root.setAttribute('aria-activedescendant', items[at].id); else root.removeAttribute('aria-activedescendant')
    if (document.activeElement === document.body) root.focus({ preventScroll: true })
    if (scroll) items[at]?.scrollIntoView({ block: 'nearest' })
    app.pick(items[at]?.dataset.path)
  }
  root.setAttribute('role', 'listbox')
  root.setAttribute('aria-label', label)
  for (const i of items) { i.setAttribute('role', 'option'); i.setAttribute('aria-selected', 'false') }
  root.addEventListener('click', e => { if (!e.target.closest('a')) select(items.indexOf(e.target.closest('[data-path]'))) })
  root.addEventListener('dblclick', e => {
    const item = e.target.closest('[data-path]')
    if (item && !e.target.closest('a')) app.open(item.dataset.path)
  })
  const box = i => items[i].getBoundingClientRect()
  const keys = {
    ArrowLeft: () => at - 1,
    ArrowRight: () => at + 1,
    ArrowUp: () => beside(-1),
    ArrowDown: () => beside(1),
  }
  // The nearest item in the row above or below.
  function beside(way) {
    const here = box(at), middle = here.left + here.width / 2
    let best = -1, rowTop
    for (let i = at + way; items[i]; i += way) {
      const b = box(i)
      if (way > 0 ? b.top < here.bottom - 1 : b.bottom > here.top + 1) continue
      if (rowTop !== undefined && Math.abs(b.top - rowTop) > 1) break
      rowTop = b.top
      if (best < 0 || Math.abs(b.left + b.width / 2 - middle) < Math.abs(box(best).left + box(best).width / 2 - middle)) best = i
    }
    return best
  }
  return {
    node: root,
    get chosen() { return items[at]?.dataset.path },
    select: path => select(items.findIndex(i => i.dataset.path === path), true),
    key(name) {
      if (name === 'Enter') { if (at >= 0) app.open(items[at].dataset.path); return at >= 0 }
      if (name === ' ') { if (at >= 0) app.look(); return true }
      if (!keys[name]) return false
      const to = at < 0 ? 0 : keys[name]()
      if (items[to]) select(to, true)
      return true
    },
  }
}

const nothing = text => ({ node: el('p', { class: 'nothing' }, text) })

export function grid(files, app) {
  if (!files.length) return nothing('No Pictures')
  const root = el('div', { class: 'grid' })
  for (const [group, items] of Map.groupBy(files, f => f.path.split('/').slice(2, -1).join(' / '))) {
    if (group) root.append(el('h2', {}, group))
    root.append(el('div', { class: 'cells' }, ...items.map(f =>
      el('div', { class: 'cell', 'data-path': f.path }, el('div', { class: 'frame' }, thumb(f)), el('div', { class: 'name' }, el('span', {}, nameOf(f.path)))))))
  }
  return choose(root, app, 'Pictures')
}

export function list(files, app, { empty, pictures }) {
  if (!files.length) return nothing(empty)
  const head = el('div', { class: 'head' }, ...(pictures ? [''] : []).concat('Name', 'Date Modified', 'Size', 'Linked From').map(t => el('span', {}, t)))
  const rows = files.map(f => el('div', { class: 'row', 'data-path': f.path },
    ...(pictures ? [el('div', { class: 'frame' }, thumb(f.preview ? { path: f.preview, changed: f.preview_changed } : f))] : []),
    el('span', { class: 'name' }, nameOf(f.path)), el('span', {}, date(f.changed)), el('span', {}, size(f.size)), el('span', {}, ...pageLinks(f))))
  return choose(el('div', { class: pictures ? 'list pictures' : 'list' }, head, ...rows), app, pictures ? 'Models' : 'Plans')
}

/** One picture, as large as the window allows. The arrow keys move through its group. */
export function viewer(file, files, app) {
  const img = el('img', { src: encode(file.path), alt: nameOf(file.path), draggable: 'false' }), pixels = el('span')
  const folder = f => f.path.slice(0, f.path.lastIndexOf('/'))
  const group = files.filter(f => folder(f) === folder(file)), at = group.indexOf(file)
  img.onload = () => { pixels.textContent = `${img.naturalWidth} × ${img.naturalHeight}` }
  const button = (text, act) => { const b = el('button', { type: 'button' }, text); b.onclick = act; return b }
  const root = el('div', { class: 'viewer' }, el('div', { class: 'stage' }, img),
    el('div', { class: 'facts' }, pixels, el('span', { class: 'pages' }, ...pageLinks(file)), button('Show in Finder', app.reveal), button('Copy Markdown Link', app.copy)))
  const step = by => { if (group[at + by]) app.replace(group[at + by].path); return true }
  return {
    node: root,
    ready: img.decode().catch(() => {}),
    key: name => ({ ArrowLeft: () => step(-1), ArrowRight: () => step(1), Escape: () => { history.back(); return true }, ' ': () => { app.look(); return true } })[name]?.() ?? false,
  }
}

export function plan(file) {
  return { node: el('iframe', { class: 'plan', src: encode(file.path), title: nameOf(file.path), sandbox: 'allow-scripts' }) }
}

/** Shown for a file that doesn't exist. `create` makes a page that a link already names. */
export function missing(path, create) {
  const it = nothing(`“${nameOf(path)}” doesn’t exist`)
  if (isPage(path)) {
    const b = el('button', { type: 'button', class: 'push' }, 'Create Page')
    b.onclick = () => create(path)
    it.node.append(el('br'), b)
  }
  return it
}
