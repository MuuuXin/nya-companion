// Bake the five positions once. The player selects a head row and a typing
// column independently, with no resampling or extra layers at display time.
const width = 384
const angles = [0, -2.5, -5, 2.5, 5] // PetPose.Lean
const smooth = t => {
    t = Math.max(0, Math.min(1, t))
    return t * t * (3 - 2 * t)
}

// Cubic interpolation with premultiplied alpha keeps dark outlines clean.
function weights(t) {
    return [-0.5*t*(1-t)**2, 1-2.5*t*t+1.5*t**3, 0.5*t+2*t*t-1.5*t**3, -0.5*t*t*(1-t)]
}
function sample(src, dst, out, x, y) {
    const l = Math.floor(x), top = Math.floor(y)
    const wx = weights(x-l), wy = weights(y-top)
    let r = 0, g = 0, b = 0, a = 0
    for (let j = 0; j < 4; j++) {
        let k = 4 * ((top+j-1)*width + l-1)
        for (let i = 0; i < 4; i++, k+=4) {
            const w = wx[i] * wy[j] * src[k+3]
            a += w
            r += w * src[k]
            g += w * src[k+1]
            b += w * src[k+2]
        }
    }
    dst[out] = a > 0.5 ? r/a : 0
    dst[out+1] = a > 0.5 ? g/a : 0
    dst[out+2] = a > 0.5 ? b/a : 0
    dst[out+3] = a
}

function tilt(frame, degrees) {
    if (!degrees) return frame
    const result = Buffer.from(frame)
    const dst = new Uint8ClampedArray(result.buffer, result.byteOffset, result.length)
    // The skull and horns move together. Let the hair follow the head
    // further down the sides, pinning the collar, typing hands and laptop.
    for (let y = 24; y < 314; y++) {
        for (let x = 26; x < 355; x++) {
            const hair = smooth((Math.abs(x-184)-86)/24)
            const weight = smooth((284 + hair*30 - y) / (48 + hair*22))
            if (!weight) continue
            const angle = -degrees * Math.PI / 180 * weight
            const c = Math.cos(angle), s = Math.sin(angle)
            const u = 182 + (x-182)*c - (y-258)*s
            const v = 258 + (x-182)*s + (y-258)*c
            sample(frame, dst, 4*(y*width+x), u, v)
        }
    }
    return result
}

module.exports = { angles, tilt }
