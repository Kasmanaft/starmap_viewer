// Quotes, and who said them. Markdown has no field for that, so the last line of a quote names its
// source, as "— Author", with a link if there is a web address.
import { lift, wrapIn } from '@milkdown/kit/prose/commands'
import { Plugin, TextSelection } from '@milkdown/kit/prose/state'
import { Decoration, DecorationSet } from '@milkdown/kit/prose/view'
import { $prose } from '@milkdown/kit/utils'

const DASH = /^—\s*/
const hostOf = url => { try { return new URL(url).host.replace(/^www\./, '') || url } catch { return url } }

/** The last line of a quote that has text in it, and whether that line names the source. */
function lastLine(quote) {
  let last = null
  quote.forEach((node, offset, index) => { if (node.textContent.trim()) last = { node, offset, named: index > 0 && node.type.name === 'paragraph' && DASH.test(node.textContent) } })
  return last
}

/** The quote around the cursor with its author and address, or null. */
export function quoteAt({ schema, selection: { $from } }) {
  let depth = $from.depth
  while (depth && $from.node(depth).type !== schema.nodes.blockquote) depth--
  if (!depth) return null
  const quote = $from.node(depth), start = $from.start(depth), last = lastLine(quote)
  const end = start + (last ? last.offset + last.node.nodeSize : quote.content.size)
  if (!last?.named) return { author: '', url: '', from: end, to: end }
  let url = ''
  last.node.descendants(n => { url ||= n.marks.find(m => m.type === schema.marks.link)?.attrs.href ?? '' })
  const name = last.node.textContent.replace(DASH, '')
  return { author: url && name === hostOf(url) ? '' : name, url, from: start + last.offset, to: end }
}

export const canQuote = state => !!quoteAt(state) || wrapIn(state.schema.nodes.blockquote)(state)
export const startQuote = view => wrapIn(view.state.schema.nodes.blockquote)(view.state, view.dispatch)

/** Writes the source below the quote. Without an author and an address there is no such line. */
export function setSource(view, author, url) {
  const { schema, selection, tr } = view.state, quote = quoteAt(view.state)
  if (!quote) return
  if (url && !/^(https?:|mailto:)/i.test(url)) url = 'https://' + url
  if (author !== quote.author || url !== quote.url) {
    const link = url ? [schema.marks.link.create({ href: url })] : []
    const name = author || (url && hostOf(url))
    tr.replaceWith(quote.from, quote.to, name ? schema.nodes.paragraph.create(null, [schema.text('— '), schema.text(name, link)]) : [])
  }
  // Typing goes on at the end of the quoted text.
  const at = Math.min(selection.to, quote.from)
  view.dispatch(tr.setSelection(TextSelection.near(tr.doc.resolve(at), -1)))
}

/** Back to normal text, without the line that names the source. */
export function removeQuote(view) {
  setSource(view, '', '')
  const { state } = view, quote = quoteAt(state)
  if (!quote) return
  const { $from } = state.selection
  let depth = $from.depth
  while ($from.node(depth).type !== state.schema.nodes.blockquote) depth--
  // Every part of the quote comes out, not only the one with the cursor.
  const all = state.apply(state.tr.setSelection(TextSelection.between(state.doc.resolve($from.start(depth)), state.doc.resolve($from.end(depth)))))
  lift(all, tr => {
    const out = state.tr
    tr.steps.forEach(s => out.step(s))
    view.dispatch(out)
  })
}

/** The source looks quieter than the quote itself. */
export const quoteSources = $prose(() => new Plugin({
  props: {
    decorations(state) {
      const found = []
      state.doc.descendants((node, at) => {
        const last = node.type.name === 'blockquote' && lastLine(node)
        if (last?.named) found.push(Decoration.node(at + 1 + last.offset, at + 1 + last.offset + last.node.nodeSize, { class: 'source' }))
      })
      return DecorationSet.create(state.doc, found)
    },
  },
}))
