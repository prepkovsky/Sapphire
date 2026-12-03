import CoreGraphics

/// The colour a picture reads as, for tinting widgets after the wallpaper or a song's cover.
public enum DominantColor {
    /// The picture is drawn this many pixels across and down: plenty to tell its colours apart, and quick.
    static let side = 24
    private static let hueBuckets = 12

    /// The colour most of the picture shares, preferring vivid colours to greys: a grey picture with some colour
    /// gives that colour, unless the colour is only a sliver of it.
    public static func of(_ image: CGImage) -> RGBAColor? {
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? of(rgba: pixels) : nil
    }

    /// From sRGB pixels of four bytes each: red, green, blue and alpha, premultiplied. Pixels are sorted into hues,
    /// plus one group for greys, and the group that scores highest gives its average colour. A vivid pixel scores
    /// up to 1 and a grey one 0.25, so colour wins once it covers about a fifth of the picture.
    public static func of(rgba pixels: [UInt8]) -> RGBAColor? {
        struct Group {
            var red = 0.0, green = 0.0, blue = 0.0, count = 0.0, score = 0.0
        }
        var groups = [Group](repeating: Group(), count: hueBuckets + 1)
        let greys = hueBuckets
        for start in stride(from: 0, to: pixels.count - 3, by: 4) {
            let alpha = Double(pixels[start + 3]) / 255
            guard alpha > 0.5 else { continue }
            let color = RGBAColor(red: Double(pixels[start]) / 255 / alpha, green: Double(pixels[start + 1]) / 255 / alpha,
                                  blue: Double(pixels[start + 2]) / 255 / alpha)
            let hsb = color.hsb
            let isGrey = hsb.saturation < 0.2 || hsb.brightness < 0.15
            let index = isGrey ? greys : min(Int(hsb.hue * Double(hueBuckets)), hueBuckets - 1)
            groups[index].red += color.red
            groups[index].green += color.green
            groups[index].blue += color.blue
            groups[index].count += 1
            groups[index].score += isGrey ? 0.25 : hsb.saturation * (0.5 + hsb.brightness / 2)
        }
        // A hue split between two neighbouring groups still counts as one colour.
        func smoothed(_ index: Int) -> Double {
            guard index != greys else { return groups[index].score }
            let before = groups[(index + hueBuckets - 1) % hueBuckets].score
            let after = groups[(index + 1) % hueBuckets].score
            return groups[index].score + (before + after) / 2
        }
        guard let best = groups.indices.filter({ groups[$0].count > 0 }).max(by: { smoothed($0) < smoothed($1) }) else { return nil }
        let group = groups[best]
        return RGBAColor(red: group.red / group.count, green: group.green / group.count, blue: group.blue / group.count)
    }
}

extension RGBAColor {
    /// The colour as a tint that white text reads well over: no brighter than a mid tone, nor so dark it's black,
    /// and a little richer. Greys stay grey.
    public var asTint: RGBAColor {
        var hsb = self.hsb
        hsb.brightness = min(max(hsb.brightness, 0.22), 0.55)
        if hsb.saturation > 0.08 { hsb.saturation = min(max(hsb.saturation, 0.3) * 1.15, 1) }
        return RGBAColor(hue: hsb.hue, saturation: hsb.saturation, brightness: hsb.brightness, opacity: opacity)
    }

    /// Hue, saturation and brightness, each from 0 to 1.
    public var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let maximum = max(red, green, blue), minimum = min(red, green, blue)
        let delta = maximum - minimum
        guard delta > 0 else { return (0, 0, maximum) }
        var hue: Double
        if maximum == red {
            hue = (green - blue) / delta
        } else if maximum == green {
            hue = 2 + (blue - red) / delta
        } else {
            hue = 4 + (red - green) / delta
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, delta / maximum, maximum)
    }

    public init(hue: Double, saturation: Double, brightness: Double, opacity: Double = 1) {
        let hue = (hue - hue.rounded(.down)) * 6
        let chroma = brightness * saturation
        let x = chroma * (1 - abs(hue.truncatingRemainder(dividingBy: 2) - 1))
        let (red, green, blue): (Double, Double, Double) = switch Int(hue) {
        case 0: (chroma, x, 0)
        case 1: (x, chroma, 0)
        case 2: (0, chroma, x)
        case 3: (0, x, chroma)
        case 4: (x, 0, chroma)
        default: (chroma, 0, x)
        }
        let lift = brightness - chroma
        self.init(red: red + lift, green: green + lift, blue: blue + lift, opacity: opacity)
    }
}
