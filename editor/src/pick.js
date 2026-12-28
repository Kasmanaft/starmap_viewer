// Finding a file by its name: the list that Quick Open and the [[ shortcut share.
import { el } from './library.js'
import { groupOf, isPage, nameOf } from './links.js'

const KINDS = { Pages: '', Pictures: 'Rendered', Reference: 'Reference', Models: 'Models', Plans: 'Plans' }
/** Where a file is, in the words of the sidebar. */
export const placeOf = path => [KINDS[path.split('/')[1]], groupOf(path)].filter(Boolean).join(' / ')

/** The files whose name holds every word, the best ones first. */
export function matches(files, query, most = 8) {
  const words = query.toLowerCase().split(/[\s\-_]+/).filter(Boolean), start = words.join(' ')
  const plain = f => nameOf(f.path).toLowerCase().replace(/[-_]+/g, ' ')
  const rank = f => (plain(f) === start ? 0 : plain(f).startsWith(start) ? 1 : 2) + (isPage(f.path) ? 0 : 3)
  return files.filter(f => words.every(w => plain(f).includes(w))).sort((a, b) => rank(a) - rank(b)).slice(0, most)
}

/** A list from which one entry is chosen with the arrow keys and Return, or with a click. */
export function picker(choose, field) {
  const node = el('div', { class: 'picks', role: 'listbox', id: 'picks', 'aria-label': 'Names' })
  if (field) for (const [k, v] of Object.entries({ role: 'combobox', 'aria-expanded': 'true', 'aria-autocomplete': 'list', 'aria-controls': 'picks' })) field.setAttribute(k, v)
  let entries = [], at = 0
  const mark = i => {
    at = i
    // The typing stays in its field, so the field tells VoiceOver which entry is chosen.
    const chosen = node.children[at]
    if (field && chosen) field.setAttribute('aria-activedescendant', chosen.id)
    ;[...node.children].forEach((c, n) => c.setAttribute('aria-selected', String(n === at)))
    node.children[at]?.scrollIntoView({ block: 'nearest' })
  }
  // The typing goes on where it was.
  node.addEventListener('mousedown', e => e.preventDefault())
  node.addEventListener('click', e => { const i = [...node.children].indexOf(e.target.closest('.pick')); if (i >= 0) choose(entries[i]) })
  return {
    node,
    get empty() { return !entries.length },
    show(list) {
      entries = list
      node.replaceChildren(...list.map((e, i) => el('div', { class: 'pick', role: 'option', id: `pick${i}` }, el('span', {}, e.label), el('span', { class: 'where' }, e.where ?? ''))))
      mark(0)
    },
    key(name) {
      if (name === 'ArrowDown' || name === 'ArrowUp') { if (entries.length) mark((at + (name === 'ArrowDown' ? 1 : entries.length - 1)) % entries.length); return true }
      if ((name === 'Enter' || name === 'Tab') && entries.length) { choose(entries[at]); return true }
      return false
    },
  }
}

export const entry = f => ({ path: f.path, label: nameOf(f.path), where: placeOf(f.path) })

/** Command-O. Type part of a name and press Return. */
export function quickOpen(files, open) {
  document.querySelector('.quick')?.remove()
  const field = el('input', { type: 'text', placeholder: 'Quick Open', 'aria-label': 'Quick Open', spellcheck: 'false' })
  const before = document.activeElement
  const list = picker(e => { close(); open(e.path) }, field)
  const node = el('div', { class: 'quick', role: 'dialog', 'aria-label': 'Quick Open' }, field, list.node)
  const close = () => { node.remove(); removeEventListener('mousedown', outside, true); before?.focus?.({ preventScroll: true }) }
  const outside = e => { if (!node.contains(e.target)) close() }
  const find = () => list.show(matches(files, field.value).map(entry))
  field.addEventListener('input', find)
  field.addEventListener('keydown', e => {
    if (e.key === 'Escape') close()
    else if (!list.key(e.key)) return
    e.preventDefault()
  })
  addEventListener('mousedown', outside, true)
  document.body.append(node)
  find()
  field.focus()
}
