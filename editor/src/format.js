// The commands of the Format menu.
import { commandsCtx } from '@milkdown/kit/core'
import { insertHrCommand, removeLinkCommand, setLinkCommand, toggleBlockquoteCommand, toggleBulletListCommand, toggleEmphasisCommand, toggleInlineCodeCommand, toggleOrderedListCommand, toggleStrongCommand, turnIntoTextCommand, wrapInHeadingCommand } from '@milkdown/kit/preset/commonmark'
import { addColAfterCommand, addColBeforeCommand, addRowAfterCommand, addRowBeforeCommand, insertTableCommand, toggleStrikethroughCommand, toggleTaskListCommand } from '@milkdown/kit/preset/gfm'
import { deleteColumn, deleteRow, deleteTable } from '@milkdown/kit/prose/tables'

const commands = {
  title: [wrapInHeadingCommand, 1],
  heading: [wrapInHeadingCommand, 2],
  subheading: [wrapInHeadingCommand, 3],
  body: [turnIntoTextCommand],
  bold: [toggleStrongCommand],
  italic: [toggleEmphasisCommand],
  strikethrough: [toggleStrikethroughCommand],
  code: [toggleInlineCodeCommand],
  bullets: [toggleBulletListCommand],
  numbers: [toggleOrderedListCommand],
  checklist: [toggleTaskListCommand],
  quote: [toggleBlockquoteCommand],
  divider: [insertHrCommand],
  table: [insertTableCommand, { row: 3, col: 3 }],
  rowAbove: [addRowBeforeCommand],
  rowBelow: [addRowAfterCommand],
  columnBefore: [addColBeforeCommand],
  columnAfter: [addColAfterCommand],
}
const direct = { deleteRow, deleteColumn, deleteTable }

export function format(ctx, view, name, value) {
  const run = (command, payload) => ctx.get(commandsCtx).call(command.key, payload)
  if (name === 'link') return value ? run(setLinkCommand, { href: value }) : run(removeLinkCommand)
  if (direct[name]) return direct[name](view.state, view.dispatch)
  return commands[name] ? run(...commands[name]) : false
}
