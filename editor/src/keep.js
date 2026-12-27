// Keeps edits small. A block that was not edited keeps its original text, byte for byte. Only an
// edited block is written again by the editor library.

/** Splits off front matter, which the editor never sees. */
export function splitFrontMatter(source) {
  const m = /^---\n[\s\S]*?\n---\n/.exec(source)
  return m ? [m[0], source.slice(m[0].length)] : ['', source]
}

const cells = line => line.trim().replace(/\s*(?<!\\)\|\s*/g, ' | ').trim()
const rows = table => table.trim().split('\n').map((line, i) => i === 1 ? cells(line).replace(/-+/g, '---') : cells(line))

/** An edited table keeps the original text of every row that was not edited. */
function keepRows(original, was, now) {
  const text = original.split('\n'), a = rows(was), b = rows(now)
  if (text.length !== a.length) return b.join('\n')
  let start = 0, end = 0
  while (start < a.length && start < b.length && a[start] === b[start]) start++
  while (end < a.length - start && end < b.length - start && a[a.length - 1 - end] === b[b.length - 1 - end]) end++
  return b.map((row, i) => {
    const j = i < start ? i : i >= b.length - end ? i - b.length + a.length : a.length === b.length && a[i] === row ? i : -1
    return j < 0 ? row : text[j]
  }).join('\n')
}

/**
 * `ranges` holds the [start, end] of every top-level block in `body`, and `doc` is the editor's
 * document as it was right after loading. Returns a function from a later document to Markdown.
 */
export function keeper(body, ranges, doc, write) {
  if (ranges.length !== doc.childCount) throw new Error(`${ranges.length} blocks in the file, ${doc.childCount} in the editor`)
  const before = doc.content.content
  const text = i => body.slice(...ranges[i])
  const gap = i => body.slice(i === 0 ? 0 : ranges[i - 1][1], i === ranges.length ? body.length : ranges[i][0])

  return later => {
    const now = later.content.content
    // Pairs every untouched block with its original, in order.
    const from = new Array(now.length).fill(-1)
    let next = 0
    for (let i = 0; i < now.length; i++) {
      for (let j = next; j < before.length; j++) {
        if (now[i] === before[j] || (j === next && now[i].eq(before[j]))) { from[i] = j; next = j + 1; break }
      }
    }
    // A run of edited blocks that replaces as many originals keeps the spacing between them.
    let out = '', last = -1
    for (let i = 0; i < now.length; i++) {
      if (from[i] < 0) {
        let end = i
        while (end < now.length && from[end] < 0) end++
        const until = end < now.length ? from[end] : before.length
        const same = until - last - 1 === end - i
        for (; i < end; i++) {
          const j = same ? ++last : -1
          out += (same ? gap(j) : out ? '\n\n' : '') + (same && now[i].type.name === 'table' && before[j].type.name === 'table'
            ? keepRows(text(j), write(before[j]), write(now[i]))
            : write(now[i]))
        }
        i--
        if (!same) last = until - 1
        continue
      }
      const j = from[i]
      out += j === last + 1 ? gap(j) : out ? '\n\n' : ''
      out += text(j)
      last = j
    }
    return out + gap(before.length)
  }
}
