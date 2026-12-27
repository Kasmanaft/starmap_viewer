import { Editor, defaultValueCtx, editorViewCtx, editorViewOptionsCtx, remarkCtx, remarkStringifyOptionsCtx, rootCtx, serializerCtx } from '@milkdown/kit/core'
import { commonmark } from '@milkdown/kit/preset/commonmark'
import { gfm } from '@milkdown/kit/preset/gfm'
import { history } from '@milkdown/kit/plugin/history'
import { keeper, splitFrontMatter } from './keep.js'

export async function open(root, source, { editable = true } = {}) {
  const [front, body] = splitFrontMatter(source)
  const editor = await Editor.make()
    .config(ctx => {
      ctx.set(rootCtx, root)
      ctx.set(defaultValueCtx, body)
      ctx.set(editorViewOptionsCtx, { editable: () => editable, attributes: { spellcheck: String(editable) } })
      ctx.update(remarkStringifyOptionsCtx, o => ({ ...o, bullet: '-', rule: '-', emphasis: '*', strong: '*', listItemIndent: 'one' }))
    })
    .use(commonmark).use(gfm).use(history)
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
