import { Editor, defaultValueCtx, editorViewCtx, editorViewOptionsCtx, remarkCtx, remarkStringifyOptionsCtx, rootCtx, serializerCtx } from '@milkdown/kit/core'
import { commonmark, imageSchema } from '@milkdown/kit/preset/commonmark'
import { gfm } from '@milkdown/kit/preset/gfm'
import { history } from '@milkdown/kit/plugin/history'
import { Plugin } from '@milkdown/kit/prose/state'
import { Decoration, DecorationSet } from '@milkdown/kit/prose/view'
import { $prose, $view } from '@milkdown/kit/utils'
import { keeper, splitFrontMatter } from './keep.js'
import { encode, nameOf, resolve } from './links.js'

/** A picture with its description as a caption. One from the web would need the network, so it is only a link. */
const picture = from => $view(imageSchema.node, () => node => {
  const { src, alt } = node.attrs, to = resolve(src, from)
  const dom = document.createElement('span'), caption = document.createElement(to ? 'span' : 'a')
  dom.className = 'picture'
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

/** Shows Markdown in `root`. `from` is the page's own path, for its links and pictures. */
export async function open(root, source, { editable = true, from = '/Pages/Page.md', exists = () => true } = {}) {
  const [front, body] = splitFrontMatter(source)
  const editor = await Editor.make()
    .config(ctx => {
      ctx.set(rootCtx, root)
      ctx.set(defaultValueCtx, body)
      ctx.set(editorViewOptionsCtx, { editable: () => editable, attributes: { spellcheck: String(editable) } })
      ctx.update(remarkStringifyOptionsCtx, o => ({ ...o, bullet: '-', rule: '-', emphasis: '*', strong: '*', listItemIndent: 'one' }))
    })
    .use(commonmark).use(gfm).use(history).use(picture(from)).use(missingLinks(from, exists))
    .create()
  const { ctx } = editor
  const view = ctx.get(editorViewCtx)
  const serialize = ctx.get(serializerCtx)
  const ranges = ctx.get(remarkCtx).parse(body).children.map(n => [n.position.start.offset, n.position.end.offset])
  const all = doc => front + serialize(doc)
  const write = node => serialize(view.state.schema.topNodeType.create(null, node)).trimEnd()
  const keep = keeper(body, ranges, view.state.doc, write)
  return { view, plain: () => all(view.state.doc), markdown: () => front + keep(view.state.doc), close: () => editor.destroy() }
}
