// The two typing poses share a face. The report poses shift by up to two pixels.
const centers = [
    [[55.5, 111], [99.5, 121.5]],
    [[55.5, 111], [99.5, 121.5]],
    [[56, 111.5], [100, 122]],
    [[57, 112], [101, 122.5]]
]

// Source green levels follow the existing iris shading. Target colours come
// from the main character's right iris in office/typing/01.png (x = 104..106).
const palette = [
    [114, [115, 94, 156]],
    [158, [136, 110, 173]],
    [195, [199, 170, 227]],
    [204, [210, 187, 232]]
]
const unit = value => Math.min(1, Math.max(0, value))

function matchEyes(frame, pose) {
    for (const [cx, cy] of centers[pose]) {
        for (let y = Math.ceil(cy - 10); y <= cy + 10; y++) {
            for (let x = Math.ceil(cx - 10); x <= cx + 10; x++) {
                const p = (y * 192 + x) * 4
                const g = frame[p + 1], b = frame[p + 2]
                // Feather the inside edge and protect ink, white glints and the blue tear.
                const weight = unit(10 - Math.hypot(x - cx, y - cy)) *
                    unit((g - 80) / 28) * unit((b - g - 12) / 20)
                if (!weight || frame[p] < g) continue
                let i = 0
                while (i < palette.length - 2 && g > palette[i + 1][0]) i++
                const [low, a] = palette[i], [high, z] = palette[i + 1]
                const t = unit((g - low) / (high - low))
                for (let c = 0; c < 3; c++) {
                    const target = a[c] + (z[c] - a[c]) * t
                    frame[p + c] = Math.round(frame[p + c] * (1 - weight) + target * weight)
                }
            }
        }
    }
    return frame
}
module.exports = { matchEyes }
