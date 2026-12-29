import list from '../../guide/tutorials/img/pictures.json'
const url = import.meta.glob('../../guide/tutorials/img/*/*.svg', { query: '?url', import: 'default', eager: true })
export const pictures = Object.fromEntries(Object.entries(list).map(([k, v]) => [k, v.map(p => ({ ...p, src: url[`../../guide/tutorials/img/${p.file}`] }))]))
