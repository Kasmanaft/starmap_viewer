// An open page. It saves what is typed and notices when another app changes the same file. Nothing
// is ever overwritten without a copy: see section 4 of SPEC.md.
import { comparison } from './compare.js'
import { el } from './library.js'
import { encode } from './links.js'
import { open } from './milkdown.js'

const PAUSE = 1000, LONGEST = 10000
const SAVED = 0, CHANGED = 1
const write = (how, path, text, opened = '') => webkit.messageHandlers.write.postMessage({ how, path, text, opened })

/** The text of a file, or null if there is none. */
export async function read(path) {
  const reply = await fetch(encode(path))
  return reply.ok ? new TextDecoder('utf-8', { ignoreBOM: true }).decode(await reply.arrayBuffer()) : null
}

/** `edited` is called after every change, `gone` is called when the page no longer exists, and `reopen` when it has to be loaded again.
 * With `stays`, a missing file is made again. `name` is what the questions call the page. */
export async function openDocument(path, { exists, files, bringIn, edited, gone, reopen, stays = false, name = 'This page' }) {
  let opened = await read(path) ?? (stays ? '' : null)
  if (opened === null) return null
  const node = el('div', { class: 'page' }), bar = el('div', { class: 'bar', role: 'status' }), article = el('article')
  node.append(article)
  let timer, since = 0, trouble = null, shownTheirs = null, queue = Promise.resolve()

  // Reading and writing the file happens strictly one after the other.
  const inTurn = job => (queue = queue.then(job).catch(e => { console.error(e); say('failed') }))
  const editor = await open(article, opened, {
    from: path,
    exists,
    files,
    bringIn,
    onEdit() {
      edited()
      since ||= Date.now()
      clearTimeout(timer)
      timer = setTimeout(save, Date.now() - since > LONGEST ? 0 : PAUSE)
    },
  })
  // The Markdown as it would be saved now. It can only be read, because everything can be edited in the page.
  const source = {
    on: false,
    async toggle() {
      source.on = !source.on
      showPage()
      source.draw()
      if (!source.on) editor.view.focus({ preventScroll: true })
      scrollTo(0, 0)
    },
    draw() {
      node.querySelector('.markdown')?.remove()
      if (source.on) node.append(el('pre', { class: 'markdown' }, editor.markdown()))
    },
  }
  function save() { return inTurn(store) }
  const unsaved = () => editor.markdown() !== opened

  const words = {
    changed: [`${name} was changed by another app`, ['Keep Mine', keepMine], ['Use Theirs', useTheirs], ['Compare', compare]],
    deleted: [`${name} was deleted by another app`, ['Keep Mine', keepMine], ['Close Page', useTheirs]],
    failed: [`${name} couldn’t be saved`, ['Try Again', save]],
    fixed: [`${name} can only be read here`],
  }
  function say(what) {
    if (what !== 'changed') showPage()
    if (what === trouble) return
    trouble = what
    bar.remove()
    if (!what) return
    const [text, ...buttons] = words[what]
    bar.replaceChildren(el('span', {}, text), ...buttons.map(([name, act]) => { const b = el('button', { type: 'button' }, name); b.onclick = () => answer(act, b); return b }))
    node.prepend(bar)
  }

  /** After an answer, typing goes on where it stopped. */
  async function answer(act, button) {
    await act(button)
    if (!shownTheirs && !trouble && article.isConnected) editor.view.focus()
  }

  async function store() {
    clearTimeout(timer)
    since = 0
    const text = editor.markdown()
    if (text === opened || trouble === 'changed' || trouble === 'deleted') return
    const result = await write('save', path, text, opened)
    if (result === SAVED) { opened = text; say(null) }
    else if (result === CHANGED) await check()
    else say('failed')
  }

  /** Compares the file with what is shown. */
  async function check() {
    const disk = await read(path), text = editor.markdown()
    if (disk === null && stays) {
      const result = await write('create', path, text)
      if (result === SAVED) { opened = text; say(null) } else if (result !== CHANGED) say('failed')
    } else if (disk === opened) {
      if (trouble === 'changed' || trouble === 'deleted') { say(null); await store() }
    } else if (disk === text) { opened = disk; say(null) }
    else if (text !== opened) { say(disk === null ? 'deleted' : 'changed'); if (shownTheirs !== null) await showTheirs() }
    else if (disk === null) gone()
    else take(disk)
  }

  function take(disk) {
    if (!editor.editable) { opened = editor.markdown(); reopen(); return }
    // The block at the top of the window stays where it is.
    const top = [...editor.view.dom.children].find(b => b.getBoundingClientRect().bottom > 0), was = top?.getBoundingClientRect().top
    try { editor.update(disk) } catch (e) { console.warn(e); opened = editor.markdown(); reopen(); return }
    opened = disk
    say(null)
    source.draw()
    if (top?.isConnected && scrollY > 0) scrollBy(0, top.getBoundingClientRect().top - was)
  }

  /** Writes a version that is about to be given up beside the backups. */
  async function setAside(text) { if (await write('aside', path, text) !== SAVED) throw new Error('no copy could be made') }

  function keepMine() {
    return inTurn(async () => {
      const disk = await read(path), mine = editor.markdown()
      if (disk !== null) await setAside(disk)
      const result = await (disk === null ? write('create', path, mine) : write('save', path, mine, disk))
      if (result === SAVED) { opened = mine; say(null) }
      else if (result === CHANGED) await check()
      else say('failed')
    })
  }
  function useTheirs() {
    return inTurn(async () => {
      const disk = await read(path)
      if (unsaved()) await setAside(editor.markdown())
      if (disk === null) { opened = editor.markdown(); say(null); gone() }
      else take(disk)
    })
  }

  async function showTheirs() {
    const theirs = await read(path)
    if (theirs === null) return
    shownTheirs?.remove()
    shownTheirs = comparison(editor.markdown(), theirs)
    article.hidden = true
    node.append(shownTheirs)
  }
  function showPage() {
    shownTheirs?.remove()
    shownTheirs = null
    article.hidden = source.on
    const b = bar.querySelector('button:nth-of-type(3)')
    if (b) b.textContent = 'Compare'
  }
  async function compare(button) {
    if (shownTheirs) { showPage(); editor.view.focus(); return }
    await showTheirs()
    button.textContent = 'Hide Comparison'
  }
  if (!editor.editable) say('fixed')
  return {
    path,
    node,
    editor,
    save,
    check: () => inTurn(check),
    keepMine,
    useTheirs,
    unsaved,
    source,
    get trouble() { return trouble },
    refresh: editor.refresh,
    lock: editor.lock,
    start: editor.start,
    close() { clearTimeout(timer); editor.close() },
    ready: Promise.all([...article.querySelectorAll('img')].map(i => i.decode().catch(() => {}))),
  }
}
