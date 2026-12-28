// The commands of the Format menu.
import { commandsCtx } from '@milkdown/kit/core'
import { insertHrCommand, removeLinkCommand, setLinkCommand, toggleBulletListCommand, toggleEmphasisCommand, toggleInlineCodeCommand, toggleOrderedListCommand, toggleStrongCommand, turnIntoTextCommand, wrapInHeadingCommand } from '@milkdown/kit/preset/commonmark'
import { addColAfterCommand, addColBeforeCommand, addRowAfterCommand, addRowBeforeCommand, insertTableCommand, toggleStrikethroughCommand, toggleTaskListCommand } from '@milkdown/kit/preset/gfm'
import { setBlockType } from '@milkdown/kit/prose/commands'
import { canQuote, quoteAt, removeQuote, setSource, startQuote } from './quote.js'
import { deleteColumn, deleteRow, deleteTable } from '@milkdown/kit/prose/tables'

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
  divider: [insertHrCommand],
  table: [insertTableCommand, { row: 3, col: 3 }],
  rowAbove: [addRowBeforeCommand],
  rowBelow: [addRowAfterCommand],
  columnBefore: [addColBeforeCommand],
  columnAfter: [addColAfterCommand],
}
const direct = { deleteRow, deleteColumn, deleteTable }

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
