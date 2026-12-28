// Paths inside the Starmap folder, such as "/Pages/Technology/Star gates.md".

export const encode = path => path.split('/').map(encodeURIComponent).join('/')

/** The file a link in the page `from` points to, or null for a web address. */
export function resolve(href, from) {
  try {
    const url = new URL(href, 'starmap://folder' + encode(from))
    return url.protocol === 'starmap:' ? decodeURIComponent(url.pathname) : null
  } catch { return null }
}

export const nameOf = path => path.split('/').pop().replace(/\.[^.]+$/, '')

const PICTURE = /^\/(Pictures|Reference)\/.+\.[^./]+$/
export const isPicture = path => PICTURE.test(path)

/** A Markdown link to a file, for a page in one of the groups inside Pages. */
export function markdownLink(path) {
  const name = nameOf(path), words = name.replace(/[-_]+/g, ' ')
  const to = encode(path.startsWith('/Pages/') ? path.replace('/Pages', '..') : '../..' + path)
  return isPicture(path) ? `![${words[0].toUpperCase() + words.slice(1)}](${to})` : `[${name}](${to})`
}
