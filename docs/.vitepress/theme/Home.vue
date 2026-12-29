<script setup>
import { withBase } from 'vitepress'
import StandPlayer from './StandPlayer.vue'
const paths = [
  { h: 'New users', p: 'Learn the basic forest terms, then simulate the growth, thinning and burning of an example stand.', a: [['Introduction to forest terms', '/guide/FOREST_BASICS'], ['First tutorial', '/guide/tutorials/01-first-stand']] },
  { h: 'FVS users', p: 'Existing keyword files run without changes, give the same results and use the same command line.', a: [['Installation and first run', '/guide/GETTING_STARTED'], ['Keywords', '/guide/KEYWORDS']] },
  { h: 'Landscape planning', p: 'Share a harvest target among many stands, limit contiguous clear cuts, or follow a beetle outbreak across a forest.', a: [['Landscape tutorials', '/guide/tutorials/09-landscape-harvest'], ['Landscape keywords', '/guide/keywords/landscape']] },
  { h: 'Developers', p: 'Run thousands of stands on all processor cores, or control the simulation of a stand step by step from a program.', a: [['Library guide', '/guide/LIBRARY'], ['Multiple stands', '/guide/tutorials/07-many-stands']] },
]
</script>

<template>
  <div class="home">
    <header>
      <h1>Forest growth and yield simulation</h1>
      <p>FVSjl simulates the development of a forest stand over a hundred years, without treatment or with thinning, planting and fire. It is a Julia
        implementation of the Forest Vegetation Simulator (FVS) of the US Forest Service.</p>
      <p class="go"><a class="main" :href="withBase('/guide/GETTING_STARTED')">Installation</a><a :href="withBase('/guide/tutorials/01-first-stand')">First tutorial</a></p>
    </header>
    <StandPlayer runs="grow:No treatment,thin:Thinned,replant:Cut and replanted,fire:Wildfire" bare />
    <p class="hint">One acre in northern Idaho. Move the slider to change the year, or select a treatment.</p>
    <section class="paths" aria-label="Getting started">
      <article v-for="x in paths" :key="x.h"><h2>{{ x.h }}</h2><p>{{ x.p }}</p><ul><li v-for="l in x.a" :key="l[1]"><a :href="withBase(l[1])">{{ l[0] }}</a></li></ul></article>
    </section>
  </div>
</template>
