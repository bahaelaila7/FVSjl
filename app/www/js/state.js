// What the page knows: the catalog, the open project, its plans and their results.
import { api, post, put, qs, later, copy, oops, toast, Failure } from "./util.js";
export const S = { cat: null, project: null, plans: [], plan: null, outcomes: new Map(), run: null, trouble: null, species: new Map(), history: [], auto: true };
const listeners = new Set();
/** Call f(what) when something changes: "plan", "run", "outcome", "plans". Ends with the page that asked for it. */
export function listen(f, el) { const g = w => el && !el.isConnected && g.seen ? listeners.delete(g) : (el?.isConnected && (g.seen = true), f(w)); listeners.add(g); return () => listeners.delete(g); }
export const tell = w => { for (const f of [...listeners]) f(w); };
export const P = (path = "") => `/p/${S.project.id}${path}`;
export const Q = (path = "", id = S.plan.id) => P(`/plans/${id}${path}`);
export const variant = code => S.cat.variants.find(v => v.code === code) || { code, name: code || "Unknown region", cycle: 10 };
export const activityKind = id => S.cat.activities.find(a => a.id === id);
export async function speciesOf(code) { if (!code) return []; if (!S.species.has(code)) S.species.set(code, api("/species/" + code)); return S.species.get(code); }

// ---- units -------------------------------------------------------------------------------------------------------------------------------------------
const METRIC = { "sq ft/acre": ["m²/ha", .2296], "trees/acre": ["trees/ha", 2.471], in: ["cm", 2.54], ft: ["m", .3048], "cu ft/acre": ["m³/ha", .06997], "bd ft/acre": ["m³/ha", .06997], acre: ["ha", 1], "tons/acre": ["t/ha", 2.242], "$/acre": ["$/ha", 2.471], mph: ["km/h", 1.609], "°F": ["°C", 1], SDI: ["SDI", 2.471], "relative density": ["relative density", .1441] };
export const isMetric = (v = S.plan?.variant) => !!variant(v).metric;
export const unit = (u, m = isMetric()) => m && METRIC[u] ? METRIC[u][0] : u;
/** The default of a field in the units of the region, rounded. */
export function defaultOf(f, m = isMetric()) { const d = f.default; if (!m || typeof d !== "number" || !METRIC[f.unit] || d >= 999) return d; if (f.unit === "°F") return Math.round((d - 32) / 1.8); const x = d * METRIC[f.unit][1]; return x >= 20 ? Math.round(x) : +x.toPrecision(2); }
export function rangeOf(f, m = isMetric()) { if (!m || !METRIC[f.unit]) return [f.min, f.max, f.step]; const k = METRIC[f.unit][1], r = x => x === undefined ? x : x * k >= 20 ? Math.round(x * k / 5) * 5 : +(x * k).toPrecision(1); return [r(f.min), r(f.max), f.step === undefined ? undefined : Math.max(1, r(f.step))]; }

