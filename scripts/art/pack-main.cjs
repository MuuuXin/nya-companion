const path = require('node:path')
const sharp = require('sharp')
const { animations, grid, numbered, save } = require('./atlas.cjs')
const timing = require(path.join(animations, 'animations.json'))

// Match the first nine rows of PetArt, then the 16 clockwise gaze directions.
function row(name) {
    const dir = name === 'running' ? 'office/typing' : 'actions/' + name
    const cells = numbered(dir, timing[name].frameMilliseconds.length)
    while (cells.length < 8) cells.push(Buffer.alloc(192 * 208 * 4))
    return cells
}

async function pack() {
    const files = ['向右跑', '向左跑'].flatMap(dir => Array.from({ length: 8 },
        (_, i) => 'running/frames/' + dir + '-0' + (i + 1) + '.png'))
    const hd = await grid(files, 8, 2)
    const { width, height, channels } = hd
    const run = await sharp(hd.data, { raw: { width, height, channels } })
        .resize(1536, 416).raw().toBuffer()
    const standard = await grid([...row('idle'), ...Array(16).fill(Buffer.alloc(192 * 208 * 4)),
        ...['waving', 'jumping', 'failed', 'waiting', 'running', 'review'].flatMap(row),
        ...numbered('actions/gaze', 16)], 8)
    run.copy(standard.data, 1536 * 208 * 4)
    await save(path.join(animations, 'drag-run.png'), hd)
    await save(path.join(animations, 'spritesheet.png'), standard)
    console.log('9 actions, 16 gaze directions, 16 HD running frames')
}
pack().catch(error => { console.error(error); process.exitCode = 1 })
