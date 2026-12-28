// Shows two versions of a page beside each other, but only the places where they differ.
import { el } from './library.js'

/** Splits two lists into parts that are the same and parts that differ: [same, from a, from b]. */
export function align(a, b) {
  if (a.length * b.length > 4e6) return [[false, a, b]]
  // The length of the longest common part, counted from the end.
  const best = Array.from({ length: a.length + 1 }, () => new Uint16Array(b.length + 1))
  for (let i = a.length - 1; i >= 0; i--)
    for (let j = b.length - 1; j >= 0; j--)
      best[i][j] = a[i] === b[j] ? best[i + 1][j + 1] + 1 : Math.max(best[i + 1][j], best[i][j + 1])
  const parts = []
  let i = 0, j = 0
  while (i < a.length || j < b.length) {
    const same = i < a.length && j < b.length && a[i] === b[j]
    if (parts.at(-1)?.[0] !== same) parts.push([same, [], []])
    const [, x, y] = parts.at(-1)
    if (same) { x.push(a[i++]); y.push(b[j++]) }
    else if (j >= b.length || (i < a.length && best[i + 1][j] >= best[i][j + 1])) x.push(a[i++])
    else y.push(b[j++])
  }
  return parts
}

export function comparison(mine, theirs) {
  const rows = align(mine.split(/\r?\n/), theirs.split(/\r?\n/))
    .filter(([same]) => !same)
    .map(([, x, y]) => [x.join('\n').trim(), y.join('\n').trim()])
    .filter(([x, y]) => x !== y)
  const cells = rows.flatMap(([x, y]) => {
    const words = align(x.split(/(\s+)/), y.split(/(\s+)/))
    return [1, 2].map(side => el('div', { class: 'version' }, ...words.map(part => {
      const text = part[side].join('')
      return part[0] || !text ? text : el('mark', {}, text)
    })))
  })
  return el('div', { class: 'compare' }, el('div', { class: 'side' }, 'Mine'), el('div', { class: 'side' }, 'Theirs'),
    ...(cells.length ? cells : [el('div', {}, 'Only the spacing is different')]))
}
