// Clicks through the app like a new user: look, add a thinning, see what changes, compare, write a keyword file, bring trees.
//   node test/app/browser.mjs "http://127.0.0.1:8425/?key=..." [folder for pictures]
// Needs the package playwright-core and a Chromium (CHROME=/path/to/it). Use a folder of projects that is only for the test: it makes and deletes plans.
import { chromium } from 'playwright-core'
const [url, out] = process.argv.slice(2); let n = 0; const bad = []
const ok = (c, what) => { n++; if (!c) { bad.push(what); console.log('FAILED:', what) } }
const b = await chromium.launch({ executablePath: process.env.CHROME || undefined, args: ['--no-sandbox'] }); const p = await b.newPage({ viewport: { width: 1360, height: 900 } }); const base = new URL(url).origin + '/'
p.on('pageerror', e => ok(false, 'script error: ' + e.message)); p.on('console', m => m.type() === 'error' && !/40[09]|422/.test(m.text()) && ok(false, 'console: ' + m.text())); const shot = async name => out && p.screenshot({ path: `${out}/${name}.png` })
const go = async h => { await p.goto(base + h); await p.waitForLoadState('networkidle') }; const settled = async () => { await p.waitForTimeout(700); await p.waitForFunction(() => !document.querySelector('.status .spin') && !document.querySelector('.pictures.old'), null, { timeout: 60000 }); await p.waitForTimeout(250) }
const fact = async (label, col) => parseFloat((await p.locator('.compare tbody tr', { hasText: label }).first().locator('td').nth(col).innerText()).replaceAll(',', '').replace('−', '-'))

// the first look
await p.goto(url); ok(!p.url().includes('key='), 'the key leaves the address'); await p.waitForSelector('.pictures img', { timeout: 90000 }); await settled()
ok(await p.locator('h1').innerText() === 'BEAR_CREEK', 'the example stand is open'); ok(await p.locator('.pictures figure').count() === 2, 'two pictures side by side'); ok(await p.evaluate(() => [...document.querySelectorAll('.pictures img')].every(i => i.naturalWidth > 0)), 'the pictures are drawn')
ok(await p.locator('.chart').count() === 4, 'four charts')

// a new plan: nothing done, then a thinning
await p.click('text=New plan'); await p.fill('dialog input', 'Test plan'); await p.click('dialog >> text=Create'); await p.waitForSelector('.start'); await settled(); ok(await p.locator('.pictures figure').count() === 1, 'an untouched stand is one picture')
await p.click('.quick >> text=Take out small trees'); await p.waitForSelector('dialog.activity'); await settled(); await p.waitForSelector('.pictures.two'); const slider = p.locator('dialog.activity .slider input[type=number]').first(); await slider.fill('70'); await settled(); await shot('activity'); await p.click('dialog >> text=Done'); await settled()
ok(await p.locator('.events li').count() === 1, 'the thinning is in the list'); ok(/trees per acre are cut/.test(await p.locator('.events .result').innerText()), 'the list says what was cut'); ok(await fact('Trees', 0) > await fact('Trees', 1), 'fewer trees than left alone'); ok(await fact('Mean thickness', 1) > await fact('Mean thickness', 0), 'and thicker ones'); await shot('main')

