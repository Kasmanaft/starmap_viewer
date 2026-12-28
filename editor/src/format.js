// The commands of the Format menu.
import { commandsCtx } from '@milkdown/kit/core'
import { removeLinkCommand, setLinkCommand, toggleBulletListCommand, toggleEmphasisCommand, toggleInlineCodeCommand, toggleOrderedListCommand, toggleStrongCommand, turnIntoTextCommand, wrapInHeadingCommand } from '@milkdown/kit/preset/commonmark'
import { addColAfterCommand, addColBeforeCommand, addRowAfterCommand, addRowBeforeCommand, insertTableCommand, toggleStrikethroughCommand, toggleTaskListCommand } from '@milkdown/kit/preset/gfm'
import { setBlockType } from '@milkdown/kit/prose/commands'
import { InputRule } from '@milkdown/kit/prose/inputrules'
import { TextSelection } from '@milkdown/kit/prose/state'
import { canQuote, quoteAt, removeQuote, setSource, startQuote } from './quote.js'
import { deleteColumn, deleteRow, deleteTable } from '@milkdown/kit/prose/tables'
import { $inputRule } from '@milkdown/kit/utils'

/** A divider with a line below it, where the cursor goes. An empty line isn't written to the file.
 *  `typed` means that the paragraph up to the cursor is only the shortcut for a divider. */
function addDivider(state, typed) {
  const { hr, paragraph } = state.schema.nodes, { $from } = state.selection
  if (!$from.depth) return null
  const block = $from.parent, index = $from.index(-1), instead = typed || !block.content.size
  if (block.type !== paragraph && instead || !$from.node(-1).canReplaceWith(instead ? index : index + 1, index + 1, hr)) return null
  const rest = typed ? block.content.cut($from.parentOffset) : null, at = instead ? $from.before() : $from.after()
  const tr = state.tr.replaceWith(at, $from.after(), [hr.create(), paragraph.create(null, rest)])
  return tr.setSelection(TextSelection.create(tr.doc, at + 2)).scrollIntoView()
}
/** `---` becomes a divider. */
export const dividerShortcut = $inputRule(() => new InputRule(/^(?:---|___\s|\*\*\*\s)$/, state => addDivider(state, true)))

const commands = {
  h1: [wrapInHeadingCommand, 1],
  h2: [wrapInHeadingCommand, 2],
  h3: [wrapInHeadingCommand, 3],
  h4: [wrapInHeadingCommand, 4],
  body: [turnIntoTextCommand],
  bold: [toggleStrongCommand],
  italic: [toggleEmphasisCommand],
  strikethrough: [toggleStrikethroughCommand],
  code: [toggleInlineCodeCommand],
  bullets: [toggleBulletListCommand],
  numbers: [toggleOrderedListCommand],
  checklist: [toggleTaskListCommand],
  table: [insertTableCommand, { row: 3, col: 3 }],
  rowAbove: [addRowBeforeCommand],
  rowBelow: [addRowAfterCommand],
  columnBefore: [addColBeforeCommand],
  columnAfter: [addColAfterCommand],
}
const direct = {
  deleteRow, deleteColumn, deleteTable,
  divider(state, dispatch) { const tr = addDivider(state, false); if (tr) dispatch(tr); return !!tr },
}

const MARKS = { bold: 'strong', italic: 'emphasis', strikethrough: 'strike_through', code: 'inlineCode', link: 'link' }

/** Which commands already apply to the selection, and which are not possible there, such as a heading in a table. */
export function formatsOf(state) {
  const { doc, schema, selection: { $from, from, to } } = state, { parent } = $from
  const on = Object.keys(MARKS).filter(m => doc.rangeHasMark(from, to, schema.marks[MARKS[m]]))
  const off = canQuote(state) ? [] : ['quote']
  if (quoteAt(state)) on.push('quote')
  if (parent.type === schema.nodes.heading) on.push(`h${parent.attrs.level}`)
  else if (!setBlockType(schema.nodes.heading, { level: 2 })(state)) off.push('h1', 'h2', 'h3', 'h4')
  return { on, off }
}

export function format(ctx, view, name, value) {
  const run = (command, payload) => ctx.get(commandsCtx).call(command.key, payload)
  if (name === 'link') return value ? run(setLinkCommand, { href: value }) : run(removeLinkCommand)
  if (name === 'quote') return startQuote(view)
  if (name === 'unquote') return removeQuote(view)
  if (name === 'source') return setSource(view, ...value)
  if (direct[name]) return direct[name](view.state, view.dispatch)
  return commands[name] ? run(...commands[name]) : false
}
