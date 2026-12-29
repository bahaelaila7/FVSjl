<script setup>
import { withBase } from 'vitepress'
import StandPlayer from './StandPlayer.vue'
const paths = [
  { h: 'New to forests', p: 'Learn the few words you need, then grow, thin and burn a stand of your own.', a: [['Forests in ten minutes', '/guide/FOREST_BASICS'], ['First tutorial', '/guide/tutorials/01-first-stand']] },
  { h: 'You know FVS', p: 'Your keyword files run as they are, with the same numbers, from the same command line.', a: [['Install and run', '/guide/GETTING_STARTED'], ['Keywords', '/guide/KEYWORDS']] },
  { h: 'You write programs', p: 'Run thousands of stands on all processor cores, or step through one and decide on the way.', a: [['Library guide', '/guide/LIBRARY'], ['Many stands', '/guide/tutorials/07-many-stands']] },
]
</script>

<template>
  <div class="home">
    <header>
      <h1>See how a forest grows</h1>
      <p>FVSjl shows what happens to a piece of forest over the next hundred years if you leave it alone, thin it, plant it or let it burn. It is the
        Forest Vegetation Simulator of the US Forest Service, rewritten in Julia.</p>
      <p class="go"><a class="main" :href="withBase('/guide/GETTING_STARTED')">Get started</a><a :href="withBase('/guide/tutorials/01-first-stand')">Do the first tutorial</a></p>
    </header>
    <StandPlayer runs="grow:Left alone,thin:Thinned,replant:Cut and replanted,fire:Wildfire" bare />
    <p class="hint">One acre in northern Idaho. Move the slider, or choose what happens to it.</p>
    <section class="paths" aria-label="Where to start">
      <article v-for="x in paths" :key="x.h"><h2>{{ x.h }}</h2><p>{{ x.p }}</p><ul><li v-for="l in x.a" :key="l[1]"><a :href="withBase(l[1])">{{ l[0] }}</a></li></ul></article>
    </section>
  </div>
</template>
