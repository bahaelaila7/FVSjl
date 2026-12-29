import { defineConfig } from 'vitepress'
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { dirname, join } from 'node:path'
import { extend } from './markdown.mjs'
import { glossary, keywords } from './data.mjs'

const docs = join(dirname(fileURLToPath(import.meta.url)), '..')
const title = p => (readFileSync(join(docs, p), 'utf8').match(/^# (.+)$/m)?.[1] ?? p).replace(/[`*]/g, '')
const page = (p, text) => ({ text: text ?? title(p), link: '/' + p.replace(/\.md$/, '') })
const folder = d => readdirSync(join(docs, d)).filter(f => f.endsWith('.md')).sort().map(f => page(`${d}/${f}`))
const have = l => l.filter(x => existsSync(join(docs, x.link.slice(1) + '.md')))

const guide = [
  { text: 'Getting started', items: have([page0('guide/GETTING_STARTED.md', 'Installation and first run'), page0('guide/FOREST_BASICS.md', 'Introduction to forest terms'), page0('guide/SUMMARY_TABLE.md', 'The summary table'), page0('guide/VARIANTS.md', 'Variant selection'), page0('guide/GLOSSARY.md', 'Glossary')]) },
  { text: 'Tutorials', items: [['Basics', 1, 7], ['Management questions', 8, 10], ['Landscapes', 11, 14], ['Data and programs', 15, 19]].map(([text, a, b]) =>
    ({ text, collapsed: false, items: folder('guide/tutorials').filter(x => { const n = parseInt(x.link.split('/').pop()); return n >= a && n <= b }) })) },
  { text: 'Help', items: have([page0('guide/RECIPES.md', 'Recipes'), page0('guide/TROUBLESHOOTING.md', 'Troubleshooting')]) },
  { text: 'Keywords', items: [page0('guide/KEYWORDS.md', 'All keywords'), { text: 'By topic', collapsed: true, items: ['run-setup', 'growth', 'thinning', 'regeneration', 'volume', 'output', 'events', 'fire', 'economics', 'insects', 'blister-rust', 'mistletoe', 'root-disease', 'pine-beetle', 'climate', 'cover', 'organon', 'landscape'].map(k => page(`guide/keywords/${k}.md`)) }, page0('guide/YAML_KEYWORDS.md', 'Keyword files as YAML')] },
  { text: 'Files and tools', items: have([page0('guide/FORMATS.md', 'File formats'), page0('guide/TOOLS.md', 'Tools'), page0('guide/DOCKER.md', 'Container image'), page0('guide/COMMAND_LINE.md', 'FVS command line'), page0('guide/RESTART_FILES.md', 'FVS restart files')]) },
  { text: 'Programming interface', items: have([page0('guide/LIBRARY.md', 'Library guide'), page0('guide/API.md', 'Function reference')]) },
  { text: 'Variants', collapsed: true, items: folder('variants') },
]
function page0(p, text) { return { text, link: '/' + p.replace(/\.md$/, '') } }
const about = [
  { text: 'Validation', items: have([page0('status/CERTIFICATION_STATUS.md', 'Certification status'), page0('status/PORT_STATUS.md', 'Port status'), page0('FVS_SOURCE_BUGS.md', 'Faults found in FVS'), page0('status/ROADMAP.md', 'Roadmap'), page0('status/INTEGRATION_HISTORY.md', 'Integration history')]) },
  { text: 'Design', items: folder('design') },
  { text: 'Testing', items: folder('testing') },
]

export default defineConfig({
  title: 'FVSjl', description: 'Forest growth and yield simulation: the Forest Vegetation Simulator in Julia. Guide, tutorials and reference.',
  base: process.env.DOCS_BASE ?? '/', lang: 'en-US', cleanUrls: true, metaChunk: true,
  srcExclude: ['archive/**', 'patches/**', 'README.md', 'node_modules/**'],
  ignoreDeadLinks: false,
  head: [['meta', { name: 'theme-color', content: '#1f6b45' }], ['link', { rel: 'icon', type: 'image/svg+xml', href: (process.env.DOCS_BASE ?? '/') + 'icon.svg' }]],
  markdown: { config: extend, languageAlias: { fortran: 'fortran-fixed-form' }, theme: { light: 'github-light', dark: 'github-dark' }, image: { lazyLoading: true } },
  vite: { define: { __GLOSSARY__: JSON.stringify(Object.fromEntries(glossary().map(g => [g.id, { n: g.name, t: g.text }]))), __KEYWORDS__: JSON.stringify(keywords()) }, build: { chunkSizeWarningLimit: 4000 } },
  themeConfig: {
    logo: '/icon.svg',
    nav: [{ text: 'Guide', link: '/guide/GETTING_STARTED', activeMatch: '^/guide/(?!KEYWORDS|keywords|LIBRARY|API|GLOSSARY)' }, { text: 'Keywords', link: '/guide/KEYWORDS', activeMatch: '^/guide/(KEYWORDS|keywords)' }, { text: 'Library', link: '/guide/LIBRARY', activeMatch: '^/guide/(LIBRARY|API)' }, { text: 'Glossary', link: '/guide/GLOSSARY' }, { text: 'About', link: '/status/CERTIFICATION_STATUS', activeMatch: '^/(status|design|testing|FVS)' }],
    sidebar: { '/guide/': guide, '/variants/': guide, '/': about },
    search: { provider: 'local', options: { detailedView: true, miniSearch: { searchOptions: { fuzzy: 0.2, prefix: true, boost: { title: 6, titles: 3, text: 1 } } } } },
    outline: { level: [2, 4], label: 'On this page' }, docFooter: { prev: 'Previous', next: 'Next' },
    socialLinks: [{ icon: 'github', link: 'https://github.com/bahaelaila7/FVSjl' }],
    footer: { message: 'FVSjl is a Julia implementation of the Forest Vegetation Simulator and the National Volume Estimator Library of the USDA Forest Service. It is not a product of the Forest Service.', copyright: 'MIT license' },
  },
})
