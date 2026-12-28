// Keeps edits small. A block that was not edited keeps its original text, byte for byte. Only an
// edited block is written again by the editor library.

/** Splits off a byte order mark and front matter, which the editor never sees. */
export function splitFrontMatter(source) {
  const [front] = /^\uFEFF?(---\r?\n[\s\S]*?\n---\r?\n)?/.exec(source)
  return [front, source.slice(front.length)]
}

const cells = line => line.trim().replace(/\s*(?<!\\)\|\s*/g, ' | ').trim()
const rows = table => table.trim().split(/\r?\n/).map((line, i) => i === 1 ? cells(line).replace(/-+/g, '---') : cells(line))

/** An edited table keeps the original text of every row that was not edited. */
function keepRows(original, was, now) {
  const text = original.split(/\r?\n/), a = rows(was), b = rows(now), line = original.includes('\r\n') ? '\r\n' : '\n'
  if (text.length !== a.length) return b.join(line)
  let start = 0, end = 0
  while (start < a.length && start < b.length && a[start] === b[start]) start++
  while (end < a.length - start && end < b.length - start && a[a.length - 1 - end] === b[b.length - 1 - end]) end++
  return b.map((row, i) => {
    const j = i < start ? i : i >= b.length - end ? i - b.length + a.length : a.length === b.length && a[i] === row ? i : -1
    return j < 0 ? row : text[j]
  }).join(line)
}

const isEmpty = node => node.type.name === 'paragraph' && node.content.size === 0

/**
 * `ranges` holds the [start, end] of every top-level block in `body`, and `doc` is the editor's
 * document as it was right after loading. Returns a function from a later document to Markdown.
 */
export function keeper(body, ranges, doc, write) {
  // An empty file still has an empty paragraph in the editor.
  const before = ranges.length ? doc.content.content : doc.content.content.filter(n => !isEmpty(n))
  if (ranges.length !== before.length) throw new Error(`${ranges.length} blocks in the file, ${before.length} in the editor`)
  const text = i => body.slice(...ranges[i])
  const gap = i => body.slice(i === 0 ? 0 : ranges[i - 1][1], i === ranges.length ? body.length : ranges[i][0])
  const say = body.includes('\r\n') ? node => write(node).replace(/\r?\n/g, '\r\n') : write
  const blank = body.includes('\r\n') ? '\r\n\r\n' : '\n\n'
  // Between blocks there can be link definitions. They stay, also when the blocks around them go.
  const rest = (from, to) => {
    const kept = []
    for (let i = from; i < to; i++) if (/\S/.test(gap(i))) kept.push(gap(i).trim())
    return kept.map(t => blank + t).join('')
  }

  return later => {
    // An empty paragraph is only a place to type. Markdown has no way to write it.
    const now = later.content.content.filter(n => !isEmpty(n))
    // Pairs every untouched block with its original, in order.
    const from = new Array(now.length).fill(-1)
    let next = 0
    for (let i = 0; i < now.length; i++) {
      for (let j = next; j < before.length; j++) {
        if (now[i] === before[j] || (j === next && now[i].eq(before[j]))) { from[i] = j; next = j + 1; break }
      }
    }
    let out = '', last = -1
    const add = part => { out += out ? part : part.trimStart() }
    for (let i = 0; i < now.length; i++) {
      if (from[i] < 0) {
        // A run of edited blocks that replaces as many originals keeps the spacing between them.
        let end = i
        while (end < now.length && from[end] < 0) end++
        const until = end < now.length ? from[end] : before.length
        const same = until - last - 1 === end - i
        const first = last + 1
        for (; i < end; i++) {
          if (!same) { add(blank + say(now[i])); continue }
          const j = ++last, a = say(before[j]), b = say(now[i])
          out += gap(j) + (a === b ? text(j) : now[i].type.name === 'table' && before[j].type.name === 'table' ? keepRows(text(j), a, b) : b)
        }
        i--
        if (!same) {
          add(rest(first + 1, until))
          last = until - 1
        }
        continue
      }
      const j = from[i]
      if (j === last + 1) out += gap(j)
      else add(rest(last + 1, j + 1) + blank)
      out += text(j)
      last = j
    }
    if (last < before.length - 1) add(rest(last + 1, before.length))
    out += gap(before.length)
    return out && !body.trim() ? out.trimEnd() + '\n' : out
  }
}
