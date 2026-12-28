import { Editor, defaultValueCtx, editorViewCtx, editorViewOptionsCtx, parserCtx, remarkCtx, remarkStringifyOptionsCtx, rootCtx, serializerCtx } from '@milkdown/kit/core'
import { commonmark, imageSchema, insertHrInputRule, remarkPreserveEmptyLinePlugin, syncHeadingIdPlugin } from '@milkdown/kit/preset/commonmark'
import { gfm, taskCheckboxPlugin } from '@milkdown/kit/preset/gfm'
import { history } from '@milkdown/kit/plugin/history'
import { closeHistory } from '@milkdown/kit/prose/history'
import { Plugin, TextSelection } from '@milkdown/kit/prose/state'
import { Decoration, DecorationSet } from '@milkdown/kit/prose/view'
import { $prose, $view } from '@milkdown/kit/utils'
import { dividerShortcut, format } from './format.js'
import { incoming, linkShortcut } from './insert.js'
import { keeper, splitFrontMatter } from './keep.js'
import { encode, nameOf, resolve } from './links.js'
import { quoteAt, quoteSources } from './quote.js'

/** A picture with its description as a caption. One from the web would need the network, so it is only a link. */
const picture = from => $view(imageSchema.node, () => node => {
  const { src, alt } = node.attrs, to = resolve(src, from)
  const dom = document.createElement('span'), caption = document.createElement(to ? 'span' : 'a')
  dom.className = 'picture'
  // A click opens the picture. The editor must not take the focus first, or the page would jump.
  dom.addEventListener('mousedown', e => { if (e.button === 0) e.preventDefault() })
  caption.className = 'caption'
  caption.textContent = alt || (to ? '' : src)
  if (to) {
    const img = dom.appendChild(document.createElement('img'))
    img.src = encode(to)
    img.alt = alt
    img.onerror = () => { img.remove(); caption.textContent = `“${nameOf(to)}” doesn’t exist` }
  } else caption.href = src
  if (caption.textContent || to) dom.append(caption)
  return { dom }
})

/** Marks links to files that don't exist. */
const missingLinks = (from, exists) => $prose(() => new Plugin({
  props: {
    decorations(state) {
      const found = []
      state.doc.descendants((node, at) => {
        const link = node.marks.find(m => m.type.name === 'link'), to = link && resolve(link.attrs.href, from)
        if (to && !exists(to)) found.push(Decoration.inline(at, at + node.nodeSize, { class: 'missing', title: `“${nameOf(to)}” doesn’t exist` }))
      })
      return DecorationSet.create(state.doc, found)
    },
  },
}))

// The first two change the document on their own: one writes <br /> for every empty line, the other
// gives headings an id that nothing here uses. The last one leaves no line below a divider.
const quiet = new Set([remarkPreserveEmptyLinePlugin, syncHeadingIdPlugin, insertHrInputRule].flat())

/**
 * Shows Markdown in `root`. `from` is the page's own path, for its links and pictures. `files` returns
 * everything in the folder, `bringIn` copies dropped files, and `onEdit` is called after every change.
 */
export async function open(root, source, { from = '/Pages/Page.md', exists = () => true, files = () => [], bringIn = async () => [], onEdit = () => {} } = {}) {
  let editable = true, locked = false
  const edits = $prose(() => new Plugin({ view: () => ({ update: (view, was) => { if (view.state.doc !== was.doc) onEdit() } }) }))
  const editor = await Editor.make()
    .config(ctx => {
      ctx.set(rootCtx, root)
      ctx.set(defaultValueCtx, splitFrontMatter(source)[1])
      ctx.set(editorViewOptionsCtx, { editable: () => editable && !locked, attributes: { spellcheck: 'true' } })
      ctx.update(remarkStringifyOptionsCtx, o => ({ ...o, bullet: '-', rule: '-', emphasis: '*', strong: '*', listItemIndent: 'one' }))
    })
    .use([...commonmark, ...gfm].flat().filter(p => !quiet.has(p))).use(history).use(taskCheckboxPlugin).use(picture(from)).use(missingLinks(from, exists)).use(quoteSources).use(dividerShortcut).use(linkShortcut(from, files)).use(incoming(from, files, bringIn)).use(edits)
    .create()
  const { ctx } = editor
  const view = ctx.get(editorViewCtx)
  const serialize = ctx.get(serializerCtx)
  const write = node => serialize(view.state.schema.topNodeType.create(null, node)).trimEnd()

  let front, keep
  /** From now on, `text` is the original that edits are compared with. */
  function base(text) {
    const [head, body] = splitFrontMatter(text)
    const blocks = ctx.get(remarkCtx).parse(body).children.filter(n => n.type !== 'definition')
    front = head
    keep = keeper(body, blocks.map(n => [n.position.start.offset, n.position.end.offset]), view.state.doc, write)
  }
  const markdown = () => front + keep(view.state.doc)
  // A page that can't be written back exactly as it was is only shown.
  try { base(source); editable = markdown() === source } catch { editable = false; front = ''; keep = () => source }
  if (!editable) view.setProps({})

  return {
    view,
    markdown,
    get editable() { return editable && !locked },
    /** Nothing can be typed until the returned function is called. */
    lock() {
      locked = true
      view.setProps({})
      return () => { locked = false; view.setProps({}) }
    },
    /** A right click on an empty line selects its line break too, and typing would then join it with the next line. */
    cursorAt(left, top) {
      const at = view.posAtCoords({ left, top })
      if (!at) return
      view.focus()
      view.dispatch(view.state.tr.setSelection(TextSelection.near(view.state.doc.resolve(at.pos))))
    },
    /** Puts the cursor on a new line at the end. The line is only written once there is text in it. */
    start() {
      const end = view.state.doc.content.size, tr = view.state.tr.insert(end, view.state.schema.nodes.paragraph.create())
      view.dispatch(tr.setSelection(TextSelection.create(tr.doc, end + 1)).setMeta('addToHistory', false))
      view.focus()
    },
    /** Puts the cursor behind the last letter. */
    end() {
      view.dispatch(view.state.tr.setSelection(TextSelection.atEnd(view.state.doc)).scrollIntoView())
      view.focus()
    },
    /** Undo brings everything back, also what was typed just before. */
    clear: () => view.dispatch(closeHistory(view.state.tr).delete(0, view.state.doc.content.size)),
    plain: () => front + serialize(view.state.doc),
    /** Shows a newer version from disk. The cursor and everything that is the same stay in place. */
    update(text) {
      const doc = ctx.get(parserCtx)(splitFrontMatter(text)[1])
      const start = view.state.doc.content.findDiffStart(doc.content)
      if (start !== null) {
        let { a, b } = view.state.doc.content.findDiffEnd(doc.content)
        const overlap = start - Math.min(a, b)
        if (overlap > 0) { a += overlap; b += overlap }
        view.dispatch(view.state.tr.replace(start, a, doc.slice(start, b)).setMeta('addToHistory', false))
      }
      if (!view.state.doc.eq(doc)) throw new Error('the new version does not fit')
      base(text)
      if (markdown() !== text) throw new Error('the new version cannot be written back')
    },
    /** Draws the links again, after files came or went. */
    refresh: () => view.dispatch(view.state.tr),
    format: (name, value) => { view.focus(); return format(ctx, view, name, value) },
    /** The author and address of the quote around the cursor, or null. */
    quote: () => quoteAt(view.state),
    close: () => editor.destroy(),
  }
}
