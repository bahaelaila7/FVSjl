// Records docs/images/app.gif: the web app in action. Run by hand, when the look of the app has changed:
//
//   julia --project=app app/run.jl --projects <new empty folder> --port 8441 --no-browser
//   node record.mjs "<address with key>" app.gif          (CHROME=path of a Chrome)
//
// It needs playwright-core, gifenc and pngjs; copy this file into a folder where they are installed. It REPLACES the plans of the project that is opened.
import { chromium } from 'playwright-core'; import gifenc from 'gifenc'; import { PNG } from 'pngjs'; import { writeFileSync, mkdirSync } from 'node:fs'
const { GIFEncoder, quantize } = gifenc, [url, out = 'app.gif', check] = process.argv.slice(2), W = 1040, H = 676
const b = await chromium.launch({ executablePath: process.env.CHROME || undefined, args: ['--no-sandbox'] }), p = await b.newPage({ viewport: { width: W, height: H }, reducedMotion: 'reduce' }); p.setDefaultTimeout(20000)
const wait = ms => p.waitForTimeout(ms), settled = async () => { await wait(600); await p.waitForFunction(() => !document.querySelector('.status .spin') && !document.querySelector('.pictures.old'), null, { timeout: 90000 }); await p.waitForLoadState('networkidle'); await wait(250) }

// ---- frames: a picture of the page with a pointer drawn into it ----
const frames = []; let at = [W * .52, H * .8], page
const ARROW = [[0, 0], [0, 17.5], [4.1, 13.9], [6.9, 20.3], [9.9, 19], [7.2, 12.8], [12.6, 12.4]], SIZE = 1.25
const inside = (x, y, poly) => { let c = false; for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) { const [a, d] = poly[i], [e, f] = poly[j]; if (d > y !== f > y && x < (e - a) * (y - d) / (f - d) + a) c = !c } return c }
const edge = (x, y, poly) => { let m = 1e9; for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) { const [a, d] = poly[j], [e, f] = poly[i], t = Math.max(0, Math.min(1, ((x - a) * (e - a) + (y - d) * (f - d)) / ((e - a) ** 2 + (f - d) ** 2))); m = Math.min(m, Math.hypot(x - a - t * (e - a), y - d - t * (f - d))) } return m }
function pointer(px) {
  const poly = ARROW.map(([x, y]) => [x * SIZE, y * SIZE]), [X, Y] = at.map(Math.round), q = 4
  for (let y = -3; y < 30; y++) for (let x = -3; x < 20; x++) {
    if (X + x < 0 || Y + y < 0 || X + x >= W || Y + y >= H) continue; let dark = 0, light = 0
    for (let i = 0; i < q * q; i++) { const u = x + (i % q + .5) / q, v = y + (Math.floor(i / q) + .5) / q; if (inside(u, v, poly)) dark++; else if (edge(u, v, poly) < 1.6) light++ }
    if (!dark && !light) continue; const k = 4 * ((Y + y) * W + X + x), n = q * q; for (let c = 0; c < 3; c++) px[k + c] = Math.round((px[k + c] * (n - dark - light) + 255 * light + [22, 32, 26][c] * dark) / n)
  }
}
async function shoot(ms, fresh = true) { if (fresh || !page) page = PNG.sync.read(await p.screenshot()).data; const px = new Uint8Array(page); pointer(px); frames.push({ px, ms }) }
const hold = ms => { frames.at(-1).ms += ms }
const ease = t => t < .5 ? 2 * t * t : 1 - (2 - 2 * t) ** 2 / 2
async function move(x, y, { n, each, fresh = false } = {}) { const [a, d] = at; n ??= Math.max(6, Math.min(14, Math.round(Math.hypot(x - a, y - d) / 38))); for (let i = 1; i <= n; i++) { const t = ease(i / n); at = [a + (x - a) * t, d + (y - d) * t]; await p.mouse.move(...at); if (each) await each(i); await shoot(50, fresh || i === n) } }
const middle = async (l, fx = .5, fy = .5) => { const r = await l.boundingBox(); return [r.x + r.width * fx, r.y + r.height * fy] }
async function click(l, fx, fy) { await move(...await middle(l, fx, fy)); hold(120); await p.mouse.down(); await p.mouse.up() }

