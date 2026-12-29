<script setup>
// One tooltip for the whole site: glossary words and keyword links. Mouse, keyboard (Tab, Escape) and touch (first tap shows, link inside leads on).
import { nextTick, onBeforeUnmount, onMounted, reactive, ref } from 'vue'
import { withBase, useRouter } from 'vitepress'
const G = __GLOSSARY__, K = __KEYWORDS__
const tip = reactive({ on: false, x: 0, y: 0, below: false, name: '', text: '', more: '', href: '' }), box = ref()
const router = useRouter()
let owner, touch = false, timer
function find(a) {
  const t = a.dataset.term ?? a.getAttribute('href')?.match(/GLOSSARY(?:\.html)?#(.+)$/)?.[1]
  if (t && G[t]) return { name: G[t].n, text: G[t].t, href: withBase(`/guide/GLOSSARY#${t}`), more: 'Glossary' }
  const k = a.getAttribute('href')?.match(/keywords\/([a-z-]+)(?:\.html)?#(.+)$/)
  const e = k && K[`${k[1]}#${k[2]}`]
  if (e && e.text && a.textContent.trim().replace(/`/g, '') === e.name) return { name: e.name, text: e.text, href: a.href, more: 'Full description' }
}
async function show(a) {
  const e = find(a); if (!e) return
  clearTimeout(timer); hide(); owner = a; Object.assign(tip, e, { on: true }); a.setAttribute('aria-describedby', 'site-tip')
  await nextTick()
  const r = a.getClientRects()[0] ?? a.getBoundingClientRect(), b = box.value.getBoundingClientRect(), m = 10
  tip.below = r.top < b.height + 24; tip.y = tip.below ? r.bottom + 8 : r.top - b.height - 8
  tip.x = Math.min(Math.max(m, r.left + r.width / 2 - b.width / 2), innerWidth - b.width - m)
}
function hide() { if (!tip.on) return; tip.on = false; owner?.removeAttribute('aria-describedby'); owner = undefined }
const link = e => e.target.closest?.('a.term, .vp-doc a[href*="GLOSSARY#"], .vp-doc a[href*="keywords/"]')
const over = e => { if (e.pointerType === 'touch') return; const a = link(e); if (a) { if (a !== owner) show(a) } else if (box.value?.contains(e.target)) clearTimeout(timer); else if (tip.on) { clearTimeout(timer); timer = setTimeout(hide, 180) } }
const focus = e => { const a = link(e); if (a && a.matches(':focus-visible')) show(a) }
const blur = () => { if (!touch) timer = setTimeout(hide, 120) }
const key = e => { if (e.key === 'Escape') hide() }
const down = e => { touch = e.pointerType === 'touch' }
function click(e) {
  const a = link(e)
  if (a?.dataset.term) { e.preventDefault(); e.stopPropagation(); return touch && owner !== a ? show(a) : router.go(withBase(`/guide/GLOSSARY#${a.dataset.term}`)) }
  if (a && touch && owner !== a && find(a)) { e.preventDefault(); e.stopPropagation(); return show(a) }
  if (!box.value?.contains(e.target) || e.target.closest('a')) hide()
}
const ev = [['pointerover', over], ['focusin', focus], ['focusout', blur], ['keydown', key], ['pointerdown', down], ['click', click, true]]
onMounted(() => { ev.forEach(a => document.addEventListener(...a)); addEventListener('scroll', hide, { passive: true }) })
onBeforeUnmount(() => { ev.forEach(a => document.removeEventListener(...a)); removeEventListener('scroll', hide) })
</script>

<template>
  <Transition name="tip">
    <div v-if="tip.on" id="site-tip" ref="box" class="tip" role="tooltip" :style="{ left: tip.x + 'px', top: tip.y + 'px' }">
      <strong>{{ tip.name }}</strong><p>{{ tip.text }}</p><a :href="tip.href">{{ tip.more }}</a>
    </div>
  </Transition>
</template>
