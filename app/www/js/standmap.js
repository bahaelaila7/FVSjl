// Stands of a large table on a map: groups of neighbours that split up when you zoom in. The outlines come with the app (map.json); nothing is loaded from elsewhere.
import { h, fill, icon, api, post, num, plural, busy, later, oops } from "./util.js";
import { P, variant } from "./state.js";

let data; export const places = () => data ??= fetch("/map.json").then(r => r.json()).then(d => ({ ...d, types: new Map(d.type), countyNames: new Map(d.county.map(c => [c[0] * 1000 + c[1], c[2]])), names: new Map(d.state.filter(s => s[0]).map(s => [s[0], s[1]])) })).catch(e => { data = undefined; throw e; });
const wx = o => (o + 180) / 360, wy = a => (1 - Math.asinh(Math.tan(a * Math.PI / 180)) / Math.PI) / 2; export const world = (lat, lon) => ({ x: wx(lon), y: wy(lat) });
let shapes; const paths = async () => shapes ??= places().then(d => {
  const path = lines => { const p = new Path2D(); for (const l of lines) { let x = l[0], y = l[1]; p.moveTo(wx(x / 1000), wy(y / 1000)); for (let i = 2; i < l.length; i += 2) { x += l[i]; y += l[i + 1]; p.lineTo(wx(x / 1000), wy(y / 1000)); } } return p; };
  const label = (n, x, y) => ({ n, x: wx(x / 1000), y: wy(y / 1000) }); return { land: path(d.land), states: path(d.states), counties: path(d.counties), state: d.state.map(s => label(s[1], s[2], s[3])), county: d.county.filter(c => c.length > 3).map(c => label(c[2], c[3], c[4])) };
});

let traced; /** The same outlines as lists of points between 0 and 1, each with its box [west, north, east, south]: for the map of the project, which is drawn as SVG. */
export const outlines = async () => traced ??= Promise.all([places(), paths()]).then(([d, names]) => {
  const line = l => { const p = [], b = [9, 9, -9, -9]; let x = 0, y = 0; for (let i = 0; i < l.length; i += 2) { x += l[i]; y += l[i + 1]; const q = [wx(x / 1000), wy(y / 1000)]; p.push(q); b[0] = Math.min(b[0], q[0]); b[1] = Math.min(b[1], q[1]); b[2] = Math.max(b[2], q[0]); b[3] = Math.max(b[3], q[1]); } return { p, b }; };
  return { land: d.land.map(line), states: d.states.map(line), counties: d.counties.map(line), state: names.state, county: names.county };
});

/** Questions about the stands of a database, one after the other, because one process answers them. `filter()` gives what to look for. */
export function asker(where, table, filter, gone) {
  let chain = Promise.resolve();
  const run = async (op, ask) => { let r = await post(where, { op, table: table(), filter: filter(), ...ask }); while (r.state === "running" || r.state === "waiting") { await new Promise(x => setTimeout(x, 150)); if (gone()) return; r = await api(where); } if (r.state !== "done") throw new Error(r.message || "The database could not be read."); return r.result; };
  return (op, ask = {}, wanted = () => true) => { const mine = chain.catch(() => 0).then(() => gone() || !wanted() ? undefined : run(op, ask)); chain = mine; return mine; };
}
/** What a stand is, in plain words. */
export function about(s, types) {
  const t = s.type > 0 && types?.get(s.type); return [variant(s.variant).name, s.year ? `measured in ${s.year}` : "", t ? `forest type ${t.replace(" / ", " and ").replaceAll(" / ", ", ")}` : "", s.age > 0 ? `${num(s.age)} years old` : "", s.trees === null || s.trees === undefined ? "" : s.trees ? plural(s.trees, "tree record") : "no trees"].filter(Boolean).join(", ");
}
export const fiaNote = table => /_(cond|plot)$/i.test(table) && h("p.hint", {}, "The FIA moves its plots on the map by up to a mile on purpose, and exchanges some on private land with similar ones in the same county. A point is not the true place.");

/**
 * The map. `ask` as from asker(); `marks()`: the chosen stands with x and y; `take(stands)`, `leave(stand)`: change the choice; `chosen(s)`: is it chosen; `most()`: how many more may be taken.
 * `with_trees()`: leave out stands without trees. Gives an element with refresh() (after a change of the filters) and mark() (after a change of the choice).
 */
