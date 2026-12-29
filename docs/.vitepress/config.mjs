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
  { text: 'Start here', items: have([page0('guide/GETTING_STARTED.md', 'Install and first run'), page0('guide/FOREST_BASICS.md', 'Forests in ten minutes'), page0('guide/SUMMARY_TABLE.md', 'Read the results'), page0('guide/VARIANTS.md', 'Which variant is mine?'), page0('guide/GLOSSARY.md', 'Glossary')]) },
  { text: 'Tutorials', items: existsSync(join(docs, 'guide/tutorials')) ? folder('guide/tutorials') : [] },
  { text: 'Find an answer', items: have([page0('guide/RECIPES.md', 'Recipes'), page0('guide/TROUBLESHOOTING.md', 'When something goes wrong')]) },
  { text: 'Keywords', items: [page0('guide/KEYWORDS.md', 'All keywords'), { text: 'By topic', collapsed: true, items: ['run-setup', 'growth', 'thinning', 'regeneration', 'volume', 'output', 'events', 'fire', 'economics', 'insects', 'blister-rust', 'mistletoe', 'root-disease', 'pine-beetle', 'climate', 'cover', 'organon', 'landscape'].map(k => page(`guide/keywords/${k}.md`)) }, page0('guide/YAML_KEYWORDS.md', 'Keywords in YAML')] },
  { text: 'Files and programs', items: have([page0('guide/FORMATS.md', 'File formats'), page0('guide/TOOLS.md', 'Tools'), page0('guide/COMMAND_LINE.md', 'FVS command line')]) },
  { text: 'Use it from a program', items: have([page0('guide/LIBRARY.md', 'Library guide'), page0('guide/API.md', 'Functions')]) },
  { text: 'Variants', collapsed: true, items: folder('variants') },
]
function page0(p, text) { return { text, link: '/' + p.replace(/\.md$/, '') } }
const about = [
  { text: 'Is it right?', items: have([page0('status/CERTIFICATION_STATUS.md', 'What is checked'), page0('status/PORT_STATUS.md', 'What is ported'), page0('FVS_SOURCE_BUGS.md', 'Faults found in FVS'), page0('status/ROADMAP.md', 'Roadmap'), page0('status/INTEGRATION_HISTORY.md', 'History of merges')]) },
  { text: 'How it is built', items: folder('design') },
  { text: 'Tests', items: folder('testing') },
]

export default defineConfig({
  title: 'FVSjl', description: 'See how a forest grows. The Forest Vegetation Simulator in Julia: guide, tutorials and reference.',
  base: process.env.DOCS_BASE ?? '/', lang: 'en-US', cleanUrls: true, metaChunk: true,
  srcExclude: ['archive/**', 'patches/**', 'README.md', 'node_modules/**'],
  ignoreDeadLinks: false,
  head: [['meta', { name: 'theme-color', content: '#1f6b45' }], ['link', { rel: 'icon', type: 'image/svg+xml', href: "data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'%3E%3Cpath fill='%231f7a4d' d='M16 2 25 14h-4l6 9H5l6-9H7z'/%3E%3Cpath fill='%236b5443' d='M14 23h4v7h-4z'/%3E%3C/svg%3E" }]],
  markdown: { config: extend, languageAlias: { fortran: 'fortran-fixed-form' }, theme: { light: 'github-light', dark: 'github-dark' }, image: { lazyLoading: true } },
  vite: { define: { __GLOSSARY__: JSON.stringify(Object.fromEntries(glossary().map(g => [g.id, { n: g.name, t: g.text }]))), __KEYWORDS__: JSON.stringify(keywords()) }, build: { chunkSizeWarningLimit: 4000 } },
  themeConfig: {
    nav: [{ text: 'Guide', link: '/guide/GETTING_STARTED', activeMatch: '^/guide/(?!KEYWORDS|keywords|LIBRARY|API|GLOSSARY)' }, { text: 'Keywords', link: '/guide/KEYWORDS', activeMatch: '^/guide/(KEYWORDS|keywords)' }, { text: 'Library', link: '/guide/LIBRARY', activeMatch: '^/guide/(LIBRARY|API)' }, { text: 'Glossary', link: '/guide/GLOSSARY' }, { text: 'About', link: '/status/CERTIFICATION_STATUS', activeMatch: '^/(status|design|testing|FVS)' }],
    sidebar: { '/guide/': guide, '/variants/': guide, '/': about },
    search: { provider: 'local', options: { detailedView: true, miniSearch: { searchOptions: { fuzzy: 0.2, prefix: true, boost: { title: 6, titles: 3, text: 1 } } } } },
    outline: { level: [2, 3], label: 'On this page' }, docFooter: { prev: 'Back', next: 'Next' },
    socialLinks: [{ icon: 'github', link: 'https://github.com/bahaelaila7/FVSjl' }],
    footer: { message: 'FVSjl is a translation of the Forest Vegetation Simulator and the National Volume Estimator Library of the USDA Forest Service. It is not a product of the Forest Service.', copyright: 'MIT license' },
  },
})
