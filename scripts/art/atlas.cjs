// Copy RGBA pixels without compositing so even translucent edge pixels survive a round trip.
const assert = require('node:assert/strict')
const fs = require('node:fs/promises')
const path = require('node:path')
const sharp = require('sharp')
const root = path.resolve(__dirname, '../..')
const assets = path.join(root, 'assets')
const animations = path.join(root, 'resources/animations')

const numbered = (dir, n) => Array.from({ length: n }, (_, i) =>
    dir + '/' + String(i + 1).padStart(2, '0') + '.png')

async function pixels(file, width, height) {
    const { data, info } = await sharp(file).raw().toBuffer({ resolveWithObject: true })
    assert.deepEqual([info.width, info.height, info.channels], [width, height, 4], file)
    return data
}

async function grid(tiles, columns, scale = 1) {
    assert.equal(tiles.length % columns, 0)
    const w = 192 * scale, h = 208 * scale, width = columns * w, height = tiles.length / columns * h
    const data = Buffer.alloc(width * height * 4)
    for (const [i, file] of tiles.entries()) {
        const tile = Buffer.isBuffer(file) ? file : await pixels(path.join(assets, file), w, h)
        assert.equal(tile.length, w * h * 4)
        const start = Math.floor(i / columns) * width * h + (i % columns) * w
        for (let y = 0; y < h; y++) tile.copy(data, (start + y * width) * 4, y * w * 4, (y + 1) * w * 4)
    }
    return { data, width, height, channels: 4 }
}

async function save(file, { data, width, height, channels }) {
    try {
        if ((await pixels(file, width, height)).equals(data)) return
    } catch (error) {
        if (error.code !== 'ERR_ASSERTION' && !error.message.includes('Input file is missing')) throw error
    }
    if (process.argv.includes('--check')) throw new Error('Atlas differs from source frames: ' + file)
    const bytes = await sharp(data, { raw: { width, height, channels } }).png().toBuffer()
    assert((await pixels(bytes, width, height)).equals(data))
    const temp = file + '.' + process.pid + '.tmp'
    await fs.writeFile(temp, bytes)
    await fs.rename(temp, file)
}
module.exports = { root, assets, animations, grid, numbered, pixels, save }
