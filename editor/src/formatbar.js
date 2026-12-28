// The small bar above selected text, and the field for a link's address (Command-K).
import { el } from './library.js'

const BUTTONS = [['bold', 'B', 'Bold'], ['italic', 'I', 'Italic'], ['strikethrough', 'S', 'Strikethrough'], ['code', '‹›', 'Code'], ['link', 'Link', 'Add Link']]

/** `current` returns the open editor, or nothing when no page can be edited. */
export function formatBar(current) {
  const bar = el('div', { class: 'format', role: 'toolbar', 'aria-label': 'Format' })
  const field = el('input', { type: 'text', placeholder: 'Link address', 'aria-label': 'Link address', spellcheck: 'false' })
  const buttons = BUTTONS.map(([name, text, label]) => {
    const b = el('button', { type: 'button', class: name, title: label, 'aria-label': label }, text)
    // The selection stays, because the button never takes the focus.
    b.addEventListener('mousedown', e => e.preventDefault())
    b.addEventListener('click', () => name === 'link' ? askLink() : current()?.format(name))
    return b
  })
  let asking = false, held = false

  function place() {
    const editor = current(), selection = getSelection()
    const inEditor = editor?.editable && !editor.view.state.selection.node && selection.rangeCount && editor.view.dom.contains(selection.anchorNode)
    if (!asking && (held || !inEditor || selection.isCollapsed || !selection.toString().trim())) { bar.remove(); return }
    if (!bar.isConnected) { bar.replaceChildren(...(asking ? [field] : buttons)); document.body.append(bar) }
    if (!inEditor) return
    const { from, to } = editor.view.state.selection
    const start = editor.view.coordsAtPos(from), end = editor.view.coordsAtPos(to)
    const middle = start.top === end.top ? (start.left + end.left) / 2 : start.left + 60
    const above = start.top - bar.offsetHeight - 8
    bar.style.left = `${Math.max(8, Math.min(innerWidth - bar.offsetWidth - 8, middle - bar.offsetWidth / 2))}px`
    bar.style.top = `${above > 4 ? above : end.bottom + 8}px`
  }

  function askLink() {
    const editor = current()
    if (!editor?.editable) return
    const { state } = editor.view, { from, to, empty } = state.selection
    let href = ''
    const look = node => { const m = node?.marks.find(m => m.type.name === 'link'); if (m) href ||= m.attrs.href }
    if (empty) { look(state.selection.$from.nodeBefore); look(state.selection.$from.nodeAfter) } else state.doc.nodesBetween(from, to, look)
    asking = true
    bar.remove()
    place()
    field.value = href
    field.select()
  }
  function done(value) {
    asking = false
    bar.remove()
    if (value === undefined) current()?.view.focus()
    else current()?.format('link', value.trim())
  }
  field.addEventListener('keydown', e => {
    if (e.key === 'Enter') { e.preventDefault(); done(field.value) }
    if (e.key === 'Escape') { e.preventDefault(); done() }
    e.stopPropagation()
  })
  field.addEventListener('blur', () => { if (asking) { asking = false; bar.remove() } })

  // The bar appears when the mouse button is released, not while selecting.
  addEventListener('mousedown', e => { if (e.button === 0 && !e.ctrlKey && !bar.contains(e.target)) { held = true; if (!asking) bar.remove() } })
  addEventListener('mouseup', () => { held = false; setTimeout(place) })
  // The editor reads the new selection first.
  document.addEventListener('selectionchange', () => { if (!held && !asking) setTimeout(place) })
  addEventListener('scroll', () => { if (bar.isConnected) place() })
  addEventListener('resize', () => { if (bar.isConnected) place() })
  return { askLink, hide() { asking = false; bar.remove() } }
}
