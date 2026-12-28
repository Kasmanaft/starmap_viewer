// What the inspector shows. Blood draws it, so it only gets rows: a level, a name and a path.
import { nameOf, resolve } from './links.js'

const plain = text => text.replace(/\s+/g, ' ').trim()

/** `file` is the open or the selected file. It is missing if another app just deleted the open page.
 *  `editor` holds the page at `path`, if one is open. */
export function detailsOf(editor, path, file, find) {
  const outline = [], used = new Set(), rows = []
  editor?.view.state.doc.descendants((node, pos) => {
    // The title is already in the toolbar.
    if (node.type.name === 'heading' && plain(node.textContent) && !(pos === 0 && node.attrs.level === 1)) outline.push({ level: node.attrs.level, name: plain(node.textContent), pos })
    const to = node.marks.find(m => m.type.name === 'link')?.attrs.href
    const target = to && resolve(to, path)
    if (target && find(target)) used.add(target)
  })
  const top = Math.min(...outline.map(h => h.level))
  const add = (name, list) => { if (list.length) rows.push({ level: 0, name }, ...list) }
  const files = paths => paths.map(path => ({ level: 1, name: nameOf(path), path }))
  add('Outline', outline.map(h => ({ ...h, level: h.level - top + 1 })))
  add('Linked From', files(file?.used_by ?? []))
  for (const kind of ['Models', 'Plans']) add(kind, files([...used].filter(p => p.startsWith(`/${kind}/`))))
  return rows
}

export const asLines = rows => rows.map(r => [r.level, plain(r.name), r.path ?? ''].join('\t')).join('\n')
