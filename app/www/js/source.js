// Files of the folder the app was started with (--files), and choosing stands from a database.
import { h, fill, icon, api, post, del, qs, num, plural, dialog, toast, oops, busy, later, uid, store } from "./util.js";
import { S, P, variant } from "./state.js";
import { segments } from "./fields.js";
import { standMap, asker, about, places, fiaNote } from "./standmap.js";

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
  await dialog({ title: "Bring in stands", wide: f.kinds.some(k => k.count > 1), onclose: () => { gone = true; brought || del(where).catch(() => 0); }, content: close => {
    const box = h("div"), replace = h("input", { type: "checkbox" }), st = { some: !f.all || total > 500, table: f.kinds[0].table, limit: 100, with_trees: true, names: "", view: store.get("standview", "map") }, chosen = new Map(); let list, listed, known, map, asked = 0; const done = () => { table = st.some ? st.table : f.kinds[0].table; close(); };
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
    const ask = asker(where, () => st.table, () => filter(), () => gone);
    const take = async body => { const r = await wait({ op: "copy", ...body }, draw); if (!r) return; fill(box, busy("Putting the stands into the project…")); brought = { ...r, ...await post(P("/import"), { kind: "data", token: f.token, file: "chosen.db", replace: replace.checked }) }; done(); };
    const all = async () => { if (f.place) return take({ all: true }); fill(box, busy("Putting the stands into the project…")); brought = await post(P("/import"), { kind: "data", token: f.token, file: f.file, replace: replace.checked }); done(); };
    const filter = () => ({ variant: st.variant ?? null, state: st.state ?? null, county: st.county ?? null, type: st.type ?? null, from: st.from ?? null, to: st.to ?? null, group: st.group || null, names: st.names.split(/[\n\t;,]+/).map(x => x.trim().replace(/^"|"$/g, "")).filter(Boolean), limit: st.limit, with_trees: st.with_trees });
    const keep = () => [h("label.check", {}, replace, "Replace all stands that are in the project now"), h("p.hint", {}, "Otherwise stands with a name that is already here are left as they are.")];
    const go = f => () => f().catch(oops);
    function draw() {
      const way = f.all && segments([{ value: "all", label: `All ${num(total)}` }, { value: "some", label: "Choose some" }], st.some ? "some" : "all", v => { st.some = v === "some"; draw(); }, "How many", uid("way"));
      const what = h("p", {}, h("b", {}, f.name), " has ", f.kinds.map((k, i) => [i ? ", " : "", `${about(k)} ${k.count === 1 ? "stand" : "stands"}`, f.kinds.length > 1 && ` (${k.title})`]), ".");
      if (!st.some) return fill(box, what, way, keep(), h("footer", {}, h("button", { onclick: () => close() }, "Cancel"), h("button.main", { onclick: go(all) }, "Bring them")));
      const kinds = f.kinds.length > 1 && h("div.field", {}, h("label", { for: "src-kind" }, "Which kind"), h("select", { id: "src-kind", onchange: e => { st.table = e.target.value; for (const k of ["variant", "state", "county", "group", "type", "from", "to"]) st[k] = undefined; chosen.clear(); draw(); } }, f.kinds.map(k => h("option", { value: k.table, selected: k.table === st.table }, `${k.title} (${about(k)})`))));
      if (listed !== st.table) {
        const start = go(async () => { const r = await wait({ op: "list", table: st.table }, draw); if (!r) return; list = r; known = await places(); map = null; listed = st.table; draw(); });
        if (kind().count <= 100000 && f.kinds.length === 1) { fill(box, busy("Reading the list of stands…")); return start(); }
        return fill(box, what, way, kinds, h("p.hint", {}, kind().count > 100000 ? "To choose, the app first reads the list of stands. With so many that takes a moment." : ""), h("footer", {}, h("button", { onclick: () => close() }, "Cancel"), h("button.main", { onclick: start }, "Choose stands")));
      }
      const sum = (rows, i) => { const m = new Map(); for (const r of rows) m.set(r[i], (m.get(r[i]) || 0) + r[3]); return [...m]; }, pl = list.places, trees = kind().trees, set = (k, v) => { st[k] = v; draw(); map?.refresh(); };
      const pick = (id, label, options, value, change) => h("div.field", {}, h("label", { for: "src-" + id }, label), h("select", { id: "src-" + id, onchange: e => { change(e.target.value === "" ? undefined : e.target.value); document.getElementById("src-" + id)?.focus(); } }, h("option", { value: "" }, "All"), options.map(([v, t, n]) => h("option", { value: v, selected: String(v) === String(value) }, n === undefined ? t : `${t} (${num(n)})`))));
      const inR = pl.filter(r => st.variant === undefined || r[0] === st.variant), inS = inR.filter(r => st.state === undefined || r[1] === +st.state), byName = (a, b) => a[1].localeCompare(b[1]); const states = sum(inR, 1).filter(r => r[0] >= 0).map(([v, n]) => [v, known.names.get(v) || "State " + v, n]).sort(byName), regions = sum(pl, 0).map(([v, n]) => [v, v ? variant(v).name : "no region", n]).sort(byName);
      const counties = st.state === undefined ? [] : sum(inS, 2).filter(r => r[0] >= 0).map(([v, n]) => [v, known.countyNames.get(+st.state * 1000 + v) || "County " + v, n]).sort(byName), types = list.types.map(([v]) => [v, known.types.get(v) || "Type " + v]).sort(byName), years = list.years.map(([y]) => [y, String(y)]);
      const says = h("p.fits", { role: "status" }), none = h("button.link", { onclick: () => { chosen.clear(); changed(); } }, "Choose none"), main = h("button.main", { onclick: go(() => take({ table: st.table, filter: { ...filter(), rows: [...chosen.keys()] } })) }, "Bring them"), gl = uid("g"), most = h("input", { id: "src-most", type: "number", min: 1, max: 5000, value: st.limit, oninput: e => { st.limit = Math.min(5000, Math.max(1, Math.round(+e.target.value) || 1)); count(); } });
      const count = later(async () => {
        const me = ++asked; let r; try { r = await ask("fit", {}, () => me === asked); if (!r) return; } catch (e) { r = { fit: 0, wrong: e.message }; } if (gone || me !== asked) return; const n = chosen.size; main.disabled = !r.fit && !n; says.classList.toggle("bad", !r.fit && !n);
        fill(says, r.wrong || (!r.fit ? "No stand fits." : `${plural(r.fit, "stand")} ${r.fit === 1 ? "fits" : "fit"}.` + (r.named ? ` ${num(r.found)} of ${plural(r.named, "name")} found.` : "")), " ", n ? [`${plural(n, "stand")} chosen; only ${n === 1 ? "this one is" : "these are"} brought in. `, none] : r.fit > st.limit ? `The first ${num(st.limit)}${st.with_trees && trees && !r.named ? " with trees" : ""} are brought in, or choose some below.` : r.fit ? "All of them are brought in, or choose some below." : "");
      }, 150);
      const changed = () => { if (chosen.size > st.limit) { st.limit = chosen.size; most.value = st.limit; } map?.mark(); lines.mark(); count(); }, takeAll = l => { for (const s of l) if (chosen.size < 5000) chosen.set(s.row, s); changed(); }, leave = s => { chosen.delete(s.row); changed(); };
      const lines = standLines({ ask, known, all: () => [...chosen.values()], chosen: s => chosen.has(s.row), take: takeAll, leave, room: () => Math.max(0, st.limit - chosen.size) }), placed = list.placed > 0; if (!placed) st.view = "list";
      map ??= placed && standMap({ ask, marks: () => [...chosen.values()], chosen: s => chosen.has(s.row), take: l => view.take(l), leave: s => view.leave(s), most: () => Math.max(0, st.limit - chosen.size), with_trees: () => st.with_trees && trees }); view.take = takeAll; view.leave = leave;
      const show = () => { store.set("standview", st.view); fill(panel, st.view === "map" ? [map, fiaNote(st.table)] : lines); if (st.view === "list") lines.refresh(); else map.mark(); }, panel = h("div");
      const typed = () => { count(); refresh(); }, refresh = later(() => { map?.refresh(); if (st.view === "list") lines.refresh(); }, 500);
      fill(box, what, way, h("div.choose2", {}, h("div", {}, kinds, h("div.formgrid.narrow", {}, regions.length > 1 && pick("region", "Region", regions, st.variant, v => { st.state = st.county = undefined; set("variant", v); }), states.length > 0 && pick("state", "State", states, st.state, v => { st.county = undefined; set("state", v); }), counties.length > 0 && pick("county", "County", counties, st.county, v => set("county", v)), types.length > 1 && pick("type", "Forest type", types, st.type, v => set("type", v)),
        years.length > 1 && [pick("from", "Measured from", years, st.from, v => set("from", v)), pick("to", "Measured until", years, st.to, v => set("to", v))],
        list.groups.length > 0 && h("div.field", {}, h("label", { for: gl }, "Group"), h("input", { id: gl, type: "text", list: gl + "l", autocomplete: "off", placeholder: "All", value: st.group || "", oninput: e => { st.group = e.target.value.trim(); typed(); } }), h("datalist", { id: gl + "l" }, list.groups.map(([g, n]) => h("option", { value: g }, num(n))))), h("div.field", {}, h("label", { for: "src-most" }, "At most"), most)),
        h("div.field", {}, h("label", { for: "src-names" }, "Only stands with these names"), h("textarea", { id: "src-names", rows: 1, spellcheck: "false", placeholder: "All", value: st.names, oninput: e => { st.names = e.target.value; const n = filter().names.length; if (n > st.limit) { st.limit = Math.min(5000, n); most.value = st.limit; } typed(); } })),
        trees && h("label.check", {}, h("input", { type: "checkbox", checked: st.with_trees, onchange: e => { st.with_trees = e.target.checked; count(); } }), "Leave out stands without trees")), h("div", {}, says,
        placed && segments([{ value: "map", label: "Map" }, { value: "list", label: "List" }], st.view, v => { st.view = v; show(); }, "How to choose", "src-view"), panel)),
        !trees ? h("p.hint", {}, "The database has no trees for these stands.") : !kind().indexed && kind().count > 200000 && h("p.note", {}, icon("info", 18), h("span", {}, "This database has no index of its trees, so the app has to look through all of them. That can take several minutes. You can stop at any time.")), keep(), h("footer", {}, h("button", { onclick: () => close() }, "Cancel"), main)); show(); count();
    }
    const view = {};
    draw(); return [box];
  } });
  return brought && { ...brought, table };
}

