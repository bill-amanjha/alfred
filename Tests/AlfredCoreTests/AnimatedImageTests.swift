import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import AlfredCore

@Suite("Animated bubble images")
struct AnimatedImageTests {
    /// A width × height frame: left half `left`, right half `right` (RGB 0...255).
    private func frame(width: Int = 100, height: Int = 50, left: (CGFloat, CGFloat, CGFloat), right: (CGFloat, CGFloat, CGFloat)) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: left.0 / 255, green: left.1 / 255, blue: left.2 / 255, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        ctx.setFillColor(red: right.0 / 255, green: right.1 / 255, blue: right.2 / 255, alpha: 1)
        ctx.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return ctx.makeImage()!
    }

    /// RGB of the centre pixel of frame `index`.
    private func centrePixel(_ gif: Data, frame index: Int) throws -> (Int, Int, Int) {
        let source = try #require(CGImageSourceCreateWithData(gif as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, index, nil))
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = try #require(CGContext(
            data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let w = CGFloat(image.width), h = CGFloat(image.height)
        ctx.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        return (Int(px[0]), Int(px[1]), Int(px[2]))
    }

    private let red: (CGFloat, CGFloat, CGFloat) = (255, 0, 0)
    private let blue: (CGFloat, CGFloat, CGFloat) = (0, 0, 255)
    private let green: (CGFloat, CGFloat, CGFloat) = (0, 255, 0)

    @Test func cropsEveryFrameToASquareAndKeepsTiming() throws {
        // Frame 1: red | blue. Frame 2: green | blue. 0.2 s and 0.5 s.
        let source = try #require(AnimatedImage.encodeGIF(
            frames: [frame(left: red, right: blue), frame(left: green, right: blue)], delays: [0.2, 0.5]))
        #expect(AnimatedImage.isAnimated(source))

        // Left half of a 100 × 50 picture is a 50 × 50 square.
        let gif = try #require(AnimatedImage.croppedGIF(
            from: source, unitRect: CGRect(x: 0, y: 0, width: 0.5, height: 1), side: 20))

        let out = try #require(CGImageSourceCreateWithData(gif as CFData, nil))
        #expect(CGImageSourceGetType(out) as String? == UTType.gif.identifier)
        #expect(CGImageSourceGetCount(out) == 2)
        let first = try #require(CGImageSourceCreateImageAtIndex(out, 0, nil))
        #expect(first.width == 20 && first.height == 20)

        let delays = AnimatedImage.delays(of: gif)
        #expect(delays.count == 2)
        #expect(abs(delays[0] - 0.2) < 0.011 && abs(delays[1] - 0.5) < 0.011)

        // Only the left half is kept: red, then green. No blue.
        let a = try centrePixel(gif, frame: 0), b = try centrePixel(gif, frame: 1)
        #expect(a.0 > 200 && a.2 < 60)
        #expect(b.1 > 200 && b.2 < 60)
    }

    @Test func rightHalfCrop() throws {
        let source = try #require(AnimatedImage.encodeGIF(
            frames: [frame(left: red, right: blue), frame(left: green, right: blue)], delays: [0.1, 0.1]))
        let gif = try #require(AnimatedImage.croppedGIF(
            from: source, unitRect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), side: 20))
        let p = try centrePixel(gif, frame: 1)
        #expect(p.2 > 200 && p.1 < 60)
    }

    @Test func tooShortDelaysPlayAtATenth() throws {
        let source = try #require(AnimatedImage.encodeGIF(
            frames: [frame(left: red, right: blue), frame(left: green, right: blue)], delays: [0, 0.01]))
        #expect(AnimatedImage.delays(of: source) == [0.1, 0.1])
    }

    @Test func stillsAndJunk() throws {
        let still = try #require(AnimatedImage.encodeGIF(frames: [frame(left: red, right: blue)], delays: [0.1]))
        #expect(!AnimatedImage.isAnimated(still))
        #expect(!AnimatedImage.isAnimated(Data("not an image".utf8)))
        #expect(AnimatedImage.croppedGIF(from: Data("nope".utf8), unitRect: CGRect(x: 0, y: 0, width: 1, height: 1)) == nil)
        #expect(AnimatedImage.croppedGIF(from: still, unitRect: .zero) == nil)
    }

    @Test func cropOutsideThePictureIsClamped() throws {
        let source = try #require(AnimatedImage.encodeGIF(
            frames: [frame(left: red, right: blue), frame(left: green, right: blue)], delays: [0.1, 0.1]))
        let gif = try #require(AnimatedImage.croppedGIF(
            from: source, unitRect: CGRect(x: 0.5, y: -0.2, width: 0.9, height: 1.5), side: 16))
        #expect(AnimatedImage.frameCount(of: gif) == 2)
    }
}
