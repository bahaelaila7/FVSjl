// Three additions to markdown-it: glossary words get a tooltip, links out of docs/ go to GitHub, and `<v>` in running text stays text.
import { posix } from 'node:path'
import { glossary } from './data.mjs'
const REPO = 'https://github.com/bahaelaila7/FVSjl/blob/master/'
const TAGS = /^<\/?(StandPlayer|Home|a|b|br|details|summary|div|span|img|sub|sup|kbd|p|table|tr|td|th|em|strong|code|!--)\b/

// the name of the language in the corner of a code block; plain text has none
const LANGUAGE = { julia: 'Julia', python: 'Python', r: 'R', bash: 'Shell', powershell: 'PowerShell', yaml: 'YAML', sql: 'SQL', csv: 'CSV', fortran: 'Fortran', bibtex: 'BibTeX' }
export function extend(md) {
  const fence = md.renderer.rules.fence
  md.renderer.rules.fence = (...a) => fence(...a).replace(/<span class="lang">([^<]*)<\/span>/, (_, l) => `<span class="lang">${LANGUAGE[l] ?? (l === 'text' ? '' : l)}</span>`)
  // --- text that only looks like HTML
  const esc = md.utils.escapeHtml
  for (const r of ['html_inline', 'html_block']) {
    const old = md.renderer.rules[r] ?? ((t, i) => t[i].content)
    md.renderer.rules[r] = (t, i, ...a) => TAGS.test(t[i].content.trim()) || t[i].content.startsWith('<!--') ? old(t, i, ...a) : esc(t[i].content)
  }
  // --- glossary
  const terms = glossary(), byWord = new Map()
  for (const t of terms) for (const w of [t.name, ...t.also]) byWord.set(w.toLowerCase(), t)
  const quiet = new Set(['plot', 'plots', 'seed', 'treatment', 'efficiency', 'slope', 'defect', 'stand', 'fvs', 'variant', 'variants', 'keyword', 'keywords', 'keyword file', 'cycle', 'cycles', 'growth cycle', 'elevation', 'acre', 'extension', 'extensions', 'simulator', 'fuel', 'prism', 'residual', 'sprout', 'sprouts', 'carbon', 'stocking', 'projection', 'outbreak', 'outbreaks', 'defoliation'])
  const words = [...byWord.keys()].filter(w => !quiet.has(w)).sort((a, b) => b.length - a.length)
  const re = new RegExp(`(?<![\\w-])(${words.map(w => w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|')})(?![\\w-])`, 'giu')
  md.core.ruler.push('glossary', state => {
    const page = state.env.relativePath ?? ''
    if (!page.startsWith('guide/') || /GLOSSARY|KEYWORDS\.md/.test(page)) return
    const seen = new Set(), here = page.split('/').length - 2, up = '../'.repeat(here)
    let heading = false
    for (const tok of state.tokens) {
      if (tok.type === 'heading_open') { heading = true; if (tok.tag === 'h2') seen.clear() }
      if (tok.type === 'heading_close') heading = false
      if (tok.type !== 'inline' || heading) continue
      let link = 0; const out = []
      for (const c of tok.children) {
        if (c.type === 'link_open') { link++; const h = c.attrGet('href') ?? ''; const m = h.match(/GLOSSARY(?:\.md|\.html)?#(.+)$/); if (m) { c.attrJoin('class', 'term'); seen.add(m[1]) } }
        if (c.type === 'link_close') link--
        if (c.type !== 'text' || link) { out.push(c); continue }
        let at = 0
        for (const m of c.content.matchAll(re)) {
          const w = m[0], t = byWord.get(w.toLowerCase())
          if (seen.has(t.id) || (/^[A-Z.]{2,}$/.test([t.name, ...t.also].find(x => x.toLowerCase() === w.toLowerCase())) && w !== w.toUpperCase())) continue
          seen.add(t.id)
          const T = (s) => { const x = new state.Token('text', '', 0); x.content = s; return x }
          if (m.index > at) out.push(T(c.content.slice(at, m.index)))
          const o = new state.Token('link_open', 'a', 1); o.attrs = [['href', `${up}GLOSSARY.md#${t.id}`], ['class', 'term']]
          out.push(o, T(w), new state.Token('link_close', 'a', -1)); at = m.index + w.length
        }
        if (at === 0) out.push(c); else if (at < c.content.length) { const x = new state.Token('text', '', 0); x.content = c.content.slice(at); out.push(x) }
      }
      tok.children = out
    }
  })
  // --- links to files that are not pages
  const old = md.renderer.rules.link_open
  md.renderer.rules.link_open = (t, i, o, env, self) => {
    const h = t[i].attrGet('href') ?? '', page = env.relativePath ?? ''
    if (!/^([a-z]+:|#|\/)/.test(h)) {
      const [p, a] = h.split('#'), full = posix.normalize(posix.join('docs', posix.dirname(page), p))
      if (!full.startsWith('docs/') || full.startsWith('docs/archive') || full.startsWith('docs/patches') || !/(\.md|\.html)$/.test(full) || /call_graph\.html$/.test(full)) {
        t[i].attrSet('href', REPO + full.replace(/\/$/, '') + (a ? '#' + a : '')); t[i].attrSet('target', '_blank'); t[i].attrSet('rel', 'noreferrer')
        return self.renderToken(t, i, o)
      }
    }
    return old ? old(t, i, o, env, self) : self.renderToken(t, i, o)
  }
}
