import { build } from 'esbuild'
import { cpSync, mkdirSync } from 'node:fs'

mkdirSync('dist', { recursive: true })
for (const f of ['index.html', 'page.css', 'selftest.html']) cpSync(`src/${f}`, `dist/${f}`)
await build({ entryPoints: ['src/page.js', 'src/selftest.js'], bundle: true, minify: true, format: 'iife', target: 'safari18', outdir: 'dist', logLevel: 'info' })
