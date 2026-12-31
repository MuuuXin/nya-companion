const path = require('node:path')
const sharp = require('sharp')
const { animations, assets, grid, numbered, pixels, save } = require('./atlas.cjs')

const { angles, tilt } = require('./work-tilt.cjs')
const { matchEyes } = require('./helper-eyes.cjs')
const { trot } = require('./helper-trot.cjs')
const hands = ['down', 'near', 'far', 'press']

async function pack() {
    const neutral = await Promise.all(hands.map(hand =>
        pixels(path.join(assets, 'petting/working/center', hand + '.png'), 384, 416)))
    const work = angles.flatMap(angle => neutral.map(frame => tilt(frame, angle)))
    // A puzzled look keeps the eyes open. Reuse the same pivot as the smiling pat.
    const looking = await sharp(path.join(assets, 'office/typing/01.png')).resize(384, 416).raw().toBuffer()
    const puzzled = angles.slice(1).map(angle => tilt(looking, angle))
    const poses = [...numbered('petting/standing/frames', 6), ...numbered('office/dozing', 6)]
    await save(path.join(animations, 'work-pats.png'), await grid([...work, ...puzzled], 4, 2))
    await save(path.join(animations, 'poses.png'), await grid(poses, 6))
    await save(path.join(animations, 'coffee.png'), await grid(numbered('office/coffee', 12), 6))
    await save(path.join(animations, 'quota-looks.png'), await grid(['office/quota/up.png', 'office/quota/down.png'], 2))
    const helpers = await Promise.all(numbered('helpers', 4).map(file =>
        pixels(path.join(assets, file), 192, 208)))
    // Tint at final resolution so the walk resampler cannot spread colour beyond the eyes.
    const walks = []
    for (const i of [0, 2, 3]) {
        const steps = await trot(helpers[i], i)
        walks.push(...steps.map(frame => matchEyes(frame, i)))
    }
    await save(path.join(animations, 'helpers.png'), await grid(helpers.map(matchEyes), 2))
    await save(path.join(animations, 'helper-trot.png'), await grid(walks, 4))
    console.log('20 work pats, 4 puzzled looks, 6 standing pats, 6 dozing poses, 12 steam frames, 2 quota looks, 4 helper poses, 12 trotting frames')
}
pack().catch(error => { console.error(error); process.exitCode = 1 })
