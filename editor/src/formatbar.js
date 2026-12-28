// The small bar above selected text, and the fields for a link (Command-K) or for who said a quote.
import { formatsOf } from './format.js'
import { el } from './library.js'

const HEADINGS = ['h1', 'h2', 'h3', 'h4']
const BUTTONS = [...HEADINGS.map(h => [h, h.toUpperCase(), `Heading ${h[1]}`]), ['bold', 'B', 'Bold'], ['italic', 'I', 'Italic'], ['strikethrough', 'S', 'Strikethrough'], ['quote', 'Quote', 'Quote'], ['link', 'Link', 'Add Link']]

/** `current` returns the open editor, or nothing when no page can be edited. */
export function formatBar(current) {
  const bar = el('div', { class: 'format', role: 'toolbar', 'aria-label': 'Format' })
  const button = (name, text, label, act) => {
    const b = el('button', { type: 'button', class: name, title: label, 'aria-label': label }, text)
    // The selection stays, because the button never takes the focus.
    b.addEventListener('mousedown', e => e.preventDefault())
    b.addEventListener('click', () => act(b))
    return b
  }
  const input = label => {
    const field = el('input', { type: 'text', placeholder: label, 'aria-label': label, spellcheck: 'false' })
    field.addEventListener('keydown', e => {
      if (e.key === 'Enter' || e.key === 'Escape') { e.preventDefault(); done(e.key === 'Enter') }
      e.stopPropagation()
    })
    return field
  }
  const buttons = BUTTONS.map(([name, text, label]) => button(name, text, label, b => {
    if (name === 'link') { askLink(); return }
    if (name === 'quote') { askQuote(); return }
    // A second click on a heading turns it back into normal text.
    const again = b.getAttribute('aria-pressed') === 'true' && HEADINGS.includes(name)
    current()?.format(again ? 'body' : name)
    mark()
  }))
  const fields = { link: [input('Link address')], quote: [input('Author'), input('Web address')] }
  const remove = button('remove', 'Remove Quote', 'Remove Quote', () => { asking = null; bar.remove(); current()?.format('unquote') })
  /** What the fields are open for: "link" or "quote". */
  let asking = null, held = false

  /** Shows what the selected text already is. */
  function mark() {
    const { on, off } = formatsOf(current().view.state)
    buttons.forEach((b, i) => {
      b.setAttribute('aria-pressed', String(on.includes(BUTTONS[i][0])))
      b.hidden = off.includes(BUTTONS[i][0])
    })
  }

  function place() {
    const editor = current(), selection = getSelection()
    const inEditor = editor?.editable && !editor.view.state.selection.node && selection.rangeCount && editor.view.dom.contains(selection.anchorNode)
    if (!asking && (held || !inEditor || selection.isCollapsed || !selection.toString().trim())) { bar.remove(); return }
    if (!asking && !bar.isConnected) { bar.replaceChildren(...buttons); document.body.append(bar) }
    if (!inEditor) return
    if (!asking) mark()
    const { from, to } = editor.view.state.selection
    const start = editor.view.coordsAtPos(from), end = editor.view.coordsAtPos(to)
    const middle = start.top === end.top ? (start.left + end.left) / 2 : start.left + 60
    const above = start.top - bar.offsetHeight - 8
    bar.style.left = `${Math.max(8, Math.min(innerWidth - bar.offsetWidth - 8, middle - bar.offsetWidth / 2))}px`
    bar.style.top = `${above > 4 ? above : end.bottom + 8}px`
  }

  function ask(what, values, ...more) {
    asking = null
    bar.remove()
    asking = what
    fields[what].forEach((f, i) => { f.value = values[i] })
    bar.replaceChildren(...fields[what], ...more)
    document.body.append(bar)
    place()
    fields[what][0].select()
  }
  function askLink() {
    const editor = current()
    if (!editor?.editable) return
    const { state } = editor.view, { from, to, empty } = state.selection
    let href = ''
    const look = node => { const m = node?.marks.find(m => m.type.name === 'link'); if (m) href ||= m.attrs.href }
    if (empty) { look(state.selection.$from.nodeBefore); look(state.selection.$from.nodeAfter) } else state.doc.nodesBetween(from, to, look)
    ask('link', [href])
  }
  /** Makes a quote at once. Its author and address can be left empty, or added later in the same way. */
  function askQuote() {
    const editor = current(), known = editor?.editable && editor.quote()
    if (!editor?.editable || !known && !editor.format('quote')) return
    ask('quote', [known?.author ?? '', known?.url ?? ''], ...(known ? [remove] : []))
  }
  function done(apply) {
    const what = asking, values = fields[what].map(f => f.value.trim())
    asking = null
    bar.remove()
    if (!apply) current()?.view.focus()
    else if (what === 'link') current()?.format('link', values[0])
    else current()?.format('source', values)
  }
  bar.addEventListener('focusout', e => {
    // The fields stay open while another app is in front, for example to copy an address there.
    if (!asking || !document.hasFocus() || bar.contains(e.relatedTarget)) return
    if (asking === 'quote') { done(true); return }
    asking = null
    bar.remove()
  })

  // The bar appears when the mouse button is released, not while selecting.
  addEventListener('mousedown', e => { if (e.button === 0 && !e.ctrlKey && !bar.contains(e.target)) { held = true; if (!asking) bar.remove() } })
  addEventListener('mouseup', () => { held = false; setTimeout(place) })
  // The editor reads the new selection first.
  document.addEventListener('selectionchange', () => { if (!held && !asking) setTimeout(place) })
  addEventListener('scroll', () => { if (bar.isConnected) place() })
  addEventListener('resize', () => { if (bar.isConnected) place() })
  return { askLink, askQuote, hide() { asking = null; bar.remove() } }
}
