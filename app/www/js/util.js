// Small helpers: elements, requests, numbers, dialogs, messages.
export const $ = (s, r = document) => r.querySelector(s);
const SVG = new Set("svg path g circle rect line polyline polygon ellipse text title defs clipPath use".split(" "));
/** h("div.card", {onclick}, "text", child): an element. Text is always text, never HTML. */
export function h(tag, attrs, ...kids) {
  if (attrs === null || attrs === undefined || typeof attrs !== "object" || attrs instanceof Node || Array.isArray(attrs)) { kids.unshift(attrs); attrs = {}; }
  const [name, ...cls] = tag.split("."); const e = SVG.has(name) ? document.createElementNS("http://www.w3.org/2000/svg", name) : document.createElement(name || "div");
  if (cls.length) e.setAttribute("class", cls.join(" "));
  for (const [k, v] of Object.entries(attrs)) {
    if (v === undefined || v === null || v === false) continue;
    if (k.startsWith("on")) e.addEventListener(k.slice(2), v);
    else if (k === "class") e.setAttribute("class", [e.getAttribute("class"), v].filter(Boolean).join(" "));
    else if (k === "style" && typeof v === "object") for (const [a, b] of Object.entries(v)) e.style.setProperty(a, b);
    else if (k === "value" || k === "checked" || k === "selected" || k === "disabled" || k === "indeterminate") e[k] = v;
    else e.setAttribute(k, v === true ? "" : v);
  }
  add(e, kids); return e;
}
export function add(e, kids) { for (const k of [kids].flat(Infinity)) if (k !== null && k !== undefined && k !== false && k !== "") e.append(k instanceof Node ? k : String(k)); return e; }
export const fill = (e, ...kids) => { e.replaceChildren(); return add(e, kids); };

export class Failure extends Error { constructor(status, data) { super(data.error || "The app does not answer."); this.status = status; this.data = data; } }
export async function api(path, { method = "GET", body, raw, signal } = {}) {
  let r;
  try { r = await fetch("/api" + path, { method, signal, headers: { "X-FVSjl": "app", ...(raw ? {} : body !== undefined ? { "Content-Type": "application/json" } : {}) }, body: raw ?? (body !== undefined ? JSON.stringify(body) : undefined) }); }
  catch (e) { if (e.name === "AbortError") throw e; throw new Failure(0, { error: "The app does not answer. Is the window where it was started still open?" }); }
  const type = r.headers.get("Content-Type") || "";
  if (!r.ok) throw new Failure(r.status, type.includes("json") ? await r.json() : {});
  return type.includes("json") ? r.json() : r;
}
export const post = (p, body = {}) => api(p, { method: "POST", body });
export const put = (p, body) => api(p, { method: "PUT", body });
export const del = p => api(p, { method: "DELETE" });
export const qs = o => "?" + new URLSearchParams(Object.entries(o).filter(([, v]) => v !== undefined && v !== null && v !== "")).toString();

