import CoreGraphics
import Foundation
import ImageIO

struct AnimationSpec: Decodable {
    let frameMilliseconds: [Int]
    let loop: Bool
}

struct AnimationTiming {
    let duration: Double
    let endings: [Double]
    let loop: Bool

    init(_ spec: AnimationSpec) {
        var end = 0.0
        endings = spec.frameMilliseconds.map { milliseconds in
            end += Double(milliseconds) / 1_000
            return end
        }
        duration = end
        loop = spec.loop
    }

    func frame(at elapsed: Double) -> Int? {
        let time = max(0, elapsed)
        guard loop || time < duration else { return nil }
        let position = loop ? time.truncatingRemainder(dividingBy: duration) : time
        return endings.firstIndex { position < $0 } ?? (endings.count - 1)
    }
}

struct PetAnimation {
    let frames: [CGImage]
    let timing: AnimationTiming
}

struct PetArt {
    static let width = 192
    static let height = 208
    private static let rows = [
        ("idle", 6), ("running-right", 8), ("running-left", 8), ("waving", 4), ("jumping", 5),
        ("failed", 8), ("waiting", 6), ("running", 6), ("review", 6),
    ]

    let animations: [String: PetAnimation]
    let lookFrames: [CGImage]

    subscript(_ activity: Activity) -> PetAnimation {
        // Loading builds every supported row before making a PetArt available.
        animations[activity.rawValue]!
    }

    static func readCells(_ url: URL, rows: Int, columns: Int, scale: Int) throws -> [CGImage] {
        let w = PetArt.width * scale, h = PetArt.height * scale
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(source, 0,
                    [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              sheet.width == columns * w, sheet.height == rows * h,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              [.first, .last, .premultipliedFirst, .premultipliedLast].contains(sheet.alphaInfo) else {
            throw ConfigurationError("无法读取内置动作图集 \(url.lastPathComponent)。")
        }
        return try (0..<(columns * rows)).map { i in
            guard let frame = sheet.cropping(to: CGRect(x: i % columns * w, y: i / columns * h,
                                                       width: w, height: h)) else {
                throw ConfigurationError("内置动作图集缺少第 \(i + 1) 帧。")
            }
            return frame
        }
    }

    static func load(atlas: URL, timing: URL, dragAtlas: URL? = nil) throws -> PetArt {
        let config = try JSONDecoder().decode([String: AnimationSpec].self, from: Data(contentsOf: timing))
        guard let source = CGImageSourceCreateWithURL(atlas as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              properties[kCGImagePropertyPixelWidth] as? Int == width * 8,
              let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int,
              [height * 9, height * 11].contains(pixelHeight) else {
            throw ConfigurationError("图集应为 1536 × 1872 或 1536 × 2288 像素。")
        }
        let options = [kCGImageSourceShouldCache: true, kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard CGImageSourceGetStatus(source) == .statusComplete,
              let original = CGImageSourceCreateImageAtIndex(source, 0, options),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              [.first, .last, .premultipliedFirst, .premultipliedLast].contains(original.alphaInfo),
              let decoded = CGContext(
                data: nil, width: original.width, height: original.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw ConfigurationError("无法完整解码透明图集。")
        }
        decoded.draw(original, in: CGRect(x: 0, y: 0, width: original.width, height: original.height))
        guard let image = decoded.makeImage() else {
            throw ConfigurationError("无法建立图集缓存。")
        }

        var animations: [String: PetAnimation] = [:]
        for (row, entry) in rows.enumerated() {
            let (name, count) = entry
            guard let spec = config[name], spec.frameMilliseconds.count == count,
                  spec.frameMilliseconds.allSatisfy({ (16...60_000).contains($0) }) else {
                throw ConfigurationError("动作 \(name) 需要 \(count) 个有效的帧时长。")
            }
            var frames = [CGImage]()
            for column in 0..<count {
                let rectangle = CGRect(x: column * width, y: row * height, width: width, height: height)
                guard let frame = image.cropping(to: rectangle) else {
                    throw ConfigurationError("无法读取 \(name) 的第 \(column + 1) 帧。")
                }
                frames.append(frame)
            }
            animations[name] = PetAnimation(frames: frames, timing: AnimationTiming(spec))
        }
        // Only the bundled pet supplies these larger drawings. Keep the selected timing.
        if let dragAtlas {
            let directions: [PetDrag.Direction] = [.right, .left]
            let run = try readCells(dragAtlas, rows: directions.count, columns: 8, scale: 2)
            for (row, direction) in directions.enumerated() {
                let name = direction.rawValue
                guard let original = animations[name] else { throw ConfigurationError("缺少跑动动画。") }
                let frames = Array(run[(row * 8)..<((row + 1) * 8)])
                animations[name] = PetAnimation(frames: frames, timing: original.timing)
            }
        }
        // The extended atlas ends with 16 poses in clockwise order, starting at 12 o'clock.
        var lookFrames: [CGImage] = []
        if pixelHeight == height * 11 {
            for row in 9...10 {
                for column in 0..<8 {
                    let rect = CGRect(x: column * width, y: row * height, width: width, height: height)
                    guard let frame = image.cropping(to: rect) else {
                        throw ConfigurationError("无法读取转头素材。")
                    }
                    lookFrames.append(frame)
                }
            }
        }
        return PetArt(animations: animations, lookFrames: lookFrames)
    }
}

struct PetArtSlot {
    private(set) var art: PetArt

    init(_ art: PetArt) { self.art = art }

    mutating func reload(atlas: URL, timing: URL, dragAtlas: URL? = nil) throws {
        art = try PetArt.load(atlas: atlas, timing: timing, dragAtlas: dragAtlas)
    }
}
