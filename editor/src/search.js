// Search in all pages and names, and Find in the open page.
import { choose, el, thumb } from './library.js'
import { encode, nameOf } from './links.js'
import { placeOf } from './pick.js'

const wordsIn = query => query.trim().split(/\s+/).filter(Boolean)
const pattern = words => new RegExp(`(${words.map(w => w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|')})`, 'gi')

/** `text` with the found words marked. A long text is cut around the first one. */
function marked(text, words) {
  const first = Math.max(0, text.search(pattern(words)))
  const from = first > 90 ? text.lastIndexOf(' ', first - 50) + 1 : 0
  const cut = text.slice(from, from + 220)
  return [from ? '…' : '', ...cut.split(pattern(words)).map((part, i) => i % 2 ? el('mark', {}, part) : part), from + 220 < text.length ? '…' : '']
}

const SECTIONS = { Pages: 'Pages', Pictures: 'Rendered', Reference: 'Reference', Models: 'Models', Plans: 'Plans' }

export function searchPage(query, app) {
  const field = el('input', { type: 'search', placeholder: 'Search', 'aria-label': 'Search', spellcheck: 'false' })
  field.value = query
  const node = el('div', { class: 'search' }, field)
  let results = null, turn = 0, timer
  async function find() {
    const mine = ++turn, words = wordsIn(field.value)
    const hits = words.length ? await (await fetch('/search/' + encodeURIComponent(field.value))).json() : []
    if (mine !== turn) return
    const root = el('div', { class: 'results' })
    for (const [folder, found] of Map.groupBy(hits, h => h.path.split('/')[1])) {
      root.append(el('h2', {}, SECTIONS[folder]), ...found.map(h => {
        const file = app.find(h.path), picture = file?.preview || (/^\/(Pictures|Reference)\//.test(h.path) ? h.path : '')
        const name = el('div', { class: 'name' }, el('span', {}, ...marked(nameOf(h.path), words)), el('span', { class: 'where' }, placeOf(h.path)))
        const text = el('div', {}, name, ...h.lines.map(l => el('p', {}, ...marked(l, words))))
        return el('div', { class: 'hit', 'data-path': h.path }, ...(picture ? [el('div', { class: 'frame' }, thumb({ path: picture, changed: file.preview_changed || file.changed }))] : []), text)
      }))
    }
    if (words.length && !hits.length) root.append(el('p', { class: 'nothing' }, 'No Results'))
    results?.node.remove()
    results = choose(root, app, 'Results')
    node.append(root)
  }
  field.addEventListener('input', () => {
    clearTimeout(timer)
    timer = setTimeout(() => {
      // Going back returns to the same search.
      history.replaceState(history.state, '', '#' + encode('/Search' + (field.value && '/' + field.value)))
      find()
    }, 120)
  })
  field.addEventListener('keydown', e => {
    if (e.key === 'Escape' && field.value) { field.value = ''; field.dispatchEvent(new Event('input')) }
    else if (e.key === 'Escape') history.back()
    else if (['ArrowDown', 'ArrowUp', 'Enter'].includes(e.key)) { if (e.key === 'Enter' && !results?.chosen) results?.key('ArrowDown'); results?.key(e.key) }
    else return
    e.preventDefault()
    e.stopPropagation()
  })
  return { node, ready: find(), again: find, start: () => { field.focus({ preventScroll: true }); field.select() }, key: name => results?.key(name) ?? false }
}

/** Command-F. The found places are only highlighted, so the page itself doesn't change. */
export function findBar(editor) {
  const field = el('input', { type: 'text', placeholder: 'Find', 'aria-label': 'Find', spellcheck: 'false' }), count = el('span', { class: 'where', role: 'status' })
  const button = (text, label, act) => { const b = el('button', { type: 'button', title: label, 'aria-label': label }, text); b.onclick = act; return b }
  const node = el('div', { class: 'find', role: 'search' }, field, count, button('‹', 'Previous', () => step(-1)), button('›', 'Next', () => step(1)), button('Done', 'Done', () => close()))
  let ranges = [], at = -1

  function collect() {
    const query = field.value.toLowerCase(), parts = []
    let text = '', block = null
    const walk = document.createTreeWalker(document.querySelector('main'), NodeFilter.SHOW_TEXT)
    for (let n; query && (n = walk.nextNode());) {
      if (!n.parentElement.checkVisibility()) continue
      const own = n.parentElement.closest('p, h1, h2, h3, h4, h5, h6, pre, th, td, .caption, .name, .row > span, .version')
      if (own !== block) { text += '\n'; block = own }
      parts.push([text.length, n])
      text += n.data
    }
    // Lower case can have another length in a few languages. Those letters are then not found.
    const low = [...text].map(c => c.toLowerCase().length === c.length ? c.toLowerCase() : c).join('')
    const place = i => { let k = parts.length - 1; while (parts[k][0] > i) k--; return [parts[k][1], i - parts[k][0]] }
    const found = []
    for (let i = query ? low.indexOf(query) : -1; i >= 0; i = low.indexOf(query, i + query.length)) {
      const r = document.createRange()
      r.setStart(...place(i))
      const [end, offset] = place(i + query.length - 1)
      r.setEnd(end, offset + 1)
      found.push(r)
    }
    return found
  }
  function show() {
    const here = ranges[at]
    CSS.highlights.set('found', new Highlight(...ranges.filter(r => r !== here)))
    CSS.highlights.set('here', new Highlight(...(here ? [here] : [])))
    count.textContent = field.value ? ranges.length ? `${at + 1} of ${ranges.length}` : 'Not found' : ''
    const box = here?.getBoundingClientRect()
    if (box && (box.top < 60 || box.bottom > innerHeight - 40)) scrollBy(0, box.top - innerHeight / 3)
  }
  function find() {
    ranges = collect()
    // The first place that can be seen, or else the first one.
    at = ranges.findIndex(r => r.getBoundingClientRect().bottom > 0)
    if (at < 0) at = ranges.length - 1
    show()
  }
  function step(by) {
    if (!node.isConnected) { open(); return }
    const before = ranges[at]
    ranges = collect()
    const now = before ? ranges.findIndex(r => r.compareBoundaryPoints(Range.START_TO_START, before) >= 0) : -1
    at = ranges.length ? ((now < 0 ? 0 : now) + by + ranges.length) % ranges.length : -1
    show()
  }
  function open() {
    if (!node.isConnected) document.body.append(node)
    const chosen = getSelection().toString().trim()
    if (chosen && !chosen.includes('\n') && !node.contains(document.activeElement)) field.value = chosen
    field.focus({ preventScroll: true })
    field.select()
    find()
  }
  function close(stay = true) {
    if (!node.isConnected) return
    const here = ranges[at]
    node.remove()
    CSS.highlights.clear()
    ranges = []
    at = -1
    if (!stay) return
    editor()?.view.focus()
    // The found words are selected, so that typing replaces them.
    if (here) { getSelection().removeAllRanges(); getSelection().addRange(here) }
  }
  field.addEventListener('input', find)
  field.addEventListener('keydown', e => {
    if (e.key === 'Enter') step(e.shiftKey ? -1 : 1)
    else if (e.key === 'Escape') close()
    else return
    e.preventDefault()
    e.stopPropagation()
  })
  return { open, step, close }
}
