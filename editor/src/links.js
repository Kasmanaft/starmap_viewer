// Paths inside the Starmap folder, such as "/Pages/Technology/Star gates.md".

export const encode = path => path.split('/').map(p => encodeURIComponent(p).replace(/[()!'*]/g, c => '%' + c.charCodeAt(0).toString(16).toUpperCase())).join('/')

/** The file a link in the page `from` points to, or null for a web address. */
export function resolve(href, from) {
  try {
    const url = new URL(href, 'starmap://folder' + encode(from))
    return url.protocol === 'starmap:' ? decodeURIComponent(url.pathname) : null
  } catch { return null }
}

/** The address of `to` for a link in the page `from`. The same as `relative` in core/organize.blood. */
export function relative(from, to) {
  const a = from.split('/'), b = to.split('/')
  let same = 0
  while (same < a.length - 1 && same < b.length - 1 && a[same] === b[same]) same++
  return '../'.repeat(a.length - 1 - same) + encode(b.slice(same).join('/'))
}

export const nameOf = path => path.split('/').pop().replace(/\.[^.]+$/, '')
/** The folder inside Pages, Pictures and so on, or an empty string. */
export const groupOf = path => path.split('/').slice(2, -1).join('/')

const PICTURE = /^\/(Pictures|Reference)\/.+\.[^./]+$/
export const isPicture = path => PICTURE.test(path)
export const isPage = path => /^\/Pages\/.+\.md$/i.test(path)

/** The description of a picture, made from its file name. */
export function describePicture(path) {
  const words = nameOf(path).replace(/[-_]+/g, ' ')
  return words[0].toUpperCase() + words.slice(1)
}

/** A page in a group. Copied links are written for it, because the page they go to isn't known yet. */
export const ANY_PAGE = '/Pages/Group/Page.md'

export function markdownLink(path) {
  const to = relative(ANY_PAGE, path)
  return isPicture(path) ? `![${describePicture(path)}](${to})` : `[${nameOf(path)}](${to})`
}
