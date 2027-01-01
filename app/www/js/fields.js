// Forms made from the lists of the catalog.
import { h, fill, uid, num, icon, dialog, add } from "./util.js";
import { term, hint, findTerm } from "./gloss.js";
import { S, unit, defaultOf, rangeOf, speciesOf, isMetric } from "./state.js";

/** A form for `fields`; `values` holds only what differs from the defaults. `ctx`: { variant, own: species codes of the stand } */
export function form(fields, values, onchange, ctx = {}) {
  const box = h("div.fields"), extra = h("details.more"), m = isMetric(ctx.variant), rows = [];
  const get = f => values[f.name] !== undefined ? values[f.name] : defaultOf(f, m); const shown = f => !f.when || f.when.is.includes(String(get(fields.find(g => g.name === f.when.field)))) && shown(fields.find(g => g.name === f.when.field));
  const set = (f, v) => { const d = defaultOf(f, m); if (JSON.stringify(v) === JSON.stringify(d) && !m) delete values[f.name]; else values[f.name] = v; update(); onchange?.(f.name); };
  const update = () => { let n = 0; for (const [f, row] of rows) { row.hidden = !shown(f); if (f.more && !row.hidden) n++; } extra.hidden = !n; };
  const v = ctx.variant ?? S.plan?.variant;
  for (const f of fields) { if (f.type === "hidden" || f.not?.includes(v) || f.only && !f.only.includes(v)) continue; const row = field(f, get(f), v => set(f, v), ctx, m); rows.push([f, row]); (f.more ? extra : box).append(row); }
  if (rows.some(([f]) => f.more)) { extra.prepend(h("summary", {}, "More settings")); extra.open = fields.some(f => f.more && values[f.name] !== undefined && JSON.stringify(values[f.name]) !== JSON.stringify(f.default)); box.append(extra); } update(); return box;
}
export function field(f, value, set, ctx = {}, m = isMetric(ctx.variant)) {
  const id = uid("f"), u = unit(f.unit || "", m), label = h("label", { for: id }, f.term && findTerm(f.term) && f.label.toLowerCase() === f.term.toLowerCase() ? term(f.term, f.label) : f.label); const head = h("div.labelrow", {}, label, f.help && hint(f.help), f.term && findTerm(f.term) && f.label.toLowerCase() !== f.term.toLowerCase() && h("span.also", {}, term(f.term))); const err = h("p.error", { hidden: true, id: id + "e" });
  let input; const [lo, hi, step] = rangeOf(f, m);
  if (f.type === "slider") {
    const n = h("input", { type: "number", id, value: value ?? "", min: lo, step: "any", "aria-describedby": id + "u" }), r = h("input", { type: "range", min: lo, max: Math.max(hi, value || 0), step, value: value ?? lo, "aria-label": f.label, tabindex: -1 }); const mark = () => r.style.setProperty("--at", (r.value - r.min) / (r.max - r.min) * 100 + "%"); mark(); r.addEventListener("input", () => { n.value = r.value; mark(); set(+r.value); }); n.addEventListener("input", () => { if (n.value === "") return; r.value = n.value; mark(); set(+n.value); }); input = h("div.slider", {}, r, h("span.with", {}, n, h("span.unit", { id: id + "u" }, u)));
  } else if (f.type === "number") input = h("span.with", {}, h("input", { type: "number", id, value: value ?? "", min: lo, max: f.max, step: f.step || "any", placeholder: f.placeholder ?? "", oninput: e => { if (!e.target.validity.badInput) set(e.target.value === "" ? null : +e.target.value); } }), u && h("span.unit", {}, u));
  else if (f.type === "choice") input = f.options.length <= 3 && f.options.every(o => o.label.length < 24) ? segments(f.options, String(value), set, f.label, id) : h("select", { id, onchange: e => set(e.target.value) }, f.options.map(o => h("option", { value: o.value, selected: o.value === String(value) }, o.label)));
  else if (f.type === "scenario") input = S.project?.climates?.length ? h("select", { id, onchange: e => set(e.target.value) }, h("option", { value: "" }, "Choose…"), S.project.climates.map(c => h("option", { value: c, selected: c === value }, c))) : h("p", { id }, "This project has no table of climates yet. ", h("a", { href: "#/stands" }, "Bring one"), ".");
  else if (f.type === "species") input = speciesPicker(id, value || [], set, ctx, f.required ? "Choose species" : f.label.startsWith("Never") || f.label.startsWith("Cut") || f.label.startsWith("Best") ? "None chosen" : "All species");
  else if (f.type === "lines") input = h("textarea.mono", { id, rows: 5, spellcheck: "false", oninput: e => set(e.target.value) }, value || "");
  else if (f.type === "formula") input = h("input.mono", { id, type: "text", value: value ?? "", spellcheck: "false", autocomplete: "off", oninput: e => set(e.target.value) });
  else input = h("input", { id, type: "text", value: value ?? "", autocomplete: "off", oninput: e => set(e.target.value), placeholder: f.placeholder ?? "" });
  return h("div.field", { "data-name": f.name }, head, input, err);
}
export function showError(box, name, text) { for (const e of box.querySelectorAll(".error")) e.hidden = true; const f = box.querySelector(`[data-name="${CSS.escape(name || "")}"]`); if (!f) return false; const e = f.querySelector(".error"); e.textContent = text; e.hidden = false; f.closest("details")?.setAttribute("open", ""); f.querySelector("input,select,textarea,button")?.setAttribute("aria-invalid", "true"); return true; }
export function segments(options, value, set, label, id) {
  const box = h("div.segments", { role: "radiogroup", "aria-label": label, id }); const pick = (v, focus) => { for (const b of box.children) { const on = b.dataset.v === v; b.setAttribute("aria-checked", on); b.tabIndex = on ? 0 : -1; on && focus && b.focus(); } };
  for (const o of options) box.append(h("button", { type: "button", role: "radio", "data-v": o.value, onclick: () => { pick(o.value); set(o.value); } }, o.icon, o.label)); pick(value); if (!box.querySelector('[tabindex="0"]')) box.firstChild.tabIndex = 0;
  box.addEventListener("keydown", e => { const d = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key]; if (!d) return; e.preventDefault(); const all = [...box.children], n = all[(all.indexOf(document.activeElement) + d + all.length) % all.length]; pick(n.dataset.v, true); set(n.dataset.v); }); return box;
}
export function speciesPicker(id, value, set, ctx, none) {
  let list = [...value]; const text = h("span"), b = h("button.picker", { type: "button", id, onclick: open }, text, icon("down", 16)); let all = []; speciesOf(ctx.variant).then(a => { all = a; show(); });
  const name = c => all.find(s => s.code === c)?.name || c; const show = () => fill(text, list.length ? list.map(name).join(", ") : h("span.quiet", {}, none)); show();
  function open() {
    dialog({ title: "Choose species", content: close => {
      const pick = new Set(list), out = h("div.checks"); const own = ctx.own || []; const draw = q => { const m = all.filter(s => !q || `${s.name} ${s.code} ${s.plants} ${s.fia}`.toLowerCase().includes(q.toLowerCase())); const row = s => h("label.check", {}, h("input", { type: "checkbox", checked: pick.has(s.code), onchange: e => e.target.checked ? pick.add(s.code) : pick.delete(s.code) }), h("span", {}, s.name), h("small", {}, s.code)); const a = m.filter(s => own.includes(s.code)), z = m.filter(s => !own.includes(s.code)); fill(out, a.length > 0 && [h("h3", {}, "In this stand"), a.map(row)], z.length > 0 && [h("h3", {}, a.length ? "Other species of the region" : "Species of the region"), z.map(row)], !m.length && h("p.quiet", {}, "No species of this name in the region.")); }; draw("");
      return [h("input", { type: "search", placeholder: "Search by name or code", "aria-label": "Search species", autofocus: true, oninput: e => draw(e.target.value) }), out, h("footer", {}, h("button", { onclick: () => close([]) }, "Clear"), h("button.main", { onclick: () => close([...pick]) }, "Use these"))];
    } }).then(r => { if (r) { list = r; show(); set(r); } b.focus(); });
  }
  return b;
}
/** What was chosen, in a few words. */
export function describe(kind, values, names = c => c, m = isMetric()) {
  if (!kind) return ""; const get = f => values?.[f.name] !== undefined ? values[f.name] : defaultOf(f, m); const at = n => kind.fields.find(f => f.name === n); const ok = f => !f.when || f.when.is.includes(String(get(at(f.when.field)))) && ok(at(f.when.field)); const out = [];
  if (kind.id === "keyword") return [values?.keyword, ...(values?.values || [])].filter(Boolean).join(" "); if (kind.id === "text") return (values?.lines || "").split("\n")[0];
  for (const f of kind.fields) { if (!ok(f)) continue; const v = get(f), set = values?.[f.name] !== undefined && JSON.stringify(values[f.name]) !== JSON.stringify(f.default); if (v === null || v === undefined || v === "" || (f.more && !set) || f.name === "measure") continue; const low = f.label[0].toLowerCase() + f.label.slice(1); if (f.type === "species") { v.length && out.push((f.name === "species" ? "" : low + " ") + v.map(names).join(", ")); } else if (f.type === "choice") { if (!set) continue; out.push(low + ": " + f.options.find(o => o.value === String(v))?.label); } else if (typeof v === "number") { if (v === 0 && !set) continue; out.push(`${low} ${num(v)}${f.unit ? (f.unit.startsWith("%") ? "" : " ") + unit(f.unit, m) : ""}`); } else out.push(`${low} ${v}`); if (out.length === 4) break; }
  return out.join(", ");
}