// ---- plans -----------------------------------------------------------------------------------------------------------------------------------------------
/** Everything of the new project is read first; until then the old one stays complete, so that a page that is still at work finds its project. */
export async function openProject(id, again = false) { if (S.project?.id === id && !again) return; await flush().catch(() => {}); const [project, plans] = await Promise.all([api("/p/" + id), api(`/p/${id}/plans`)]); watching++; S.outcomes.clear(); S.plan = null; S.project = project; S.plans = plans; }
export async function refreshPlans() { S.plans = await api(P("/plans")); tell("plans"); }
export async function openPlan(id) {
  await flush(); S.plan = await api(P("/plans/" + id)); S.history = []; S.trouble = null; S.run = S.plan.state; tell("plan"); const st = S.plan.state;
  if (st.state === "done") await loadOutcome(id); if (st.state === "waiting" || st.state === "running") return watch(id); if (st.state !== "done" || st.stale) { if (small()) runPlan().catch(oops); else tell("run"); }
}
/** Opens the plan anew if the data of its stands were changed since it was last seen. */
export async function recheck(id) {
  if (S.plan?.id !== id || ["running", "waiting"].includes(S.run?.state)) return; await flush().catch(() => {}); if (["running", "waiting"].includes(S.run?.state) || S.plan?.state?.stale) return;
  const s = await api(Q("/run", id)).catch(() => null); if (s?.stale && S.plan?.id === id && !S.plan.state?.stale && !pending) S.plan = null;
}
export const small = () => S.plan.mode !== "keywords" && S.auto && S.plan.stands.length > 0 && S.plan.stands.reduce((n, s) => n + (s.copies || 1), 0) <= 8;
export async function loadOutcome(id) { const in_ = S.project.id, o = await api(Q("/outcome", id)); if (S.project.id !== in_) return o; S.outcomes.set(id, o); tell("outcome"); return o; }
/** Change the plan: f(plan). It is saved, and run again when it is small. */
export function change(f, { quiet = false, run = true } = {}) { S.history.push(copy(S.plan)); if (S.history.length > 60) S.history.shift(); f(S.plan); S.plan.state.stale = run || S.plan.state.stale; quiet || tell("plan"); pending = { id: S.plan.id, run: run || pending?.run }; store(); }
export function undo() { const old = S.history.pop(); if (!old) return; old.state = S.plan.state; S.plan = old; tell("plan"); pending = { id: old.id, run: true }; store(); }
let pending = null; const store = later(() => flush().catch(() => {}), 300);
export async function flush() {
  if (!pending || !S.plan) return; const { id, run } = pending; pending = null; store.stop?.(); if (S.plan.id !== id) return; const { id: _, state, ...body } = S.plan;
  try { const saved = await put(P("/plans/" + id), body); if (S.plan.id === id) S.plan.state = saved.state; const row = S.plans.find(p => p.id === id); if (row) Object.assign(row, { title: saved.title, activities: saved.activities.length, stands: saved.stands, state: saved.state }); tell("saved"); } catch (e) { oops(e); throw e; }
  if (run && small()) runPlan().catch(oops); else tell("run");       // nobody waits here for the run: another plan can be opened at once
}
let watching = 0;
export async function runPlan(agreed = false) {
  if (pending) { const p = pending; pending = { ...p, run: false }; await flush(); } const id = S.plan.id; S.trouble = null;
  let r; try { r = await post(Q("/run", id), { agreed }); if (S.plan?.id !== id) return; S.run = r; } catch (e) { if (S.plan?.id !== id) return; S.run = { state: "never" }; if (!(e instanceof Failure)) throw e; S.trouble = { message: e.message, reaches: e.data.reaches, field: e.data.field }; tell("run"); return; } tell("run"); return watch(id);
}
async function watch(id) {
  const me = ++watching; let wait = 120;
  while (me === watching && S.plan?.id === id) {
    await new Promise(r => setTimeout(r, wait)); wait = Math.min(700, wait * 1.25); if (me !== watching || S.plan?.id !== id) return; let s; try { s = await api(Q("/run", id)); } catch (e) { if (me !== watching || S.plan?.id !== id) return; S.trouble = { message: e.message }; tell("run"); return; } if (me !== watching || S.plan?.id !== id) return; S.run = s;
    if (s.state === "running" || s.state === "waiting") { tell("run"); continue; } S.plan.state = s; const row = S.plans.find(p => p.id === id); if (row) row.state = s; if (s.state === "failed") S.trouble = { message: s.message || "The run failed.", failed: true }; tell("run"); if (s.state === "done") await loadOutcome(id); return;
  }
}
export async function stopRun() { await api(Q("/run"), { method: "DELETE" }); }
export async function newPlan(body, from) { const p = await post(P("/plans"), body); await refreshPlans(); return p; }
export async function firstPlanFor(stand, title = "My plan") {
  const v = variant(stand.variant), y = Math.round(+stand.year || new Date().getFullYear()); return newPlan({ title, variant: stand.variant, table: stand.table || "FVS_StandInit", stands: [{ id: stand.id }], time: { end: y + 100, step: v.cycle }, seedlings: true, outputs: {}, activities: [], mgmt: "PLAN" });
}
/** Stands measured in different years begin together in the latest of them, unless the plan says otherwise. */
export function together(plan = S.plan) { const ids = new Set((plan.stands || []).map(s => s.id)), y = [...new Set((S.members || []).filter(s => ids.has(s.id)).map(s => Math.round(+s.year)).filter(Boolean))]; return y.length > 1 ? Math.max(...y) : null; }
/** Years at which periods start, as the server works them out. */
export function periods(plan = S.plan, first) { const t = plan.time || {}, step = +t.step || 10, end = +t.end, start = Math.max(first, +t.start || together(plan) || first), s = new Set([first, end]); for (let y = start; y < end; y += step) s.add(y); for (const y of t.extra || []) +y > first && +y < end && s.add(+y); return [...s].sort((a, b) => a - b); }
export const stands = (o = {}) => api(P("/stands") + qs(o));
/** The stands with these numbers, whatever else is in the project. */
export const standsNamed = async (table, ids) => (await post(P("/stands/named"), { table, ids })).stands;
export { toast };
