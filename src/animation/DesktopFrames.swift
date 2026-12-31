import CoreGraphics

/// Match the apparent detail of the standard 192 × 208 typing frame at 132 × 143 pt.
/// The source atlases stay at full resolution for the animation tools.
enum DesktopFrames {
    static let petSize = CGSize(width: 132, height: 143)
    static let helperSize = CGSize(width: 72, height: 78)

    static func sample(_ image: CGImage, at size: CGSize) -> CGImage {
        let density = CGFloat(PetArt.width) / petSize.width
        let width = Int((size.width * density).rounded())
        let height = Int((size.height * density).rounded())
        guard image.width > width, image.height > height,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}
