// Animate in the 576 x 624 drawing space. The portrait layer stays registered
// to the original eyes and knot. Only the four legs change between steps.
const sharp = require('sharp')

const ink = '#302339', white = '#faf8fc', shade = '#e4dcef'
// The 576-unit canvas appears at 72 points on the desktop.
const stroke = 12
const raw = { width: 192, height: 208, channels: 4 }
const svg = body => Buffer.from(
    '<svg xmlns="http://www.w3.org/2000/svg" width="576" height="624">' + body + '</svg>')

// Hold four poses per stride. Opposite legs share the same ground and swing phases.
function stride(phase) {
    const t = phase / 2
    const swing = t > 1
    const dx = 80 * (swing ? 1.5 - t : t - 0.5)
    const lift = swing ? 34 * Math.sin(Math.PI * (t - 1)) : 0
    return { dx, lift }
}

function leg(x, y, phase, far) {
    const { dx, lift } = stride(phase)
    const foot = y - (far ? 0.65 : 1) * lift
    const bend = dx * 0.55 - lift * 0.27
    const d = `M-26 0 Q${bend-27} 40 ${dx-22} ${foot-15}
        q5 16 22 16 q19 0 22 -16 Q${bend+27} 40 26 0`
    return `<path transform="translate(${x},${far ? 471 : 480})" d="${d}" fill="${far ? shade : white}"
        stroke="${ink}" stroke-width="${stroke}" stroke-linecap="round"/>`
}

// Keep the near hind leg and rump on one contour. The thigh moves less than
// the foot, and the belly rises toward the inner hip as the leg folds.
function torso(back, phase) {
    const { dx, lift } = stride(phase)
    const x = 427 + dx, y = 555 - lift
    const hipX = 401 + dx * 0.31 - lift * 0.22
    const hipY = 495 - lift * 0.36
    const shin = y - 24 - hipY
    const belly = `M114 413 Q87 521 277 521
        C335 521 ${hipX - 24} ${hipY + 22} ${hipX} ${hipY}`
    const outline = `${belly}
        C${hipX - 1} ${hipY + shin * 0.45} ${x - 27} ${hipY + shin * 0.55} ${x - 26} ${y - 24}
        C${x - 23} ${y + 8} ${x + 23} ${y + 8} ${x + 26} ${y - 24}
        C${x + 29} ${y - 66} ${back} ${y - 78} ${back} 417
        L460 345 L150 350 Z`
    const crease = `M${hipX - stroke / 2} ${hipY}
        q1 -14 18 -24 q-7 11 -6 25 Z`
    return `<path fill="${white}" d="${outline}"/>
        <path fill="${shade}" d="M135 474 Q277 535 ${hipX + 4} ${hipY - 13}
            Q${hipX - 34} 516 277 517 Q177 517 135 474"/>
        <path fill="none" stroke="${ink}" stroke-width="${stroke}" stroke-linejoin="round" d="${outline}"/>
        <path fill="${ink}" d="${crease}"/>`
}

async function trot(top, pose) {
    const carrying = pose !== 0
    // Cut below the fringe and around the bottom of the report, above the keyboard.
    const chin = carrying ? 'L267 460 L259 511 L146 510 L152 453' : 'L285 442 L232 453 L214 462 L157 468'
    const mask = svg(`<path fill="white" d="M0 0H576V420H460L401 451L364 470L337 476L296 476L299 451
        ${chin} L135 446L135 475L113 475L97 467H0Z"/>`)
    const head = await sharp(top, { raw }).resize(576, 624)
        .composite([{ input: mask, blend: 'dest-in' }]).png().toBuffer()
    // The rump on the red-cross drawing extends eight units further right.
    const back = pose === 3 ? 523 : 515
    const frames = []
    for (let i = 0; i < 4; i++) {
        const opposite = (i + 2) % 4
        const lower = svg(leg(143, 83, i, true) + leg(329, 85, opposite, true) +
                          torso(back, i) + leg(237, 82, opposite, false))
        const frame = await sharp(lower).composite([{ input: head }]).png().toBuffer()
        frames.push(await sharp(frame).resize(192, 208).raw().toBuffer())
    }
    return frames
}
module.exports = { trot }