export function standMap({ ask, marks, take, leave, chosen, most, with_trees = () => false }) {
  const canvas = h("canvas", { tabindex: 0, role: "application", "aria-label": "Map of the stands. Plus and minus zoom, the arrows move the map. The list has the same stands." }), says = h("p.hint", { role: "status" }), card = h("div.mapcard", { hidden: true }), wait = h("span.mapwait", { hidden: true }, h("span.spin")); const ctx = canvas.getContext("2d");
  const tool = (name, text, f, more = {}) => h("button.small", { type: "button", onclick: f, ...more }, name && icon(name, 16), text); let mode = "", W = 0, H = 0, ready = null, got = null, v = null, serial = 0, line = null, types;
  const MODES = [["box", "Draw a box"], ["free", "Draw a line around"]], setMode = m => { mode = m; modes.forEach((b, i) => b.setAttribute("aria-pressed", String(MODES[i][0] === mode))); canvas.classList.toggle("drawing", !!mode); }, modes = MODES.map(([m, t]) => tool("", t, () => { setMode(mode === m ? "" : m); tellMode(); }, { "aria-pressed": "false" }));
  const tellMode = () => mode ? says.textContent = mode === "box" ? "Drag over the map from corner to corner. All stands in the box are taken." : "Draw a line around the stands with the mouse or a finger. All stands inside are taken." : words();
  const el = h("div.standmap", {}, h("div.row.wrap.maptools", {}, tool("", "+", () => zoom(2), { "aria-label": "Zoom in" }), tool("", "−", () => zoom(.5), { "aria-label": "Zoom out" }), tool("", "Show all", () => { whole(); }), h("span.space"), modes), h("div.mapview", {}, canvas, wait, card), says);
  const css = n => getComputedStyle(el).getPropertyValue(n).trim(), least = () => Math.min(W, H) * .9, X = x => (x - v.x) * v.k + W / 2, Y = y => (y - v.y) * v.k + H / 2, back = (px, py) => [(px - W / 2) / v.k + v.x, (py - H / 2) / v.k + v.y], MAX = 2 ** 24;
  const level = () => Math.log2(v.k / 256), short = n => n < 1000 ? String(n) : n < 99500 ? num(n / 1000, n < 9950 ? 1 : 0) + "k" : n < 1e6 ? num(n / 1000, 0) + "k" : num(n / 1e6, 1) + "M";
  let frame = 0; const paint = () => { cancelAnimationFrame(frame); frame = requestAnimationFrame(draw); };
  function draw() {
    if (!v || !W) return; const d = devicePixelRatio || 1, c = { land: css("--card"), sea: css("--sunk"), line: css("--line"), line2: css("--line2"), ink: css("--ink2"), dot: css("--green"), on: css("--onGreen"), pick: css("--s2") }; ctx.setTransform(d, 0, 0, d, 0, 0); ctx.fillStyle = c.sea; ctx.fillRect(0, 0, W, H);
    if (ready) {
      ctx.setTransform(d * v.k, 0, 0, d * v.k, d * (W / 2 - v.x * v.k), d * (H / 2 - v.y * v.k)); ctx.lineJoin = "round"; ctx.fillStyle = c.land; ctx.fill(ready.land); if (level() > 4.4) { ctx.strokeStyle = c.line2; ctx.lineWidth = .6 / v.k; ctx.stroke(ready.counties); } ctx.strokeStyle = c.line2; ctx.lineWidth = 1.2 / v.k; ctx.stroke(ready.states); ctx.stroke(ready.land); ctx.setTransform(d, 0, 0, d, 0, 0);
      const names = level() > 7.2 ? ready.county : level() > 3.6 ? ready.state : []; ctx.fillStyle = c.ink; ctx.font = "500 12px Inter, system-ui, sans-serif"; ctx.textAlign = "center"; ctx.textBaseline = "middle"; for (const n of names) { const x = X(n.x), y = Y(n.y); if (x > -60 && x < W + 60 && y > 0 && y < H) ctx.fillText(n.n, x, y); }
    }
    for (const g of got?.groups || []) { const x = X(g[0]), y = Y(g[1]), r = radius(g[2]); if (x < -r || y < -r || x > W + r || y > H + r) continue; ctx.beginPath(); ctx.arc(x, y, r, 0, 7); ctx.fillStyle = c.dot; ctx.fill(); ctx.lineWidth = 2; ctx.strokeStyle = c.land; ctx.stroke(); if (g[2] > 1) { ctx.fillStyle = c.on; ctx.font = "650 12px Inter, system-ui, sans-serif"; ctx.textAlign = "center"; ctx.textBaseline = "middle"; ctx.fillText(short(g[2]), x, y + .5); } }
    const m = marks().filter(s => typeof s.x === "number"), seen = m.filter(s => { const x = X(s.x), y = Y(s.y); return x > -9 && y > -9 && x < W + 9 && y < H + 9; }), big = seen.length <= 60 || level() > 9; for (const s of seen) { const x = X(s.x), y = Y(s.y); ctx.beginPath(); ctx.arc(x, y, big ? 9 : 4, 0, 7); ctx.fillStyle = c.pick; ctx.fill(); ctx.lineWidth = big ? 2 : 1; ctx.strokeStyle = c.land; ctx.stroke(); if (big) { ctx.beginPath(); ctx.moveTo(x - 4, y); ctx.lineTo(x - 1, y + 3.5); ctx.lineTo(x + 4.5, y - 3.5); ctx.strokeStyle = "#1c140a"; ctx.lineWidth = 2.2; ctx.stroke(); } }
    { const lat = Math.atan(Math.sinh(Math.PI * (1 - 2 * v.y))), mile = v.k / (24901 * Math.cos(lat)); let n = 1; for (const q of [.1, .2, .5, 1, 2, 5, 10, 20, 50, 100, 200, 500, 1000]) if (q * mile < 130) n = q; const l = n * mile, y = H - 12; ctx.textAlign = "right"; ctx.textBaseline = "alphabetic"; ctx.font = "500 12px Inter, system-ui, sans-serif"; ctx.strokeStyle = ctx.fillStyle = c.ink; ctx.lineWidth = 2; ctx.beginPath(); ctx.moveTo(W - 12 - l, y - 5); ctx.lineTo(W - 12 - l, y); ctx.lineTo(W - 12, y); ctx.lineTo(W - 12, y - 5); ctx.stroke(); ctx.fillText(plural(n, "mile"), W - 14, y - 8); }
    if (line) { ctx.beginPath(); line.forEach((p, i) => i ? ctx.lineTo(...p) : ctx.moveTo(...p)); ctx.closePath(); ctx.globalAlpha = .18; ctx.fillStyle = c.pick; ctx.fill(); ctx.globalAlpha = 1; ctx.strokeStyle = c.pick; ctx.lineWidth = 2; ctx.stroke(); }
    canvas.dataset.seen = got ? got.view : "";
  }
  const radius = n => n === 1 ? 6.5 : 11 + 3 * Math.log10(n);
  let known; places().then(d => { known = d; words(); }).catch(() => 0);
  const and = l => l.length > 1 ? l.slice(0, -1).join(", ") + " and " + l.at(-1) : l[0], where = () => { const p = got.places.filter(q => q[0] > 0); if (!known || !p.length || p.length > 59) return ""; const st = [...new Set(p.map(q => q[0]))], s = c => known.names.get(c) || "state " + c; return " in " + (st.length === 1 && p.length <= 3 && p.every(q => q[1] > 0) ? `${and(p.map(q => known.countyNames.get(q[0] * 1000 + q[1]) || "county " + q[1]))}, ${s(st[0])}` : st.length <= 4 ? and(st.map(s)) : "") + (st.length > 4 ? plural(st.length, "state") : ""); };
  const words = () => { if (!got || mode) return; const one = got.groups.filter(g => g[2] === 1).length, more = got.groups.length - one, m = marks().length; says.textContent = (got.view ? `In view: ${plural(got.view, "stand")}${where()}${more ? `, shown as ${plural(more, "group")}${one ? ` and ${plural(one, "single point")}` : ""}` : ""}.` : got.fit ? "No stand in this part of the map." : "No stand fits.") + (got.none ? ` ${plural(got.none, "stand has", "stands have")} no position and ${got.none === 1 ? "is" : "are"} only in the list.` : "") + (m ? ` ${num(m)} chosen.` : ""); };
  async function load() {
    if (!v || !W || !el.isConnected) return; const me = ++serial, [w, n] = back(-40, -40), [e, s] = back(W + 40, H + 40); wait.hidden = false;
    try { const r = await ask("map", { box: [w, n, e, s], cell: 2 ** Math.round(Math.log2(72 / v.k)) }, () => me === serial); if (r && me === serial) { got = r; mode ? tellMode() : words(); paint(); } } catch (x) { oops(x); } finally { if (me === serial) wait.hidden = true; }
  }
  const soon = later(load, 140), look = (x, y, k) => { k = Math.min(MAX, Math.max(least(), k)); v = { x: Math.min(1, Math.max(0, x)), y: Math.min(1, Math.max(0, y)), k }; hide(); paint(); soon(); };
  const calm = matchMedia("(prefers-reduced-motion: reduce)"); function fly(x, y, k) { k = Math.min(MAX, Math.max(least(), k)); if (calm.matches) return look(x, y, k); const a = { ...v }, t0 = performance.now(), step = t => { const p = Math.min(1, (t - t0) / 260), q = p * (2 - p), z = a.k * (k / a.k) ** q, m = Math.abs(k / a.k - 1) < .01 ? q : (1 / a.k - 1 / z) / (1 / a.k - 1 / k); look(a.x + (x - a.x) * m, a.y + (y - a.y) * m, z); if (p < 1 && el.isConnected) requestAnimationFrame(step); }; requestAnimationFrame(step); }
  const zoom = (f, px = W / 2, py = H / 2) => { const [x, y] = back(px, py), k = Math.min(MAX, Math.max(least(), v.k * f)); fly(x - (px - W / 2) / k, y - (py - H / 2) / k, k); }, fit = (b, fill_ = .8) => [(b[0] + b[2]) / 2, (b[1] + b[3]) / 2, Math.min(W * fill_ / Math.max(b[2] - b[0], 1e-9), H * fill_ / Math.max(b[3] - b[1], 1e-9), 2 ** 19)];
  let firsts = 0; async function whole(first) { const me = first ? ++firsts : 0, r = got?.whole !== undefined && !first ? got : await ask("map", { box: [0, 0, 1, 1], cell: 1 }).catch(oops); if (!r || first && me !== firsts) return; const [x, y, k] = fit(r.whole || [.13, .3, .35, .45]); first ? look(x, y, k) : fly(x, y, k); }
  const hide = () => { card.hidden = true; };
  async function open_(g) {
    if (Math.max(g[6] - g[4], g[7] - g[5]) * MAX > 24 && v.k < MAX / 2) return fly(...fit([g[4], g[5], g[6], g[7]], .6).with(2, Math.max(v.k * 2, fit([g[4], g[5], g[6], g[7]], .6)[2])));
    card.hidden = false; fill(card, busy()); const e = 1e-9, r = await ask("page", { box: [g[4] - e, g[5] - e, g[6] + e, g[7] + e], limit: 50 }).catch(oops); if (!r) return hide(); types ??= (await places()).types;
    const show = () => fill(card, h("button.icon.small", { "aria-label": "Close", onclick: () => { hide(); canvas.focus(); } }, icon("x", 16)), r.total > 1 && h("p", {}, h("b", {}, `${plural(r.total, "stand")} at this place`), h("small", {}, ", for example measured in several years")), r.stands.map(s => h("div.at", {}, h("div", {}, h("b", {}, s.name), h("small", {}, about(s, types))), h("button.small", { class: chosen(s) ? "" : "main", onclick: () => { chosen(s) ? leave(s) : take([s]); show(); } }, chosen(s) ? "Leave it out" : "Take it"))), r.total > r.stands.length && h("p.hint", {}, `${num(r.total - r.stands.length)} more. The list has them all.`)); show();
  }
  async function area(points) {
    const n = most(); if (n < 1) { says.textContent = "You have as many stands as you allow. Raise “At most” to take more."; return; } says.textContent = "Taking the stands…"; const r = await ask("area", { area: points.map(p => back(...p)), limit: n, with_trees: with_trees() }).catch(oops); if (!r) return words();
    take(r.stands); const k = r.stands.length; says.textContent = !r.inside ? "No stand in there." : !k ? `None of the ${num(r.inside)} stands in there has trees.` : k === r.inside ? `All ${plural(k, "stand")} in there taken.` : `${num(k)} of ${plural(r.inside, "stand")} in there taken` + (k >= n ? `, because you allow no more (“At most”).` : ". The others have no trees.");
  }
  // mouse, finger, keyboard
  const down = new Map(); let start = null, far = 0; const at = e => { const r = canvas.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top]; };
  canvas.addEventListener("pointerdown", e => { if (!v) return; canvas.setPointerCapture(e.pointerId); down.set(e.pointerId, at(e)); far = 0; start = { v: { ...v }, p: at(e), d: 0 }; if (mode && down.size === 1) line = [at(e)]; if (down.size === 2) { line = null; const [a, b] = [...down.values()]; start = { v: { ...v }, p: [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2], d: Math.hypot(a[0] - b[0], a[1] - b[1]) }; far = 99; } });
  canvas.addEventListener("pointermove", e => {
    const p = at(e); if (!down.has(e.pointerId)) { if (got && !mode) canvas.style.cursor = hit(p) ? "pointer" : ""; return; } down.set(e.pointerId, p); far = Math.max(far, Math.hypot(p[0] - start.p[0], p[1] - start.p[1]));
    if (down.size === 2) { const [a, b] = [...down.values()], k = Math.min(MAX, Math.max(least(), start.v.k * Math.hypot(a[0] - b[0], a[1] - b[1]) / start.d)), m = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2], x = (start.p[0] - W / 2) / start.v.k + start.v.x, y = (start.p[1] - H / 2) / start.v.k + start.v.y; return look(x - (m[0] - W / 2) / k, y - (m[1] - H / 2) / k, k); }
    if (line) { const a = line[0]; mode === "box" ? line = [a, [p[0], a[1]], p, [a[0], p[1]]] : line.push(p); return paint(); } if (far > 4 && start) look(start.v.x - (p[0] - start.p[0]) / start.v.k, start.v.y - (p[1] - start.p[1]) / start.v.k, start.v.k);
  });
  const up = e => { if (!down.delete(e.pointerId)) return; const l = line; line = null; if (down.size) { start = { v: { ...v }, p: [...down.values()][0], d: 0 }; return; } if (e.type === "pointercancel") return paint(); if (l && far > 6) { setMode(""); paint(); return area(l); } if (far <= 4) { const g = hit(at(e)); g ? open_(g) : hide(); } paint(); }; canvas.addEventListener("pointerup", up); canvas.addEventListener("pointercancel", up);
  const hit = p => { let best = null, d = 1e9; for (const g of got?.groups || []) { const q = Math.hypot(X(g[0]) - p[0], Y(g[1]) - p[1]) - radius(g[2]); if (q < d) { d = q; best = g; } } return d < 5 ? best : null; };
  canvas.addEventListener("wheel", e => { e.preventDefault(); if (!v) return; const [px, py] = at(e), [x, y] = back(px, py), k = Math.min(MAX, Math.max(least(), v.k * 2 ** (-Math.max(-120, Math.min(120, e.deltaY)) / 200))); look(x - (px - W / 2) / k, y - (py - H / 2) / k, k); }, { passive: false }); canvas.addEventListener("dblclick", e => { if (!mode && !hit(at(e))) zoom(2, ...at(e)); });
  canvas.addEventListener("keydown", e => { if (!v) return; const m = { ArrowLeft: [-.25, 0], ArrowRight: [.25, 0], ArrowUp: [0, -.25], ArrowDown: [0, .25] }[e.key]; if (m) look(v.x + m[0] * W / v.k, v.y + m[1] * H / v.k, v.k); else if (e.key === "+" || e.key === "=") zoom(2); else if (e.key === "-") zoom(.5); else if (e.key === "0") whole(); else if (e.key === "Enter" && got) { const g = hit([W / 2, H / 2]) || got.groups.slice().sort((a, b) => Math.hypot(X(a[0]) - W / 2, Y(a[1]) - H / 2) - Math.hypot(X(b[0]) - W / 2, Y(b[1]) - H / 2))[0]; if (g) open_(g).then?.(() => card.querySelector(".at button")?.focus()); } else return; e.preventDefault(); });
  new ResizeObserver(() => { const r = canvas.parentElement.getBoundingClientRect(); if (!r.width || (r.width === W && r.height === H)) return; const old = W; W = r.width; H = r.height; const d = devicePixelRatio || 1; canvas.width = W * d; canvas.height = H * d; if (v) { v.k = Math.max(least(), v.k * (old ? W / old : 1)); paint(); soon(); } else whole(true); }).observe(el);
  new MutationObserver(paint).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] }); paths().then(p => { ready = p; paint(); }).catch(oops);
  el.refresh = () => { got = null; hide(); return v ? ask("map", { box: [0, 0, 1, 1], cell: 1 }).then(r => { if (!r) return; got = r; if (r.whole) look(...fit(r.whole)); else soon(); }).catch(oops) : W ? whole(true) : undefined; }; el.mark = () => { paint(); mode || words(); }; return el;
}
