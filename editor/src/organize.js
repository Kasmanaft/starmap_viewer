// Making, renaming, moving and deleting pages. Blood changes the files and all the links.
import { groupOf, isPage, nameOf } from './links.js'

export const TAKEN = 1
const FAILED = 2, LINKS_LEFT = 3
const write = (how, path, text = '') => webkit.messageHandlers.write.postMessage({ how, path, text, opened: '' })
export const pathFor = (group, name) => `/Pages/${group && group + '/'}${name}.md`

/** `wiki` is made in page.js. */
export function organizer(wiki) {
  /** Where renamed pages are now, so that going back still finds them. */
  const moved = new Map()
  let working = Promise.resolve()
  const ask = question => webkit.messageHandlers.act.postMessage({ do: 'ask', ...question })
  const tell = (title, info) => ask({ title, info })
  const taken = path => tell(`A page named “${nameOf(path)}” already exists${groupOf(path) && ` in “${groupOf(path)}”`}`, 'Choose another name.')

  /** Runs one change at a time. Until it is done, changes in the folder are not looked at. */
  function alone(job) {
    const mine = working.then(job)
    working = mine.catch(e => console.error(e))
    return mine
  }
  /** Everything has to be on disk before a file moves. */
  async function settled(path) {
    const open = await wiki.finish()
    if (!open.length) return true
    const other = open.find(o => o.path === path) ?? open[0]
    await tell(`“${nameOf(other.path)}” has changes that aren’t saved yet`, 'Open the page and answer the question at the top first.')
    return false
  }

  const make = path => alone(async () => {
    const result = await write('new', path)
    if (result === FAILED) await tell(`“${nameOf(path)}” couldn’t be created`)
    return result
  })
  const move = (from, to) => alone(async () => {
    if (from === to || !await settled(from)) return 0
    const unlock = wiki.lock()
    const result = await write('move', from, to)
    if (result === FAILED) await tell(`“${nameOf(from)}” couldn’t be moved`)
    if (result === LINKS_LEFT) await tell(`Some links to “${nameOf(from)}” couldn’t be updated`, 'They still use the old name.')
    if (result === TAKEN || result === FAILED) { unlock(); return result }
    moved.delete(to)
    moved.set(from, to)
    if (wiki.here() === from) wiki.replace(to); else unlock()
    return result
  })

  return {
    get done() { return working },
    /** The present path of a page that was renamed, or the same path. */
    now(path, exists) {
      for (let i = 0; i < 50 && !exists(path) && moved.has(path); i++) path = moved.get(path)
      return path
    },
    make,
    async newPage() {
      const groups = wiki.groups(), here = wiki.here()
      let name = '', group = isPage(here) ? groupOf(here) : ''
      for (;;) {
        const answer = await ask({ title: 'New Page', ok: 'Create', name, groups, group })
        if (!answer) return
        ;({ name, group } = answer)
        const path = pathFor(group, name), result = await make(path)
        if (result === 0) { wiki.begin(path); return }
        if (result !== TAKEN) return
        await taken(path)
      }
    },
    async rename(path) {
      let name = nameOf(path)
      for (;;) {
        const answer = await ask({ title: `Rename “${nameOf(path)}”`, ok: 'Rename', name })
        if (!answer) return
        name = answer.name
        const to = pathFor(groupOf(path), name)
        if (await move(path, to) !== TAKEN) return
        await taken(to)
      }
    },
    async moveTo(path, group) {
      if (group === null) {
        const answer = await ask({ title: 'New Group', info: `“${nameOf(path)}” moves into it.`, ok: 'Create', name: '' })
        if (!answer) return
        group = answer.name
      }
      const to = pathFor(group, nameOf(path))
      if (await move(path, to) === TAKEN) await taken(to)
    },
    async trash(path) {
      const links = wiki.find(path)?.used_by.length ?? 0
      if (links && !await ask({ title: `Move “${nameOf(path)}” to the Trash?`, info: links === 1 ? 'One page links to it.' : `${links} pages link to it.`, ok: 'Move to Trash' })) return
      await alone(async () => {
        if (!await settled(path)) return
        const unlock = wiki.lock()
        const why = await webkit.messageHandlers.act.postMessage({ do: 'trash', path })
        if (why != null) { unlock(); await tell(`“${nameOf(path)}” couldn’t be moved to the Trash`, why); return }
        if (wiki.here() === path) wiki.replace('/Pages/Home.md'); else unlock()
      })
    },
  }
}