// the year: slider, keyboard, chart
const range = p.locator('.time input[type=range]'); await range.focus(); await p.keyboard.press('End'); await p.waitForTimeout(300); const y = await p.locator('.year').innerText(); ok(y === '2125', 'End goes to the last year'); await p.keyboard.press('ArrowLeft'); ok(await p.locator('.year').innerText() === '2115', 'arrow keys move by a step'); ok(await p.locator('.facts h2').innerText() === 'In 2115', 'the numbers follow')
// move the pin by keyboard and by mouse
await p.locator('.pin').first().focus(); const before = await p.locator('.events .date').innerText(); await p.keyboard.press('ArrowRight'); await settled(); const after = await p.locator('.events .date').innerText(); ok(+after === +before + 10, 'the pin moves by a step with the arrow key')
const pin = await p.locator('.pin').first().boundingBox(); await p.mouse.move(pin.x + 16, pin.y + 16); await p.mouse.down(); await p.mouse.move(pin.x + 200, pin.y + 16, { steps: 6 }); await p.mouse.up(); await settled(); ok(+await p.locator('.events .date').innerText() > +after, 'the pin can be dragged'); await p.click('[aria-label="Undo the last change"]'); await settled(); ok(await p.locator('.events .date').innerText() === after, 'undo')
// off, on; a second activity by search; when needed
await p.locator('.switch input').first().uncheck(); await settled(); ok(await p.locator('.pictures figure').count() === 1, 'switched off, the stand is left alone'); await p.locator('.switch input').first().check(); await settled()
await p.click('.add'); await p.fill('dialog input[type=search]', 'burn'); await p.locator('dialog .pick').first().click(); await p.waitForSelector('dialog.activity'); await p.click('dialog >> role=radio[name="When needed"]'); await p.waitForTimeout(600); ok(await p.locator('dialog.activity #cond').count() === 1, 'a condition can be chosen'); await p.click('dialog >> text=Done'); await settled(); ok(await p.locator('.status .bad').count() === 0, 'it runs')
// words are explained
await p.locator('.compare .term').first().hover(); await p.waitForSelector('#tip:not([hidden])'); ok((await p.locator('#tip').innerText()).length > 20, 'a word is explained'); await p.keyboard.press('Escape'); ok(await p.locator('#tip').isHidden(), 'Escape closes the explanation')
// look around
await p.locator('.pictures figure').last().hover(); await p.locator('.turn').last().click(); await p.waitForSelector('.scene canvas'); await p.waitForTimeout(500); await shot('around'); await p.keyboard.press('Escape')
// search
await p.keyboard.press('Control+k'); await p.keyboard.type('thindbh'); await p.waitForTimeout(400); ok(await p.locator('.found [role=option]').count() > 0, 'search finds a keyword'); await p.keyboard.press('Escape')
// keyword file, by hand
const plan = p.url(); await p.click('.planfoot >> text=Keyword file'); await p.waitForSelector('.keytext a'); ok(/THIN/.test(await p.locator('.keytext').innerText()), 'the keyword file has the thinning'); await p.click('text=Write by hand'); await p.click('dialog >> text=Make a copy'); await p.waitForSelector('textarea.keyedit'); const t = await p.inputValue('textarea.keyedit'); await p.fill('textarea.keyedit', t.replace(/^STOP/m, 'SYSTEMX\nSTOP')); await p.waitForSelector('text=Not a keyword of FVS'); await p.fill('textarea.keyedit', t); await p.click('.keyfile >> text=Run'); await p.waitForSelector('.pictures img', { timeout: 60000 }); await settled(); ok(await p.locator('.compare').count() === 1, 'a keyword file written by hand has results')
// all results
await go(plan.split('/').slice(3).join('/').replace('#/plan', '#/details')); await p.waitForSelector('table.data'); ok(await p.locator('table.data tbody tr').count() >= 11, 'the summary table'); await p.click('role=tab[name="Trees by size"]'); await p.waitForSelector('.chart .bar'); await p.click('role=tab[name="Own chart"]'); await p.waitForSelector('.chart .plot path'); await p.selectOption('.controls select >> nth=0', 'density'); await p.waitForSelector('.chart .ref'); await shot('density'); await p.click('role=tab[name="Text report"]'); await p.waitForSelector('.reporttext div'); await p.click('role=tab[name="Files"]'); await p.waitForSelector('text=run.key')
// bring trees
await go('#/stands'); const [choose] = await Promise.all([p.waitForEvent('filechooser'), p.click('.drop button')]); await choose.setFiles({ name: 'mine.csv', mimeType: 'text/csv', buffer: Buffer.from('plot,species,dbh,height\n1,DF,8.5,60\n1,PP,12,70\n2,DF,5,38\n') }); await p.waitForSelector('dialog.wide form'); await p.locator('dialog .formgrid input').first().fill('MINE'); await p.click('dialog >> text=Bring the trees'); await p.waitForSelector('h1:has-text("MINE")'); ok(await p.locator('table.data tbody tr').count() === 3, 'three trees came in'); await shot('stand')
await p.click('text=Make a plan for it'); await p.waitForSelector('.start'); await settled(); ok(await p.locator('.compare').count() === 1, 'the new stand grows')
// keyboard only: every control can be reached and has a name
ok(await p.evaluate(() => [...document.querySelectorAll('button, a[href], input, select, textarea')].filter(e => e.offsetParent && !(e.innerText?.trim() || e.getAttribute('aria-label') || e.labels?.length || e.title || e.querySelector('img[alt]')?.alt)).map(e => e.outerHTML.slice(0, 120))).then(l => (l.length && console.log(l), !l.length)), 'every control has a name')
// clean up
const drop = async () => { await p.click('[aria-label="Menu of the plan"]'); await p.click('.menu >> text=Delete the plan'); await p.waitForTimeout(500) }; await drop(); ok(await p.locator('.toast >> text=Bring it back').count() > 0, 'a deleted plan can come back')
await b.close(); console.log(`${n - bad.length} of ${n} checks passed`); process.exit(bad.length ? 1 : 0)
