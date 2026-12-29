#!/usr/bin/env node
// gen_callgraph.js — make docs/design/call_graph.html, the clickable call graph of FVSjl.
//
//   node tools/gen_callgraph.js            (after a change in src/)
//
// It indexes every function that starts a line in src/, finds the calls in its body to other functions of src/, and takes the
// comment above it as the description. Methods of one name are one node, with a link to each definition. The color is the model
// area, which comes from the file (`areaOf`), so nothing here is kept by hand. The page template is call_graph.template.html.
const fs = require('fs'), path = require('path');
const ROOT = path.join(__dirname, '..'), SRC = path.join(ROOT, 'src');
const OUT = path.join(ROOT, 'docs', 'design', 'call_graph.html');
const VERSION = fs.readFileSync(path.join(ROOT, 'Project.toml'), 'utf8').match(/^version = "(.*)"/m)[1];

const files = [];
(function walk(d) {
  for (const e of fs.readdirSync(d, { withFileTypes: true }).sort((a, b) => a.name < b.name ? -1 : 1)) {
    const p = path.join(d, e.name);
    if (e.isDirectory()) walk(p); else if (e.name.endsWith('.jl')) files.push(p);
  }
})(SRC);

const AREA = [
  [/^src\/io\/(debug_|echo_)/, 'trace'], [/^src\/variants\/\w+\//, 'variant'], [/^src\/engine\/fire\/|report_(fire|snags)/, 'fire'],
  [/ppe_|wwpb_(ppe|landscape|ppin)/, 'landscape'], [/econ/, 'econ'],
  [/insect|dfb|dftm|lpmpb|wsbwe|wwpb|wpbr|blister|root_disease|rootdis|mistletoe/, 'pests'],
  [/climate|cover\.jl|svs\.jl|structure_stage|report_cover/, 'other'],
  [/establishment|sprout|organon_intree/, 'regen'],
  [/vol|nvel|r8|r9|r4vol|twigcf|nsvb|fiavbc|blm_vol|dve/, 'volume'],
  [/^src\/io\/(input|csv|fia|treedata|yaml|keyword|dbs_sql|opcodes|opcom)|keyword_dispatch|init\.jl|event_monitor|ev_habtype|species_translation|treeinput/, 'input'],
  [/^src\/io\//, 'output'], [/^src\/(api|core|FVSjl|precompile)/, 'core'], [/./, 'cycle'],
];
const areaOf = f => AREA.find(([re]) => re.test(f))[1];

// the docstring and comments directly above line i
function excerptAbove(lines, i) {
  let j = i - 1, doc = [];
  while (j >= 0 && lines[j].trim() === '') j--;
  if (j >= 0 && /"""\s*$/.test(lines[j])) {
    if (/^\s*""".+"""\s*$/.test(lines[j])) { doc = [lines[j].replace(/"""/g, '')]; j--; }
    else { let k = j - 1; while (k >= 0 && !/^\s*(raw)?"""/.test(lines[k])) doc.unshift(lines[k--]); if (k >= 0) doc.unshift(lines[k].replace(/^\s*(raw)?"""/, '')); j = k - 1; }
  } else if (j >= 0 && /^"(?!"").*"\s*$/.test(lines[j])) { doc = [lines[j].trim().slice(1, -1)]; j--; }
  const cm = [];
  while (j >= 0 && /^\s*#/.test(lines[j])) cm.unshift(lines[j--].replace(/^\s*#+\s?/, ''));
  let t = [...cm.filter(l => !/^[=─\-\s]*$/.test(l)), ...doc].join('\n').replace(/```[a-z]*\n?/g, '').trim();
  return t.length > 420 ? t.slice(0, 420).replace(/\s+\S*$/, '') + ' …' : t;
}

const DEF = new Map();
const MAC = '(?:@\\w+\\s+)*', NAME = '(?:[A-Z]\\w*\\.)?([A-Za-z_][\\w]*!?)';
const LONG = new RegExp('^' + MAC + 'function\\s+' + NAME), ONE = new RegExp('^' + MAC + NAME + '(?:\\{[^}]*\\})?\\(.*\\)\\s*(?:::\\s*[\\w{},.]+\\s*)?(?:where\\s.*?)?=(?!=)(.*)$');
for (const f of files) {
  const rel = path.relative(ROOT, f), lines = fs.readFileSync(f, 'utf8').split('\n');
  for (let i = 0; i < lines.length; i++) {
    const m = lines[i].match(LONG), one = m ? null : lines[i].match(ONE);
    if (!m && !one) continue;
    const name = (m || one)[1], at = i; let body = [];
    if (m) { if (!/\bend\s*$/.test(lines[i])) for (i++; i < lines.length && !/^end\b/.test(lines[i]); i++) body.push(lines[i]); }
    else { body.push(one[2]); while (i + 1 < lines.length && /^\s+\S/.test(lines[i + 1])) body.push(lines[++i]); }
    let d = DEF.get(name);
    if (!d) DEF.set(name, d = { id: name, areas: [], at: [], body: [], excerpt: '' });
    d.areas.push(areaOf(rel)); d.at.push([rel, at + 1]); d.body.push(...body);
    if (!d.excerpt) d.excerpt = excerptAbove(lines, at);
  }
}
const NODES = {}; let edges = 0;
for (const d of DEF.values()) {
  const code = d.body.map(l => l.replace(/"(?:[^"\\]|\\.)*"/g, '""').replace(/#.*$/, '')).join('\n'), calls = [];
  for (const m of code.matchAll(/(?<![\w.:!])([A-Za-z_]\w*!?)(?=\s?\()/g)) if (m[1] !== d.id && DEF.has(m[1]) && !calls.includes(m[1])) calls.push(m[1]);
  edges += calls.length;
  NODES[d.id] = { area: d.areas.every(a => a === d.areas[0]) ? d.areas[0] : (d.areas.includes('variant') ? 'variant' : d.areas[0]), at: d.at.slice(0, 30), n: d.at.length, calls, excerpt: d.excerpt };
}
const n = Object.keys(NODES).length;
const START = [['one run', 'run_keyfile'], ['growth cycle', 'grow_cycle!'], ['read a stand', 'initialize!'], ['landscape run', 'run_landscape'], ['command line', 'fvs_main']].filter(([, f]) => NODES[f]);
const html = fs.readFileSync(path.join(__dirname, 'call_graph.template.html'), 'utf8')
  .replace('/*__GRAPH__*/{}', () => JSON.stringify(NODES).replace(/</g, '\\u003c')).replace('/*__START__*/[]', () => JSON.stringify(START))
  .replace(/__SUB__/g, () => `Version ${VERSION}: ${n} functions of all 24 variants and the extensions, ${edges} calls.`);
fs.writeFileSync(OUT, html);
const cnt = {}; for (const x of Object.values(NODES)) cnt[x.area] = (cnt[x.area] || 0) + 1;
console.log(path.relative(ROOT, OUT), n, 'functions', edges, 'calls', JSON.stringify(cnt), 'starts:', START.map(s => s[1]).join(' '));
