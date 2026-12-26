const path = require('node:path')
const { animations, assets, grid, numbered, pixels, save } = require('./atlas.cjs')

const { angles, tilt } = require('./work-tilt.cjs')
const hands = ['down', 'near', 'far', 'press']

async function pack() {
    const neutral = await Promise.all(hands.map(hand =>
        pixels(path.join(assets, 'petting/working/center', hand + '.png'), 384, 416)))
    const work = angles.flatMap(angle => neutral.map(frame => tilt(frame, angle)))
    const poses = [...numbered('petting/standing/frames', 6), ...numbered('office/dozing', 6)]
    await save(path.join(animations, 'work-pats.png'), await grid(work, 4, 2))
    await save(path.join(animations, 'poses.png'), await grid(poses, 6))
    await save(path.join(animations, 'coffee.png'), await grid(numbered('office/coffee', 12), 6))
    console.log('20 work drawings, 6 standing pats, 6 dozing poses, 12 steam frames')
}
pack().catch(error => { console.error(error); process.exitCode = 1 })
