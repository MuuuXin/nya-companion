const fs = require('node:fs/promises')
const path = require('node:path')
const assert = require('node:assert/strict')
const sharp = require('sharp')
const { root } = require('../art/atlas.cjs')
const timeline = require(path.join(root, '.build/review/timeline.json'))
const output = path.join(root, 'previews')
const petting = path.join(output, 'petting')
const resources = process.argv[2] || path.join(root, 'resources')
const clips = Object.fromEntries(timeline.clips.map(c => [c.id, c]))
const cache = new Map()

async function cell(ref, width) {
    const key = ref + ':' + width
    if (cache.has(key)) return cache.get(key)
    const [id, index] = ref.split('/')
    const s = timeline.sheets[id]
    const data = await sharp(path.join(resources, s.file)).extract({
        left: (index % s.columns) * s.width, top: Math.floor(index / s.columns) * s.height,
        width: s.width, height: s.height
    }).resize(width).png().toBuffer()
    cache.set(key, data)
    return data
}
const canvas = (width, height, background) =>
    sharp({ create: { width, height, channels: 3, background } })

async function drawing(refs, width, background) {
    const layers = await Promise.all(refs.map(async ref => ({ input: await cell(ref, width) })))
    return canvas(width, width * 13 / 12, background).composite(layers).removeAlpha().png().toBuffer()
}

async function gif(id, name, w, column) {
    const { beats, labels } = clips[id]
    const width = w * (column == null ? labels.length : 1), height = w * 13 / 12
    const frames = []
    for (const beat of beats) {
        const cells = column == null ? beat.cells : [beat.cells[column]]
        const layers = await Promise.all(cells.map(async (refs, i) => ({
            input: await drawing(refs, w, i % 2 ? '#e6e4f3' : '#f6f4fc'), left: i * w, top: 0
        })))
        const frame = await canvas(width, height, '#f6f4fc').composite(layers).raw().toBuffer()
        assert.equal(frame.length, width * height * 4)
        frames.push(frame)
    }
    const dest = path.join(petting, name + '.gif')
    const raw = { width, height: height * frames.length, channels: 4, pageHeight: height }
    const delay = beats.map(b => b.ms)
    await sharp(Buffer.concat(frames), { raw }).gif({
        loop: 0, delay, keepDuplicateFrames: true, effort: 7, dither: 0.35
    }).toFile(dest)
    const meta = await sharp(dest, { animated: true }).metadata()
    assert.equal(meta.pages, frames.length)
    assert.deepEqual(meta.delay, delay)
    console.log(name, meta.pages, 'frames,', delay.reduce((t, d) => t + d), 'ms')
}

async function sheet(id, name, width) {
    const { beats, labels } = clips[id], height = width * 13 / 12
    const layers = []
    for (const [i, beat] of beats.entries()) {
        for (const [j, refs] of beat.cells.entries()) {
            const input = await drawing(refs, width, (i + j) % 2 ? '#f1eff8' : '#faf9fd')
            layers.push({ input, left: i * (width + 2), top: j * (height + 2) })
        }
    }
    await canvas((width + 2) * beats.length - 2, (height + 2) * labels.length - 2, '#fff')
        .composite(layers).png().toFile(path.join(petting, name + '-逐帧.png'))
}
async function mouths() {
    const tiles = []
    for (const [i, refs] of clips.hands.beats[0].cells.entries()) {
        const input = await drawing(refs, 384, '#f6f4fc')
        const image = await sharp(input).extract({ left: 75, top: 183, width: 230, height: 125 })
            .resize(322).png().toBuffer()
        tiles.push({ input: image, left: i * 326, top: 0 })
    }
    await canvas(tiles.length * 326 - 4, 175, '#fff').composite(tiles).png().toFile(path.join(petting, '办公摸头-微笑.png'))
}
async function render() {
    await fs.mkdir(petting, { recursive: true })
    await fs.writeFile(path.join(output, 'timeline.js'), 'const timeline = ' + JSON.stringify(timeline) + '\n')
    await mouths()
    await sheet('hands', '办公摸头', 240)
    await sheet('still', '休息摸头', 240)
    await gif('hands', '偏头与敲键', 240)
    await gif('work', '办公摸头', 288)
    await gif('rest', '休息摸头', 288)
    await gif('rest', '侧睡摸头', 336, 1)
    await gif('roll', '白天翻身', 336)
    await gif('standing', '站姿摸头', 336)
    await gif('swing', '晃脚摸头', 288)
    await gif('tap', '办公单击', 240)
}
render().catch(error => { console.error(error); process.exitCode = 1 })