export function save(name, content, type = "text/plain") {
  const url = URL.createObjectURL(content instanceof Blob ? content : new Blob([content], { type })); const a = h("a", { href: url, download: name }); document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(url), 5000);
}
export async function saveXlsx(name, sheets) { save(name + ".xlsx", await (await api("/xlsx", { method: "POST", body: { name, sheets } })).blob()); }
export const csv = (cols, rows) => [cols, ...rows].map(r => r.map(x => x === null || x === undefined ? "" : /[",\r\n]/.test(x) ? '"' + String(x).replaceAll('"', '""') + '"' : x).join(",")).join("\r\n") + "\r\n";

export function num(x, digits) {
  if (x === null || x === undefined || Number.isNaN(x)) return "–";
  if (typeof x !== "number") return String(x);
  const a = Math.abs(x); const d = digits ?? (a >= 100 || Number.isInteger(x) ? 0 : a >= 10 ? 1 : 2);
  return x.toLocaleString("en-US", { maximumFractionDigits: d, minimumFractionDigits: 0 });
}
export const plural = (n, one, many = one + "s") => `${num(n)} ${n === 1 ? one : many}`;
export const later = (f, ms) => { let t; const g = (...a) => { clearTimeout(t); t = setTimeout(() => f(...a), ms); }; g.stop = () => clearTimeout(t); return g; };
export const copy = x => JSON.parse(JSON.stringify(x));
let serial = 0; export const uid = (p = "u") => p + (++serial) + Math.random().toString(36).slice(2, 6);

export const store = { get(k, d) { try { const v = localStorage.getItem("fvsjl." + k); return v === null ? d : JSON.parse(v); } catch { return d; } }, set(k, v) { try { localStorage.setItem("fvsjl." + k, JSON.stringify(v)); } catch { /* private window */ } } };

// ---- messages -----------------------------------------------------------------------------------------------------------------------------------
export function toast(text, { bad = false, action, run, ms = bad ? 9000 : 5000 } = {}) {
  const box = $("#toasts"); const t = h("div.toast", { class: bad ? "bad" : "", role: bad ? "alert" : "status" }, h("span", {}, text));
  if (action) t.append(h("button.link", { onclick: () => { t.remove(); run(); } }, action));
  t.append(h("button.icon", { "aria-label": "Close message", onclick: () => t.remove() }, icon("x"))); box.append(t); setTimeout(() => t.remove(), action ? Math.max(ms, 9000) : ms);
}
export const oops = e => { if (e.name !== "AbortError") { console.error(e); toast(e.message, { bad: true }); } };
/** Run an action of the user; a failure becomes a message. */
export const guard = f => async (...a) => { try { return await f(...a); } catch (e) { oops(e); } };

// ---- dialogs --------------------------------------------------------------------------------------------------------------------------------------
/** A dialog (or a panel at the side). `content(close)` gives its children. Resolves with what `close(x)` got. */
export function dialog({ title, content, side = false, wide = false, cls = "", onclose }) {
  return new Promise(done => {
    let result; const id = uid("d"); const d = h("dialog", { class: [side ? "side" : "", wide ? "wide" : "", cls].join(" "), "aria-labelledby": id });
    const close = x => { result = x; d.close(); };
    d.append(h("header", {}, h("h2", { id, tabindex: -1 }, title), h("button.icon", { "aria-label": "Close", onclick: () => close() }, icon("x"))));
    add(d, content(close, d)); d.addEventListener("close", () => { d.remove(); onclose?.(result); done(result); });
    d.addEventListener("mousedown", e => { if (e.target === d) { const r = d.getBoundingClientRect(); if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) close(); } });
    document.body.append(d); side ? d.showModal() : d.showModal(); (d.querySelector("[autofocus]") || d.querySelector("h2")).focus();
  });
}
export const confirm = (title, text, yes = "Yes", danger = false) => dialog({ title, content: close => [h("p", {}, text), h("footer", {}, h("button", { onclick: () => close(false) }, "Cancel"), h("button.main", { class: danger ? "danger" : "", autofocus: true, onclick: () => close(true) }, yes))] });
export function prompt(title, { label, value = "", yes = "Save", help } = {}) {
  return dialog({ title, content: close => { const i = h("input", { id: uid(), type: "text", value, autofocus: true, required: true }); return h("form", { method: "dialog", onsubmit: e => { e.preventDefault(); i.value.trim() && close(i.value.trim()); } }, h("div.field", {}, h("label", { for: i.id }, label), i, help && h("p.hint", {}, help)), h("footer", {}, h("button", { type: "button", onclick: () => close() }, "Cancel"), h("button.main", { type: "submit" }, yes))); } });
}
/** A button with a menu. items: [{label, icon, run, danger}] or null for a line. */
export function menu(label, items, attrs = {}) {
  const list = h("div.menu", { role: "menu", hidden: true }); const b = h("button", { "aria-haspopup": "menu", "aria-expanded": "false", ...attrs }, label); const box = h("div.menubox", {}, b, list);
  const shut = back => { if (list.hidden) return; list.hidden = true; b.setAttribute("aria-expanded", "false"); document.removeEventListener("pointerdown", out); back && b.focus(); }; const out = e => box.contains(e.target) || shut();
  b.addEventListener("click", () => {
    if (!list.hidden) return shut(); fill(list, (typeof items === "function" ? items() : items).filter(Boolean).map(i => i.line ? h("hr") : h("button", { role: "menuitem", class: i.danger ? "danger" : "", onclick: () => { shut(true); i.run(); } }, i.icon && icon(i.icon), h("span", {}, i.label, i.note && h("small", {}, i.note)))));
    list.hidden = false; b.setAttribute("aria-expanded", "true"); document.addEventListener("pointerdown", out); const r = list.getBoundingClientRect(); list.classList.toggle("left", r.left < 8); list.classList.toggle("up", r.bottom > innerHeight - 4 && r.height < b.getBoundingClientRect().top); list.querySelector("button")?.focus();
  });
  box.addEventListener("keydown", e => { if (list.hidden) return; const all = [...list.querySelectorAll("button")], i = all.indexOf(document.activeElement); if (e.key === "Escape") { e.stopPropagation(); e.preventDefault(); shut(true); } else if (e.key === "ArrowDown" || e.key === "ArrowUp") { e.preventDefault(); all[(i + (e.key === "ArrowDown" ? 1 : all.length - 1)) % all.length].focus(); } else if (e.key === "Tab") shut(); });
  return box;
}
/** Tabs with arrow keys. tabs: [{id, label, show(panel)}] */
export function tabs(list, start, onchange) {
  const panel = h("div.tabpanel", { role: "tabpanel", tabindex: -1, id: uid("p") }); const bar = h("div.tabs", { role: "tablist" }); let now;
  const go = (id, focus) => { now = list.find(t => t.id === id) || list[0]; for (const b of bar.children) { const on = b.dataset.id === now.id; b.setAttribute("aria-selected", on); b.tabIndex = on ? 0 : -1; if (on) { focus && b.focus(); panel.setAttribute("aria-labelledby", b.id); } } fill(panel); now.show(panel); onchange?.(now.id); };
  for (const t of list) bar.append(h("button", { role: "tab", id: uid("t"), "data-id": t.id, "aria-controls": panel.id, onclick: () => go(t.id) }, t.label));
  bar.addEventListener("keydown", e => { const i = list.indexOf(now); if (e.key === "ArrowRight" || e.key === "ArrowLeft") { e.preventDefault(); go(list[(i + (e.key === "ArrowRight" ? 1 : list.length - 1)) % list.length].id, true); } });
  go(start ?? list[0].id); return { el: h("div", {}, bar, panel), go };
}
export const busy = (text = "One moment…") => h("p.busy", { role: "status" }, h("span.spin", { "aria-hidden": true }), text);
export const empty = (title, text, ...more) => h("div.empty", {}, icon("forest", 56), h("h3", {}, title), text && h("p", {}, text), more);

// ---- pictures of buttons ------------------------------------------------------------------------------------------------------------------------------
const P = {
  x: "M6 6l12 12M18 6L6 18", plus: "M12 5v14M5 12h14", play: "M8 5l11 7-11 7z", pause: "M8 5v14M16 5v14", search: "M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14M16.2 16.2L21 21", sun: "M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M19 5l-2 2M7 17l-2 2", moon: "M20 14.5A8.5 8.5 0 1 1 9.5 4 7 7 0 0 0 20 14.5z",
  down: "M6 9l6 6 6-6", right: "M9 6l6 6-6 6", left: "M15 6l-6 6 6 6", save: "M12 4v11M7 11l5 5 5-5M5 20h14", trash: "M5 7h14M10 7V4h4v3M7 7l1 13h8l1-13M10 11v5M14 11v5", copy: "M9 9h11v11H9zM5 15H4V4h11v1", edit: "M4 20l1-4L16 5l3 3L8 19zM14 7l3 3", more: "M5 12h.01M12 12h.01M19 12h.01", info: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18M12 11v6M12 7.5h.01",
  map: "M9 4L3 6.5v13L9 17l6 3 6-2.5v-13L15 7zM9 4v13M15 7v13", eye: "M2 12s3.5-6.5 10-6.5S22 12 22 12s-3.5 6.5-10 6.5S2 12 2 12M12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6", check: "M5 12.5l4.5 4.5L19 7", warning: "M12 4L2.5 20h19zM12 10v5M12 17.5h.01", rotate: "M4 12a8 8 0 1 0 2.5-5.8M4 4v4.5h4.5", file: "M6 3h8l4 4v14H6zM14 3v4h4", table: "M4 5h16v14H4zM4 10h16M4 14.5h16M10 5v14", chart: "M4 4v16h16M7.5 15l4-5 3 3 5-7",
  book: "M4 5.5C7 4 10 4.5 12 6c2-1.5 5-2 8-.5V19c-3-1.5-6-1-8 .5-2-1.5-5-2-8-.5zM12 6v13.5", folder: "M3 6h6l2 2h10v11H3z", up: "M12 20V9M7 13l5-5 5 5M5 4h14", settings: "M4 7h10M18 7h2M4 17h2M10 17h10M14 7a2 2 0 1 0 4 0 2 2 0 0 0-4 0M6 17a2 2 0 1 0 4 0 2 2 0 0 0-4 0", clock: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18M12 7v5l3.5 2", undo: "M9 7H15a5 5 0 0 1 0 10H8M9 3L5 7l4 4", stop: "M7 7h10v10H7z", list: "M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01",
  forest: "M7 21v-4M7 17H3l2.5-4H4l3-5 3 5H8.5L11 17zM17 21v-5M17 16h-4.5L15 11.5h-1.5L17 5l3.5 6.5H19l2.5 4.5zM3 21h18",
  repeat: "M4 11a7 7 0 0 1 12-4l3 3M20 13a7 7 0 0 1-12 4l-3-3M19 5v5h-5M5 19v-5h5", target: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8M12 12h.01", grid: "M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z", mark: "M12 21V8M12 14H8l4-6 4 6zM18 4l2 2M20 4l-2 2M4 21h16", order: "M6 5v14M3 16l3 3 3-3M12 6h8M12 12h6M12 18h4", scale: "M12 4v16M6 20h12M5 7l7-1.5L19 7M5 7l-2.5 6h5zM19 7l-2.5 6h5z",
  plant: "M12 20v-7M12 13c0-4-3-6-7-6 0 4 3 6 7 6M12 11c0-3 2.5-5 6.5-5 0 3.5-2.5 5-6.5 5M4 20h16", seedling: "M12 20v-6M12 14c0-3-2-4.5-5-4.5 0 3 2 4.5 5 4.5M12 13c0-2.5 2-4 5-4 0 2.5-2 4-5 4M5 5h.01M12 4h.01M19 5h.01M4 20h16", sprout: "M7 20c0-4 1-5 5-5s5 1 5 5zM9 15c0-4-1-6-4-8M12 15V5M15 15c0-4 1-6 4-8", fertilizer: "M6 9h12l1 12H5zM8 9L7 4h10l-1 5M12 18v-4M12 14c-2 0-2.5-1-2.5-2.5 1.5 0 2.5 1 2.5 2.5", prune: "M12 21V4M12 9l4-3M12 9L8 6M12 13l5-2M5 15l4-1.5M4 18l5-1M20 14l-4 3M20 17l-4-3",
  burn: "M12 20c-3 0-5-2-5-4.5 0-3 3-4 3-7.5 3 1 4 3 4 4.5.5-.5 1-1 1-2 1.5 1.5 2 3 2 5 0 2.5-2 4.5-5 4.5M3 20h18", wildfire: "M12 21c-4 0-7-2.7-7-6.5C5 9.5 10 8.5 9.5 2.5c5 2 6.5 6 6 8.5 1-.5 1.5-1.5 1.5-3 1.5 1.8 2 4 2 6.5 0 3.8-3 6.5-7 6.5M12 21c-1.8 0-3-1.2-3-3s1.5-2.5 2.5-4.5c2 1 3.5 2.7 3.5 4.5S13.8 21 12 21", salvage: "M8 20V5M8 9l4-2M8 12L5 10M8 15l3-1.5M15 13l5 5M20 13l-5 5M4 20h8", pile: "M3 19h18M5 19l6-8M19 19l-6-8M8 19l5-7M16 19l-5-7M12 9c-1.5-1-1.5-2.5 0-5 1.5 2.5 1.5 4 0 5", chip: "M4 17h16v3H4zM6 13h.01M10 14h.01M14 13h.01M18 14h.01M8 10h.01M12 10h.01M16 10h.01M7 17V6h4", log: "M6 9h12a3 3 0 0 1 0 6H6M6 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6M6 12h.01M12 9l2-3",
  roots: "M12 3v8M12 11c-4 1-6 4-7 9M12 11c4 1 6 4 7 9M12 11v10M8.5 14.5l-4 1M15.5 14.5l4 1M12 15l-2.5 4M12 15l2.5 4M4 11h16", die: "M12 21V4M12 9l5-4M12 12L7 8M12 15l5-3M5 21h14", mistletoe: "M12 21v-8M12 13L6 6M12 13l6-7M8 4a1.5 1.5 0 1 0 0 3M16 4a1.5 1.5 0 1 1 0 3M12 6a2 2 0 1 0 0 4 2 2 0 0 0 0-4", stump: "M7 9v8l-3 3h16l-3-3V9M12 6c-2.8 0-5 1.2-5 2.7S9.2 11.4 12 11.4s5-1.2 5-2.7S14.8 6 12 6M12 8.7h.01", growth: "M4 20V13h3v7M10.5 20V9h3v11M17 20V4h3v16", mountain: "M3 19l6.5-12 4 7 2-3L21 19zM8 10l1.5 1.5L11 10", money: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18M15 8.5C14 7.5 13 7.3 12 7.3c-1.8 0-3 .9-3 2.2 0 3.2 6.2 1.8 6.2 5 0 1.4-1.4 2.3-3.2 2.3-1.3 0-2.5-.5-3.3-1.5M12 5.5v13", formula: "M17 5H8l5 7-5 7h9", code: "M8 7l-5 5 5 5M16 7l5 5-5 5M13.5 5l-3 14" };
// three trees of different size: 1 stays, 0 is cut
const CUT = { "thin-below": [[1, 9], [0, 4], [1, 8], [0, 3.5]], "thin-above": [[0, 9], [1, 4.5], [0, 8], [1, 5]], "thin-even": [[0, 9], [1, 5], [1, 8], [0, 4.5]], clearcut: [[0, 8], [0, 5], [0, 9], [0, 6]], "seed-tree": [[0, 6], [1, 9], [0, 5], [0, 7]], shelterwood: [[1, 9], [0, 6], [1, 9], [0, 5]], selection: [[1, 4], [0, 9], [1, 7], [1, 9]] };
export function icon(name, size = 20) {
  const s = h("svg", { viewBox: "0 0 24 24", width: size, height: size, fill: "none", stroke: "currentColor", "stroke-width": 1.7, "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true", class: "i" });
  if (CUT[name]) { CUT[name].forEach(([stay, t], i) => { const x = 3.6 + i * 5.6, y = 20 - t * 1.7; s.append(h("path", stay ? { d: `M${x} 20V${20 - 2}M${x - 2.3} 18L${x} ${y}L${x + 2.3} 18Z`, fill: "currentColor" } : { d: `M${x - 1} 20h2M${x - 2.1} 17.5L${x} ${y}L${x + 2.1} 17.5Z`, "stroke-dasharray": "1.6 2", "stroke-width": 1.2, opacity: .75 })); }); s.append(h("path", { d: "M1.5 20.6h21", "stroke-width": 1.2 })); }
  else s.append(h("path", { d: P[name] || P.info })); if (name === "more") s.setAttribute("stroke-width", 2.6); return s;
}
