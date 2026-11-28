import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Reads animated pictures (GIF, and also animated PNG or WebP) and writes a cropped,
/// square, looping GIF for the bubble.
public enum AnimatedImage {
    /// How many frames the picture has. 0 if it can't be read.
    public static func frameCount(of data: Data) -> Int {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return 0 }
        return CGImageSourceGetCount(source)
    }

    /// True for pictures with more than one frame.
    public static func isAnimated(_ data: Data) -> Bool {
        frameCount(of: data) > 1
    }

    /// Seconds each frame stays on screen. Very short delays (under 0.02 s) are treated
    /// as 0.1 s, the same as browsers do, so badly made GIFs don't race.
    public static func delays(of data: Data) -> [Double] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return [] }
        return (0..<CGImageSourceGetCount(source)).map { delay(of: source, at: $0) }
    }

    /// Crops every frame to `unitRect` and scales it to `side` × `side` pixels, keeping
    /// each frame's timing, and returns a GIF that loops forever.
    ///
    /// `unitRect` is in fractions of the frame (0...1) with the origin at the top left,
    /// so it works whatever size the frames are. Returns nil if the picture can't be read.
    public static func croppedGIF(from data: Data, unitRect: CGRect, side: Int = 240, maxFrames: Int = 1000) -> Data? {
        guard side > 0,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0
        else { return nil }

        let unit = unitRect.standardized.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !unit.isNull, unit.width > 0, unit.height > 0 else { return nil }

        var frames: [CGImage] = []
        var delays: [Double] = []
        for i in 0..<min(CGImageSourceGetCount(source), maxFrames) {
            guard let frame = CGImageSourceCreateImageAtIndex(source, i, nil) else { continue }
            let w = CGFloat(frame.width), h = CGFloat(frame.height)
            let pixels = CGRect(x: unit.minX * w, y: unit.minY * h, width: unit.width * w, height: unit.height * h).integral
            guard let cropped = frame.cropping(to: pixels), let scaled = scale(cropped, to: side) else { continue }
            frames.append(scaled)
            delays.append(delay(of: source, at: i))
        }
        return encodeGIF(frames: frames, delays: delays)
    }

    /// Writes frames as a GIF that loops forever. Returns nil for no frames.
    public static func encodeGIF(frames: [CGImage], delays: [Double]) -> Data? {
        guard !frames.isEmpty else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.gif.identifier as CFString, frames.count, nil)
        else { return nil }
        let loopForever = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
        CGImageDestinationSetProperties(dest, loopForever as CFDictionary)
        for (i, frame) in frames.enumerated() {
            let d = i < delays.count ? delays[i] : 0.1
            let props = [kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: d,
                kCGImagePropertyGIFUnclampedDelayTime: d,
            ]]
            CGImageDestinationAddImage(dest, frame, props as CFDictionary)
        }
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    // MARK: Helpers

    private static func scale(_ image: CGImage, to side: Int) -> CGImage? {
        guard let ctx = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return ctx.makeImage()
    }

    private static func delay(of source: CGImageSource, at index: Int) -> Double {
        let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        // (container, unclamped delay key, delay key) for each format ImageIO animates.
        let formats: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
        ]
        for (container, unclamped, clamped) in formats {
            guard let dict = props[container] as? [CFString: Any] else { continue }
            let value = (dict[unclamped] as? Double) ?? (dict[clamped] as? Double)
            if let value { return value < 0.02 ? 0.1 : value }
        }
        return 0.1
    }
}
