const path = require('node:path')
const assert = require('node:assert/strict')
const sharp = require('sharp')
const { root, assets, grid, pixels, save } = require('./atlas.cjs')

const dest = path.join(root, 'resources/sofa')
const columns = ['left-2', 'left-1', 'center', 'right-1', 'right-2']
const rows = [3, 8, 12, 13, 4, 14, 15, 5] // Beanbag.Frame.patRows
const width = 192, height = 208

async function pack() {
    const names = ['sitting', 'stretch', 'falling', 'resting', 'left-up', 'right-up', 'leaning', 'on-side',
        'asleep', 'rub-eyes', 'ribbon', 'laptop', 'left-low', 'left-mid', 'right-low', 'right-mid']
    const leap = ['office/typing/04.png', ...['closing', 'closed', 'desk', 'takeoff', 'high']
        .map(name => 'sofa/leap/' + name + '.png')]
    await save(path.join(dest, 'leap.png'), await grid(leap, 3))
    const base = await grid(names.map(name => 'sofa/frames/' + name + '.png'), 4)
    await save(path.join(dest, 'sofa.png'), base)
    const atlas = sharp(path.join(dest, 'sofa.png'))
    const tiles = []
    for (const [row, pose] of rows.entries()) {
        const side = pose === 8
        const still = await atlas.clone().extract({
            left: pose % 4 * width, top: Math.floor(pose / 4) * height, width, height
        }).ensureAlpha().raw().toBuffer()
        for (const name of columns) {
            const file = path.join(assets, 'petting', side ? 'sleeping' : 'reclining', 'frames', name + '.png')
            const data = await pixels(file, width, height)
            // Keep the leg swing running independently below the hem.
            const start = (side ? 155 : 140) * width * 4
            if (row < 2) assert(still.subarray(start).equals(data.subarray(start)), file)
            else still.copy(data, start, start)
            tiles.push(data)
        }
    }
    await save(path.join(dest, 'sofa-pats.png'), await grid(tiles, columns.length))
    console.log(tiles.length + ' sofa pat frames, 6 leap frames')
}
pack().catch(error => { console.error(error); process.exitCode = 1 })
