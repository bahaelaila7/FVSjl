import DefaultTheme from 'vitepress/theme'
import { h } from 'vue'
import StandPlayer from './StandPlayer.vue'
import Home from './Home.vue'
import Tips from './Tips.vue'
import './style.css'

export default {
  extends: DefaultTheme,
  Layout: () => h(DefaultTheme.Layout, null, { 'layout-bottom': () => h(Tips) }),
  enhanceApp({ app }) { app.component('StandPlayer', StandPlayer); app.component('Home', Home) },
}