// ---- the story ----
await p.goto(url); await p.waitForSelector('.pname')
await p.evaluate(async () => {
  const ask = (m, path, body) => fetch('/api' + path, { method: m, headers: { 'X-FVSjl': 'app', 'Content-Type': 'application/json' }, body: body && JSON.stringify(body) }).then(r => r.json())
  const id = (await ask('GET', '/projects'))[0].id; for (const x of await ask('GET', `/p/${id}/plans`)) await ask('DELETE', `/p/${id}/plans/${x.id}`)
  await ask('POST', `/p/${id}/plans`, { title: 'My plan', variant: 'IE', table: 'FVS_StandInit', stands: [{ id: 'BEAR_CREEK' }], time: { end: 2125, step: 10 }, seedlings: false, activities: [] })
})
await p.goto(url); await p.waitForSelector('.pictures img', { timeout: 300000 }); await settled(); await p.mouse.move(...at)
const range = p.locator('.time input[type=range]'), years = async i => { const r = await range.boundingBox(), k = (r.height > 0 ? 9 : 9); return [r.x + k + (r.width - 2 * k) * i / 10, r.y + r.height / 2] }
await shoot(1100)
// something is done
await click(p.locator('.start .quick button').first()); await p.waitForSelector('dialog.activity'); await settled(); await shoot(1300)
await click(p.locator('dialog.activity >> text="Done"')); await settled(); await shoot(1300)
// the years go by
await move(...await years(1)); await p.mouse.down(); for (let i = 2; i <= 8; i++) { const [x, y] = await years(i), [a] = at; for (const t of [.5, 1]) { at = [a + (x - a) * t, y]; await p.mouse.move(...at); if (t === 1) await wait(260); await shoot(t === 1 ? 330 : 60) } } await p.mouse.up(); await wait(150); hold(900)
// the cut comes later
const pin = p.locator('.pin').first(); await move(...await middle(pin)); hold(150); await p.mouse.down(); const [x0, y0] = at, [x1] = await years(1), [x2] = await years(4); await move(x0 + x2 - x1, y0, { n: 10, fresh: true }); await p.mouse.up(); await wait(100); await shoot(200); await settled(); await shoot(1500)
// look around
await click(p.locator('.turn').last()); await p.waitForSelector('.scene canvas'); await wait(500); await shoot(400); const c = p.locator('.scene canvas'); await move(...await middle(c, .7, .6)); await p.mouse.down(); await move(...await middle(c, .3, .52), { n: 14, fresh: true }); await p.mouse.up(); await shoot(800)
await click(p.locator('dialog[open] header button').last()); await wait(300); await shoot(150)
// the charts
await move(W * .68, H * .45); const top = await p.locator('.chartgrid').evaluate(e => e.getBoundingClientRect().top - 130), n = 10; let done = 0
for (let i = 1; i <= n; i++) { const y = Math.round(top * ease(i / n)); await p.evaluate(d => scrollBy(0, d), y - done); done = y; await shoot(60) } await wait(200); await shoot(300)
const plot = p.locator('.chart .plot').first(); await move(...await middle(plot, .35, .5), { fresh: true }); await move(...await middle(plot, .8, .45), { n: 14, fresh: true }); hold(2300)
await b.close()

// ---- the GIF: one palette for all; what stays the same is transparent ----
const often = new Map(), sample = []; for (let f = 0; f < frames.length; f += 3) { const q = frames[f].px; for (let i = (f * 7) % 23 * 4; i < q.length; i += 44) { const k = q[i] << 16 | q[i + 1] << 8 | q[i + 2]; often.set(k, (often.get(k) || 0) + 1); if (i % 5 === 0) sample.push(q[i], q[i + 1], q[i + 2], 255) } }
const rgb = k => [k >> 16, k >> 8 & 255, k & 255], far = (a, c) => 2 * (a[0] - c[0]) ** 2 + 4 * (a[1] - c[1]) ** 2 + 3 * (a[2] - c[2]) ** 2, NONE = 255
// the most frequent colors (page, sky, ground) exactly as they are, the rest by a quantizer
const pal = []; for (const [k] of [...often].sort((a, c) => c[1] - a[1]).slice(0, 4000)) { if (pal.length >= 110) break; const c = rgb(k); if (pal.every(a => far(a, c) > 55)) pal.push(c) }
for (const c of quantize(new Uint8Array(sample), 255 - pal.length, { format: 'rgb565' })) pal.push(c.slice(0, 3)); while (pal.length < 256) pal.push([0, 0, 0])
const known = new Map(), nearest = k => { let v = known.get(k); if (v === undefined) { const c = rgb(k); let m = 1e9; for (let i = 0; i < 255; i++) { const d = far(pal[i], c); if (d < m) { m = d; v = i } } known.set(k, v) } return v }
const indexed = q => { const r = new Uint8Array(W * H); for (let k = 0, i = 0; k < r.length; k++, i += 4) r[k] = nearest(q[i] << 16 | q[i + 1] << 8 | q[i + 2]); return r }
const gif = GIFEncoder(); let last; const parts = []
for (const f of frames) {
  const ix = indexed(f.px); let same = !!last
  const cut = new Uint8Array(W * H); for (let k = 0; k < W * H; k++) if (last && ix[k] === last[k]) cut[k] = NONE; else { cut[k] = ix[k]; same = false }
  if (same) { parts.at(-1).ms += f.ms; continue }
  parts.push({ cut, ms: f.ms }); last = ix
}
parts.forEach((q, i) => gif.writeFrame(q.cut, W, H, { palette: i ? undefined : pal, delay: q.ms, transparent: i > 0, transparentIndex: NONE, dispose: 1, repeat: 0 })); gif.finish(); writeFileSync(out, gif.bytes())
console.log(`${parts.length} frames, ${(parts.reduce((s, q) => s + q.ms, 0) / 1000).toFixed(1)} s, ${(gif.bytes().length / 1e6).toFixed(2)} MB`)
if (check) { mkdirSync(check, { recursive: true }); let t = 0; frames.forEach((f, i) => { t += f.ms; if (f.ms > 250) { const g = new PNG({ width: W, height: H }); g.data = Buffer.from(f.px); writeFileSync(`${check}/${String(i).padStart(3, '0')}.png`, PNG.sync.write(g)) } }) }
