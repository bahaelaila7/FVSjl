// The glossary (docs/guide/GLOSSARY.md, the same as in the guide) and the explanations that appear at words.
import { h, api, fill, uid } from "./util.js";
let terms = [], byName = new Map(), finder = null;
export async function loadGlossary() {
  terms = await api("/glossary"); byName = new Map(); for (const t of terms) for (const n of [t.term, ...t.also]) byName.set(n.toLowerCase(), t);
  const names = [...byName.keys()].filter(n => n.length > 2).sort((a, b) => b.length - a.length).map(n => n.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")); finder = new RegExp(`(?<![\\p{L}\\d-])(${names.join("|")})(?![\\p{L}\\d-])`, "giu");
}
export const allTerms = () => terms;
export const findTerm = n => byName.get(String(n).toLowerCase());

const tip = h("div", { id: "tip", role: "tooltip", hidden: true }); let owner = null, timer, kept = false;
export function initTips() { document.body.append(tip); tip.addEventListener("pointerenter", () => clearTimeout(timer)); tip.addEventListener("pointerleave", () => kept || hide(150)); addEventListener("scroll", () => place(), true); addEventListener("keydown", e => { if (e.key === "Escape" && !tip.hidden) { e.stopPropagation(); e.preventDefault(); hide(0); } }, true); addEventListener("pointerdown", e => { if (!tip.contains(e.target) && e.target.closest?.("[data-tip]") !== owner) hide(0); }); }
function place() {
  if (tip.hidden || !owner) return; if (!owner.isConnected) return hide(0); const r = owner.getBoundingClientRect(), w = tip.offsetWidth, t = tip.offsetHeight; const x = Math.max(8, Math.min(innerWidth - w - 8, r.left + r.width / 2 - w / 2)); const up = r.top > t + 14; tip.style.left = x + "px"; tip.style.top = (up ? r.top - t - 8 : r.bottom + 8) + "px";
}
function show(el, content, keep) {
  clearTimeout(timer); kept = keep; owner = el; fill(tip, content()); const host = el.closest("dialog") || document.body; if (tip.parentNode !== host) host.append(tip); tip.hidden = false; el.setAttribute("aria-describedby", "tip"); place();
}
function hide(ms = 0) { clearTimeout(timer); const f = () => { tip.hidden = true; owner?.removeAttribute("aria-describedby"); owner = null; kept = false; }; ms ? timer = setTimeout(f, ms) : f(); }
/** Explain an element while the pointer or the focus is on it; a click or touch keeps the explanation open. */
export function explain(el, content) {
  el.dataset.tip = ""; const c = () => typeof content === "function" ? content() : content;
  el.addEventListener("pointerenter", e => { if (e.pointerType === "touch") return; clearTimeout(timer); timer = setTimeout(() => show(el, c, false), 180); }); el.addEventListener("pointerleave", e => e.pointerType === "touch" || kept || hide(200));
  el.addEventListener("focus", () => el.matches(":focus-visible") && show(el, c, false)); el.addEventListener("blur", () => setTimeout(() => tip.contains(document.activeElement) || hide(100), 0)); return el;
}
const card = t => [h("strong", {}, t.term), t.also.length > 0 && h("small", {}, " also: " + t.also.slice(0, 3).join(", ")), h("p", {}, t.paragraphs[0] || ""), h("a", { href: "#/glossary/" + encodeURIComponent(t.term) }, "In the glossary")];
/** A word with its explanation; plain text when the glossary does not have it. */
export function term(name, text = name) {
  const t = findTerm(name); if (!t) return document.createTextNode(text);
  const b = h("button.term", { type: "button" }, text); explain(b, () => card(t)); b.addEventListener("click", e => { e.preventDefault(); show(b, () => card(t), true); }); return b;
}
/** Text in which the first use of each word of the glossary is explained. */
export function glossed(text, skip = []) {
  const out = [], used = new Set(skip.map(s => findTerm(s))); let at = 0; if (!finder) return [text]; finder.lastIndex = 0;
  for (const m of text.matchAll(finder)) { const t = findTerm(m[1]); if (used.has(t) || /^(fvs|cycle|stand|acre)$/i.test(t.term)) continue; used.add(t); out.push(text.slice(at, m.index), term(m[1])); at = m.index + m[1].length; }
  out.push(text.slice(at)); return out;
}
/** A small (i) with a text. */
export function hint(text) { const b = h("button.hintmark", { type: "button", "aria-label": "Explanation: " + text }, "?"); explain(b, () => h("p", {}, text)); b.addEventListener("click", e => { e.preventDefault(); show(b, () => h("p", {}, text), true); }); return b; }
