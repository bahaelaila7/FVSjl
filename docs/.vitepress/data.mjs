// What the tooltips say: the glossary, and the first sentence of each keyword. Both are read from the pages of the guide.
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { dirname, join } from 'node:path'
const guide = join(dirname(fileURLToPath(import.meta.url)), '..', 'guide')
export const slug = h => h.trim().replace(/[`*]/g, '').replace(/\[([^\]]*)\]\([^)]*\)/g, '$1').toLowerCase().replace(/[^\p{L}\p{N}_\- ]/gu, '').replace(/\s/g, '-')

export function glossary() {
  const out = []
  for (const part of readFileSync(join(guide, 'GLOSSARY.md'), 'utf8').split(/^### /m).slice(1)) {
    const [name, ...rest] = part.split('\n')
    const paras = rest.join('\n').split(/\n## /)[0].trim().split(/\n\s*\n/)
    let also = []
    if (paras[0].startsWith('*Also:')) also = paras.shift().replace(/^\*Also:\s*|\*$/g, '').split(',').map(s => s.trim())
    out.push({ name: name.trim(), id: slug(name), also, text: paras[0].replace(/\s+/g, ' ') })
  }
  return out
}

export function keywords() {
  const out = {}
  for (const m of readFileSync(join(guide, 'KEYWORDS.md'), 'utf8').matchAll(/^\| \[`([A-Z0-9_]+)`\]\(keywords\/([a-z-]+)\.md#([^)]+)\) \| ([^|]+) \| (.*) \|$/gm))
    out[`${m[2]}#${m[3]}`] ??= { name: m[1], topic: m[4], text: m[5].replace(/`/g, '') }
  return out
}
