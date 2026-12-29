<script setup>
// The pictures of one or more runs with a slider over the years. `runs="grow:Left alone,thin:Thinned"`.
import { computed, onBeforeUnmount, onMounted, ref, useId, watch } from 'vue'
import { pictures } from './pictures.js'
const props = defineProps({ runs: { type: String, required: true }, start: { type: [String, Number], default: 0 }, bare: Boolean })
const id = useId()
const list = computed(() => props.runs.split(',').map(r => { const [k, l] = r.split(':'); return { k: k.trim(), label: l?.trim() ?? k, pics: pictures[k.trim()] ?? [] } }))
const run = ref(0), at = ref(+props.start), playing = ref(false)
const pics = computed(() => list.value[run.value].pics), pic = computed(() => pics.value[Math.min(at.value, pics.value.length - 1)] ?? {})
const when = computed(() => pic.value.year + (pic.value.what ? ', ' + pic.value.what : ''))
const say = computed(() => `${when.value}: ${pic.value.trees} living trees, basal area ${pic.value.ba}, top height ${pic.value.height} feet`)
// another run keeps the year
watch(run, (n, o) => { const y = list.value[o].pics[at.value]?.year; const i = list.value[n].pics.findLastIndex(p => p.year <= y); at.value = Math.max(i, 0) })
let timer
function stop() { playing.value = false; clearInterval(timer) }
function play() {
  if (playing.value) return stop()
  if (at.value >= pics.value.length - 1) at.value = 0
  playing.value = true
  timer = setInterval(() => { if (at.value >= pics.value.length - 1) stop(); else at.value++ }, 900)
}
onMounted(() => { for (const r of list.value) for (const p of r.pics) { const i = new Image(); i.src = p.src } })
onBeforeUnmount(stop)
</script>

<template>
  <figure class="stand" :class="{ bare }">
    <div v-if="list.length > 1" class="runs" role="radiogroup" aria-label="Which run to show">
      <button v-for="(r, i) in list" :key="r.k" type="button" role="radio" :aria-checked="i === run" @click="stop(); run = i">{{ r.label }}</button>
    </div>
    <div class="scene"><img :src="pic.src" :alt="`The stand in ${say}`" width="960" height="560"></div>
    <div class="controls">
      <button type="button" class="play" :aria-label="playing ? 'Pause' : 'Play the years'" @click="play">
        <svg viewBox="0 0 24 24" aria-hidden="true"><path v-if="playing" d="M7 5h4v14H7zM13 5h4v14h-4z" /><path v-else d="M8 5v14l11-7z" /></svg>
      </button>
      <label class="sr" :for="id">Year</label>
      <input :id="id" v-model.number="at" type="range" min="0" :max="pics.length - 1" :aria-valuetext="say" @input="stop">
      <output :for="id">{{ when }}</output>
    </div>
    <dl class="numbers">
      <div><dt><a class="term" href="#" data-term="trees-per-acre">Trees per acre</a></dt><dd>{{ pic.trees }}</dd></div>
      <div><dt><a class="term" href="#" data-term="basal-area">Basal area</a></dt><dd>{{ pic.ba }} <small>sq ft</small></dd></div>
      <div><dt><a class="term" href="#" data-term="quadratic-mean-diameter">Average thickness</a></dt><dd>{{ pic.diameter }} <small>in</small></dd></div>
      <div><dt><a class="term" href="#" data-term="top-height">Top height</a></dt><dd>{{ pic.height }} <small>ft</small></dd></div>
    </dl>
    <div class="fallback"><slot /></div>
  </figure>
</template>
