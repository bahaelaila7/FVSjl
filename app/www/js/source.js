// Files of the folder the app was started with (--files), and choosing stands from a database.
import { h, fill, icon, api, post, del, qs, num, plural, dialog, toast, oops, busy, later, uid } from "./util.js";
import { S, P, variant } from "./state.js";
import { segments } from "./fields.js";

const STATES = { 1: "Alabama", 2: "Alaska", 4: "Arizona", 5: "Arkansas", 6: "California", 8: "Colorado", 9: "Connecticut", 10: "Delaware", 11: "District of Columbia", 12: "Florida", 13: "Georgia", 15: "Hawaii", 16: "Idaho", 17: "Illinois", 18: "Indiana", 19: "Iowa", 20: "Kansas", 21: "Kentucky", 22: "Louisiana", 23: "Maine", 24: "Maryland", 25: "Massachusetts", 26: "Michigan", 27: "Minnesota", 28: "Mississippi", 29: "Missouri", 30: "Montana", 31: "Nebraska", 32: "Nevada", 33: "New Hampshire", 34: "New Jersey", 35: "New Mexico", 36: "New York", 37: "North Carolina", 38: "North Dakota", 39: "Ohio", 40: "Oklahoma", 41: "Oregon", 42: "Pennsylvania", 44: "Rhode Island", 45: "South Carolina", 46: "South Dakota", 47: "Tennessee", 48: "Texas", 49: "Utah", 50: "Vermont", 51: "Virginia", 53: "Washington", 54: "West Virginia", 55: "Wisconsin", 56: "Wyoming", 60: "American Samoa", 64: "Micronesia", 66: "Guam", 68: "Marshall Islands", 69: "Northern Mariana Islands", 70: "Palau", 72: "Puerto Rico", 78: "Virgin Islands" };
const size = n => n >= 1e9 ? num(n / 1e9, 1) + " GB" : n >= 1e6 ? num(n / 1e6, 1) + " MB" : n >= 1e3 ? num(n / 1e3, 0) + " kB" : num(n) + " bytes";

/** The files of the folder; nothing when there is none. `take(file)` gets the one that was clicked. */
export function folderList(take) {
  if (!S.cat.files) return null; const box = h("section.folder", { "aria-label": "Files in your folder" });
  api("/files").then(files => {
    if (!files.length) return box.remove(); let q = ""; const list = h("ul.files"), more = h("p.quiet");
    const draw = () => { const l = files.filter(f => f.path.toLowerCase().includes(q)); fill(list, l.slice(0, 100).map(f => { const cut = f.path.lastIndexOf("/") + 1; return h("li", {}, h("button", { onclick: () => take(f) }, icon(f.database ? "table" : "file", 20), h("span.name", {}, cut > 0 && h("small", {}, f.path.slice(0, cut)), f.path.slice(cut)), h("span.quiet", {}, size(f.size)), h("span.quiet.when", {}, f.changed))); })); fill(more, l.length > 100 ? `${num(l.length - 100)} more. Search to find them.` : !l.length ? "No file with this name." : ""); };
    fill(box, h("h3", {}, "Or take a file from your folder"), h("p.hint", {}, S.cat.container ? "The folder you gave to the container. " : ["The folder ", h("code", {}, S.cat.files), ". "], "The app only reads it. Databases are read where they are, however large."), files.length > 12 && h("input", { type: "search", placeholder: "Search the files", "aria-label": "Search the files", oninput: later(e => { q = e.target.value.trim().toLowerCase(); draw(); }, 150) }), list, more); draw();
  }).catch(oops); return box;
}