/** The list of stands that fit, with a mark for each: the equal of the map. */
export function standLines({ ask, known, all, chosen, take, leave, room }) {
  const list = h("div.standlist"), foot = h("div.row.wrap"), el = h("div", {}, list, foot); let rows = [], top = [], total = 0, serial = 0;
  const marks = new Map(), line = s => h("div.standrow", {}, h("label.check", {}, marks.set(s, h("input", { type: "checkbox", checked: chosen(s), onchange: e => e.target.checked ? take([s]) : leave(s) })).get(s), h("b", {}, s.name), h("small", {}, [known.countyNames.get(s.state * 1000 + s.county), about(s, known.types)].filter(Boolean).join(", "))));
  const draw = () => { marks.clear(); const on = new Set(top.map(s => s.row)), rest = rows.filter(s => !on.has(s.row)); fill(list, top.length > 0 && [h("h3", {}, "Chosen"), top.map(line), h("h3", {}, "Others that fit")], rest.length ? rest.map(line) : h("p.quiet", {}, top.length ? "No other stand fits." : "No stand fits.")); fill(foot, h("span.quiet", {}, total > rows.length ? `${num(rows.length)} of ${num(total)} shown.` : ""), total > rows.length && h("button.small", { onclick: () => more().catch(oops) }, "Show more"), rows.length > 0 && h("button.small", { onclick: () => take(rows.filter(s => !chosen(s)).slice(0, room())) }, "Choose all shown")); };
  async function more() { const me = ++serial, r = await ask("page", { offset: rows.length, limit: 50 }, () => me === serial); if (!r || me !== serial) return; rows = [...rows, ...r.stands]; total = r.total; draw(); }
  el.refresh = () => { rows = []; top = all(); total = 0; fill(list, busy("Looking up the stands…")); fill(foot); return more().catch(oops); }; el.mark = () => { for (const [s, i] of marks) i.checked = chosen(s); }; return el;
}
