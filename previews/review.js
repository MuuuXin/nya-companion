'use strict'
const el = id => document.getElementById(id)
const groups = {
    '办公': ['hands', 'work', 'tap', 'typing', 'doze'],
    '懒人沙发': ['rest', 'still', 'swing', 'roll'],
    '其他动作': ['standing', 'run']
}
const files = {}
const clips = new Map(timeline.clips.map(c => [c.id, c]))
const images = new Map()
const number = n => String(n).padStart(2, '0')
const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches
let clip, index, screens, offsets, timer, playing = false
function add(parent, tag, text) {
    const node = document.createElement(tag)
    if (text) node.textContent = text
    parent.append(node)
    return node
}
function paint(canvas, refs) {
    const ctx = canvas.getContext('2d')
    ctx.clearRect(0, 0, canvas.width, canvas.height)
    ctx.imageSmoothingQuality = 'high'
    for (const ref of refs) {
        const [id, i] = ref.split('/')
        const { columns, width, height } = timeline.sheets[id]
        ctx.drawImage(images.get(id), i % columns * width, Math.floor(i / columns) * height,
            width, height, 0, 0, canvas.width, canvas.height)
    }
}
function show(n) {
    const len = clip.beats.length
    index = (n + len) % len
    const beat = clip.beats[index]
    screens.forEach((screen, i) => paint(screen, beat.cells[i]))
    el('status').value = number(index + 1) + ' / ' + number(len) + '    ' + beat.ms + ' ms'
    el('time').value = (offsets[index] / 1000).toFixed(2) + ' / ' + (offsets[len] / 1000).toFixed(2) + ' s'
    el('position').value = index
    const rail = el('frames')
    const prev = rail.querySelector('[aria-pressed=true]')
    if (prev) prev.setAttribute('aria-pressed', 'false')
    const current = rail.children[index]
    current.setAttribute('aria-pressed', 'true')
    const a = current.getBoundingClientRect(), b = rail.getBoundingClientRect()
    if (a.left < b.left || a.right > b.right) rail.scrollLeft += a.left - b.left - (b.width-a.width)/2
}
function advance() {
    clearTimeout(timer)
    if (!playing) return
    timer = setTimeout(() => { show(index + 1); advance() }, clip.beats[index].ms / Number(el('speed').value))
}
function play(on) {
    playing = on
    el('symbol').setAttribute('d', on ? 'M6 5h3v14H6zM15 5h3v14h-3z' : 'M7 4 20 12 7 20z')
    el('play').setAttribute('aria-label', on ? '暂停' : '播放')
    advance()
}
function seek(n) { play(false); show(n) }
function select() {
    clip = clips.get(location.hash.slice(1)) || clips.get('hands')
    for (const item of el('nav').querySelectorAll('a')) {
        if (item.hash === '#' + clip.id) item.setAttribute('aria-current', 'page')
        else item.removeAttribute('aria-current')
    }
    el('title').textContent = clip.name
    el('note').textContent = clip.note
    el('stage').replaceChildren()
    screens = clip.labels.map(name => {
        const box = add(el('stage'), 'figure')
        const screen = add(box, 'canvas')
        screen.width = 528
        screen.height = 572
        add(box, 'figcaption', name)
        return screen
    })
    el('downloads').replaceChildren()
    for (const [text, file] of files[clip.id] || []) {
        const link = add(el('downloads'), 'a', text)
        link.href = 'petting/' + file
        link.target = '_blank'
    }
    el('frames').replaceChildren()
    el('position').max = clip.beats.length - 1
    offsets = [0]
    clip.beats.forEach((beat, i) => {
        offsets.push(offsets[i] + beat.ms)
        const button = add(el('frames'), 'button')
        button.setAttribute('aria-label', '第 ' + (i+1) + ' 帧，停留 ' + beat.ms + ' 毫秒')
        button.setAttribute('aria-pressed', 'false')
        const thumb = add(button, 'canvas')
        thumb.width = 192
        thumb.height = 208
        paint(thumb, beat.cells.at(-1))
        add(button, 'b', number(i + 1))
        add(button, 'span', beat.ms + ' ms')
        button.onclick = () => seek(i)
    })
    show(0)
    play(!reduced && clip.id !== 'still')
}
async function start() {
    const requests = Object.entries(timeline.sheets).map(async ([key, sheet]) => {
        const img = new Image()
        img.src = '../resources/' + sheet.file
        images.set(key, img)
        await img.decode()
        if (img.naturalWidth !== sheet.width * sheet.columns) throw Error(sheet.file)
    })
    await Promise.all(requests)
    for (const [name, ids] of Object.entries(groups)) {
        add(el('nav'), 'h2', name)
        for (const id of ids) add(el('nav'), 'a', clips.get(id).name).href = '#' + id
    }
    el('play').onclick = () => play(!playing)
    el('prev').onclick = () => seek(index - 1)
    el('next').onclick = () => seek(index + 1)
    el('position').oninput = e => seek(Number(e.target.value))
    el('speed').onchange = advance
    el('zoom').onchange = e => el('stage').style.setProperty('--zoom', e.target.value + 'px')
    el('theme').onclick = () => {
        const dark = document.documentElement.classList.toggle('dark')
        el('theme').setAttribute('aria-pressed', String(dark))
        el('theme').lastElementChild.textContent = dark ? '浅色背景' : '深色背景'
    }
    window.addEventListener('keydown', e => {
        if (e.metaKey || e.altKey || e.ctrlKey || e.target.matches('select')) return
        if (e.key === 'ArrowRight') seek(index + 1)
        else if (e.key === 'ArrowLeft') seek(index - 1)
        else if (e.key === ' ') play(!playing)
        else return
        e.preventDefault()
    })
    window.addEventListener('hashchange', select)
    select()
}
start().catch(error => {
    el('title').textContent = '图集加载失败'
    el('error').hidden = false
    el('error').textContent = '请保留 previews 和 resources 的相对位置。' + String(error)
})
