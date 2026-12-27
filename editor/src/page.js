// Shows one page. Editing stays off until milestone 2, apart from tests with ?edit.
import { open } from './milkdown.js'

const query = new URLSearchParams(location.search)
const page = query.get('page')

// Links and pictures in a page are relative to the page's own file.
const base = document.createElement('base')
base.href = page.split('/').map(encodeURIComponent).join('/')
document.head.append(base)

fetch(base.href)
  .then(reply => reply.text())
  .then(source => open(document.querySelector('main'), source, { editable: query.has('edit') }))
