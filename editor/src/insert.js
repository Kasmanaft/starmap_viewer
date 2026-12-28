// Links and pictures that come into a page: the [[ shortcut, dropped files and pasted links.
import { Plugin, TextSelection } from '@milkdown/kit/prose/state'
import { dropCursor } from '@milkdown/kit/prose/dropcursor'
import { $prose } from '@milkdown/kit/utils'
import { ANY_PAGE, describePicture, groupOf, isPage, isPicture, nameOf, relative, resolve } from './links.js'
import { entry, matches, picker } from './pick.js'

/** A picture, or the name of a file as a link. */
function nodeFor(schema, from, path, text = '') {
  const href = relative(from, path)
  return isPicture(path)
    ? schema.nodes.image.create({ src: href, alt: text || describePicture(path), title: '' })
    : schema.text(text || nameOf(path), [schema.marks.link.create({ href })])
}

/** Typing [[ shows the pages, models, plans and pictures whose name holds what is typed next. */
export const linkShortcut = (from, files) => $prose(() => {
  let view, start = null, refused = null
  const list = picker(e => {
    const { state } = view, node = nodeFor(state.schema, from, e.path)
    const tr = state.tr.replaceWith(start, state.selection.from, node)
    close()
    view.dispatch(tr.removeStoredMark(state.schema.marks.link).scrollIntoView())
    view.focus()
  })
  list.node.classList.add('floating')
  function close() { list.node.remove(); start = null }
  function look() {
    const { $from, empty } = view.state.selection
    const typed = empty && view.editable && view.hasFocus() && !$from.parent.type.spec.code
      ? /\[\[([^[\]\ufffc]{0,60})$/.exec($from.parent.textBetween(0, $from.parentOffset, null, '\ufffc')) : null
    if (!typed) { refused = null; close(); return }
    const at = $from.pos - typed[0].length, name = typed[1].trim()
    if (at === refused) return
    const entries = matches(files(), name).filter(f => f.path !== from).map(entry)
    if (/^[^./:][^/:]*$/.test(name) && !files().some(f => isPage(f.path) && nameOf(f.path).toLowerCase() === name.toLowerCase())) {
      const group = groupOf(from)
      entries.push({ path: `/Pages/${group && group + '/'}${name}.md`, label: `New Page “${name}”`, where: group })
    }
    if (!entries.length) { close(); return }
    start = at
    list.show(entries)
    document.body.append(list.node)
    const caret = view.coordsAtPos(at), below = innerHeight - caret.bottom > list.node.offsetHeight + 12
    list.node.style.left = `${Math.max(8, Math.min(innerWidth - list.node.offsetWidth - 8, caret.left))}px`
    list.node.style.top = `${below ? caret.bottom + 5 : caret.top - list.node.offsetHeight - 5}px`
  }
  return new Plugin({
    view: v => { view = v; return { update: look, destroy: close } },
    props: {
      handleKeyDown(v, e) {
        if (start === null || e.metaKey || e.ctrlKey || e.altKey) return false
        if (e.key === 'Escape') { refused = start; close(); return true }
        return list.key(e.key)
      },
      handleDOMEvents: { blur: () => { close(); return false } },
    },
  })
})

/** Adds pictures and links as blocks of their own, next to the block at `pos`. An empty paragraph there is
 * replaced. The cursor goes to a new line below, which is only written once there is text in it. */
function insertBlocks(view, inside, pos, before = false) {
  if (!inside.length) return
  const { state } = view, $pos = state.doc.resolve(Math.min(pos, state.doc.content.size))
  const nodes = [...inside, null].map(n => state.schema.nodes.paragraph.create(null, n))
  const block = $pos.depth ? $pos.node(1) : null
  const empty = block?.type.name === 'paragraph' && block.content.size === 0
  const at = block ? (before && !empty ? $pos.before(1) : $pos.after(1)) : $pos.pos
  const start = empty ? $pos.before(1) : at, tr = state.tr.replaceWith(start, at, nodes)
  tr.setSelection(TextSelection.create(tr.doc, start + nodes.reduce((n, p) => n + p.nodeSize, 0) - 1))
  view.dispatch(tr.scrollIntoView())
  view.focus()
}

const isImage = node => node?.type.name === 'image'

/** WebKit puts letters typed right beside a picture into another block. They get a line of their own here. */
function typeBesidePicture(view, e) {
  const { state } = view, { $from, empty, node } = state.selection, { nodeBefore, parent } = $from
  if (e.inputType !== 'insertText' || !e.data || !(isImage(node) || empty && (isImage(nodeBefore) || isImage($from.nodeAfter)))) return false
  e.preventDefault()
  // Typing replaces a selected picture, as everywhere on the Mac.
  if (node) { view.dispatch(state.tr.insertText(e.data).scrollIntoView()); return true }
  let { tr } = state, alone = parent.type.name === 'paragraph' && (!nodeBefore || !$from.nodeAfter)
  parent.forEach(n => { alone &&= isImage(n) })
  if (alone) {
    const at = nodeBefore ? $from.after() : $from.before()
    tr = tr.insert(at, state.schema.nodes.paragraph.create(null, state.schema.text(e.data)))
    tr.setSelection(TextSelection.create(tr.doc, at + 1 + e.data.length))
  } else tr.insertText(e.data)
  view.dispatch(tr.scrollIntoView())
  return true
}

const LINK = /^!?\[((?:\\.|[^\]\\])*)\]\((\S+)\)$/

/** `bringIn` copies dropped or pasted files into the folder if needed and returns their paths. */
export const incoming = (from, files, bringIn) => [$prose(() => dropCursor({ width: 2, class: 'dropcursor' })), $prose(() => new Plugin({
  props: {
    handleDOMEvents: { beforeinput: typeBesidePicture },
    handleDrop(view, e, slice, moved) {
      if (moved || !e.dataTransfer?.files.length) return false
      e.preventDefault()
      const { schema } = view.state
      const pos = view.posAtCoords({ left: e.clientX, top: e.clientY })?.pos ?? view.state.doc.content.size
      const $pos = view.state.doc.resolve(pos), box = $pos.depth ? view.nodeDOM($pos.before(1))?.getBoundingClientRect?.() : null
      const above = !!box && e.clientY < box.top + box.height / 2
      bringIn('drop').then(paths => insertBlocks(view, paths.map(p => nodeFor(schema, from, p)), pos, above))
      return true
    },
    handlePaste(view, e) {
      const text = e.clipboardData.getData('text/plain').trim(), { schema } = view.state
      if (e.clipboardData.files.length && !text) {
        const { from: pos } = view.state.selection
        bringIn('paste').then(paths => insertBlocks(view, paths.map(p => nodeFor(schema, from, p)), pos))
        return true
      }
      // A Markdown link becomes a link. If it was copied in this app, it gets the right address here.
      const link = LINK.exec(text)
      const path = link && [ANY_PAGE, from].map(p => resolve(link[2], p)).find(p => files().some(f => f.path === p))
      const web = !path && link && !text.startsWith('!') && /^(https?|mailto):/.test(link[2])
      if (!path && !web || view.state.selection.$from.parent.type.spec.code) return false
      const words = link[1].replace(/\\(.)/g, '$1') || (web ? link[2] : '')
      const node = web ? schema.text(words, [schema.marks.link.create({ href: link[2] })]) : nodeFor(schema, from, path, words)
      if (isImage(node)) insertBlocks(view, [node], view.state.selection.from)
      else view.dispatch(view.state.tr.replaceSelectionWith(node, false).scrollIntoView())
      return true
    },
  },
}))]