/** Bring stands from a database: all, or some that are chosen here. Resolves with the answer of the import, or nothing. */
export async function bringStands(f) {
  const where = P("/source/" + f.token), total = f.kinds.reduce((n, k) => n + k.count, 0); let brought, table, gone = false;
  const about = k => (k.exact ? "" : "about ") + num(k.count);
  await dialog({ title: "Bring in stands", onclose: () => { gone = true; brought || del(where).catch(() => 0); }, content: close => {
    const box = h("div"), replace = h("input", { type: "checkbox" }), st = { some: !f.all || total > 500, table: f.kinds[0].table, limit: 100, with_trees: true, names: "" }; let list, listed, asked = 0; const done = () => { table = st.some ? st.table : f.kinds[0].table; close(); };
    const kind = () => f.kinds.find(k => k.table === st.table);
    /** Wait for the reading process; shows how far it is. */
    const wait = async (body, back) => {
      const bar = h("progress", { max: 1, value: 0, "aria-label": "Progress" }), text = h("p", { role: "status" }, "Opening the database…"), slow = h("p.hint"); let shown = false, r = await post(where, body);
      while ((r.state === "running" || r.state === "waiting") && !gone) {
        if (!shown) { shown = true; fill(box, text, bar, slow, h("footer", {}, h("button", { onclick: () => close() }, "Stop"))); }
        const p = r.done || 0; bar.value = p; text.textContent = `${r.text}…${p > .01 ? ` ${num(p * 100, 0)}%` : ""}`; slow.textContent = r.seconds > 4 ? (p > .03 ? `About ${left(r.seconds * (1 - p) / p)} more. ` : "") + "The database is large. You can stop at any time; it is not changed." : ""; await new Promise(q => setTimeout(q, 400)); if (gone) return; r = await api(where);
      }
      if (gone) return; if (r.state !== "done") { const e = new Error(r.message || "The database could not be read."); if (back) back(); throw e; } return r.result;
    };
    const left = s => s < 90 ? plural(Math.max(5, Math.ceil(s / 5) * 5), "second") : plural(Math.round(s / 60), "minute");
    const take = async body => { const r = await wait({ op: "copy", ...body }, draw); if (!r) return; fill(box, busy("Putting the stands into the project…")); brought = { ...r, ...await post(P("/import"), { kind: "data", token: f.token, file: "chosen.db", replace: replace.checked }) }; done(); };
    const all = async () => { if (f.place) return take({ all: true }); fill(box, busy("Putting the stands into the project…")); brought = await post(P("/import"), { kind: "data", token: f.token, file: f.file, replace: replace.checked }); done(); };
    const filter = () => ({ variant: st.variant ?? null, state: st.state ?? null, county: st.county ?? null, group: st.group || null, names: st.names.split(/[\n\t;,]+/).map(x => x.trim().replace(/^"|"$/g, "")).filter(Boolean), limit: st.limit, with_trees: st.with_trees });
    const keep = () => [h("label.check", {}, replace, "Replace all stands that are in the project now"), h("p.hint", {}, "Otherwise stands with a name that is already here are left as they are.")];
    const go = f => () => f().catch(oops);
    function draw() {
      const way = f.all && segments([{ value: "all", label: `All ${num(total)}` }, { value: "some", label: "Choose some" }], st.some ? "some" : "all", v => { st.some = v === "some"; draw(); }, "How many", uid("way"));
      const what = h("p", {}, h("b", {}, f.name), " has ", f.kinds.map((k, i) => [i ? ", " : "", `${about(k)} ${k.count === 1 ? "stand" : "stands"}`, f.kinds.length > 1 && ` (${k.title})`]), ".");
      if (!st.some) return fill(box, what, way, keep(), h("footer", {}, h("button", { onclick: () => close() }, "Cancel"), h("button.main", { onclick: go(all) }, "Bring them")));
      const kinds = f.kinds.length > 1 && h("div.field", {}, h("label", { for: "src-kind" }, "Which kind"), h("select", { id: "src-kind", onchange: e => { st.table = e.target.value; st.variant = st.state = st.county = st.group = undefined; draw(); } }, f.kinds.map(k => h("option", { value: k.table, selected: k.table === st.table }, `${k.title} (${about(k)})`))));
      if (listed !== st.table) {
        const start = go(async () => { const r = await wait({ op: "list", table: st.table }, draw); if (!r) return; list = r; listed = st.table; draw(); });
        if (kind().count <= 100000 && f.kinds.length === 1) { fill(box, busy("Reading the list of stands…")); return start(); }
        return fill(box, what, way, kinds, h("p.hint", {}, kind().count > 100000 ? "To choose, the app first reads the list of stands. With so many that takes a moment." : ""), h("footer", {}, h("button", { onclick: () => close() }, "Cancel"), h("button.main", { onclick: start }, "Choose stands")));
      }
      const sum = (rows, i) => { const m = new Map(); for (const r of rows) m.set(r[i], (m.get(r[i]) || 0) + r[3]); return [...m]; }, pl = list.places;
      const pick = (id, label, first, options, value, set, help) => h("div.field", {}, h("label", { for: "src-" + id }, label), h("select", { id: "src-" + id, onchange: e => { set(e.target.value === "" ? undefined : e.target.value); draw(); document.getElementById("src-" + id)?.focus(); } }, h("option", { value: "" }, first), options.map(([v, t, n]) => h("option", { value: v, selected: String(v) === String(value) }, `${t} (${num(n)})`))));
      const inR = pl.filter(r => st.variant === undefined || r[0] === st.variant), inS = inR.filter(r => st.state === undefined || r[1] === +st.state); const states = sum(inR, 1).filter(r => r[0] >= 0).map(([v, n]) => [v, STATES[v] || "State " + v, n]).sort((a, b) => a[1] < b[1] ? -1 : 1), regions = sum(pl, 0).map(([v, n]) => [v, v ? variant(v).name : "no region", n]);
      const counties = st.state === undefined ? [] : sum(inS, 2).filter(r => r[0] >= 0).sort((a, b) => a[0] - b[0]).map(([v, n]) => [v, "County " + v, n]);
      const says = h("p.fits", { role: "status" }), main = h("button.main", { onclick: go(() => take({ table: st.table, filter: filter() })) }, "Bring them"), gl = uid("g"), trees = kind().trees;
      const count = later(async () => {
        const q = filter(), me = ++asked; let r; try { if (q.group || q.names.length) { r = await post(where, { op: "fit", table: st.table, filter: q }); while (r.state === "running" || r.state === "waiting") { await new Promise(x => setTimeout(x, 300)); if (gone) return; r = await api(where); } if (r.state !== "done") throw new Error(r.message); r = r.result; } else r = { fit: inS.filter(x => st.county === undefined || x[2] === +st.county).reduce((n, x) => n + x[3], 0), named: 0 }; } catch (e) { r = { fit: 0, wrong: e.message }; }
        if (gone || me !== asked) return; main.disabled = !r.fit; says.classList.toggle("bad", !r.fit); says.textContent = r.wrong || (!r.fit ? "No stand fits." : `${plural(r.fit, "stand")} ${r.fit === 1 ? "fits" : "fit"}.` + (r.named ? ` ${num(r.found)} of ${plural(r.named, "name")} found.` : "") + (r.fit > st.limit ? ` The first ${num(st.limit)}${st.with_trees && trees && !r.named ? " with trees" : ""} are brought in.` : ""));
      }, 200);
      fill(box, what, way, kinds, h("div.formgrid", {}, regions.length > 1 && pick("region", "Region", "All", regions, st.variant, v => { st.variant = v; st.state = st.county = undefined; }), states.length > 0 && pick("state", "State", "All", states, st.state, v => { st.state = v; st.county = undefined; }), counties.length > 0 && pick("county", "County, by its number", "All", counties, st.county, v => st.county = v),
        list.groups.length > 0 && h("div.field", {}, h("label", { for: gl }, "Group"), h("input", { id: gl, type: "text", list: gl + "l", autocomplete: "off", placeholder: "All", value: st.group || "", oninput: e => { st.group = e.target.value.trim(); count(); } }), h("datalist", { id: gl + "l" }, list.groups.map(([g, n]) => h("option", { value: g }, num(n))))),
        h("div.field", {}, h("label", { for: "src-most" }, "At most"), h("input", { id: "src-most", type: "number", min: 1, max: 5000, value: st.limit, oninput: e => { st.limit = Math.min(5000, Math.max(1, Math.round(+e.target.value) || 1)); count(); } }))),
        h("div.field", {}, h("label", { for: "src-names" }, "Only stands with these names"), h("textarea", { id: "src-names", rows: 2, spellcheck: "false", placeholder: "All. Or one name per line, or with commas", value: st.names, oninput: e => { st.names = e.target.value; const n = filter().names.length; if (n > st.limit) { st.limit = Math.min(5000, n); document.getElementById("src-most").value = st.limit; } count(); } })),
        trees && h("label.check", {}, h("input", { type: "checkbox", checked: st.with_trees, onchange: e => { st.with_trees = e.target.checked; count(); } }), "Leave out stands without trees"), says, !trees ? h("p.hint", {}, "The database has no trees for these stands.") : !kind().indexed && kind().count > 200000 && h("p.note", {}, icon("info", 18), h("span", {}, "This database has no index of its trees, so the app has to look through all of them. That can take several minutes. You can stop at any time.")), keep(), h("footer", {}, h("button", { onclick: () => close() }, "Cancel"), main)); count();
    }
    draw(); return [box];
  } });
  return brought && { ...brought, table };
}
