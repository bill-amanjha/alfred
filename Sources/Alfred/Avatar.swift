import AlfredCore
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The bubble's picture: your own cropped image or GIF if you've set one, otherwise the bundled Alfred.
@MainActor
final class AvatarStore: ObservableObject {
    @Published private(set) var image: NSImage?
    /// True when `image` is a GIF with more than one frame, so the bubble plays it.
    @Published private(set) var isAnimated = false

    private static let folder: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Alfred")
    /// ~/Library/Application Support/Alfred/avatar.png (a still picture)
    private let stillURL = folder.appendingPathComponent("avatar.png")
    /// ~/Library/Application Support/Alfred/avatar.gif (an animated one). Only one of the two exists.
    private let gifURL = folder.appendingPathComponent("avatar.gif")

    init() {
        if let data = try? Data(contentsOf: gifURL), let gif = NSImage(data: data) {
            image = gif
            isAnimated = AnimatedImage.isAnimated(data)
        } else {
            image = NSImage(contentsOf: stillURL) ?? Assets.defaultAvatar
        }
    }

    var hasCustomImage: Bool {
        FileManager.default.fileExists(atPath: stillURL.path) || FileManager.default.fileExists(atPath: gifURL.path)
    }

    /// Saves a square crop as a 512 × 512 PNG and shows it straight away.
    func setCustom(_ cropped: CGImage) throws {
        let side = 512
        guard let ctx = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw CocoaError(.fileWriteUnknown) }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let scaled = ctx.makeImage(),
              let png = NSBitmapImageRep(cgImage: scaled).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try png.write(to: stillURL, options: .atomic)
        try? FileManager.default.removeItem(at: gifURL)
        image = NSImage(data: png)
        isAnimated = false
    }

    /// Saves an already cropped, square GIF and starts playing it.
    func setCustomGIF(_ gif: Data) throws {
        guard let picture = NSImage(data: gif) else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try gif.write(to: gifURL, options: .atomic)
        try? FileManager.default.removeItem(at: stillURL)
        image = picture
        isAnimated = AnimatedImage.isAnimated(gif)
    }

    func resetToDefault() {
        try? FileManager.default.removeItem(at: stillURL)
        try? FileManager.default.removeItem(at: gifURL)
        image = Assets.defaultAvatar
        isAnimated = false
    }
}

/// Plays an animated image (GIF) with AppKit, since SwiftUI's `Image` only shows the first frame.
/// Set `circular` to clip it to a circle.
struct AnimatedImageView: NSViewRepresentable {
    let image: NSImage
    var circular = false

    final class PlayerView: NSImageView {
        var circular = false
        override func layout() {
            super.layout()
            layer?.cornerRadius = circular ? min(bounds.width, bounds.height) / 2 : 0
        }
        // Clicks and drags go to whatever is around it (the bubble's drag view, the crop square).
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.imageScaling = .scaleAxesIndependently
        view.animates = true
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        return view
    }

    func updateNSView(_ view: PlayerView, context: Context) {
        if view.image !== image { view.image = image }
        view.circular = circular
        view.needsLayout = true
    }
}

// MARK: - Crop window

/// File picker followed by a window where you drag and resize a square to crop.
@MainActor
final class AvatarCropController {
    private let avatar: AvatarStore
    private var window: NSWindow?

    init(avatar: AvatarStore) {
        self.avatar = avatar
    }

    func chooseImage() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.title = "Choose a Picture for Alfred's Bubble"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let image = Self.loadOriented(url) else {
            let alert = NSAlert()
            alert.messageText = "Couldn't open that image"
            alert.informativeText = "Try a PNG, JPEG, HEIC, WebP or GIF file."
            alert.runModal()
            return
        }
        // Animated files (GIF, animated PNG or WebP) keep moving in the bubble.
        let data = try? Data(contentsOf: url, options: .mappedIfSafe)
        let animated = data.flatMap { AnimatedImage.isAnimated($0) ? $0 : nil }
        showCropper(for: image, animated: animated)
    }

    private func showCropper(for image: CGImage, animated: Data?) {
        window?.close()
        let view = CropView(
            image: image,
            animated: animated.flatMap { NSImage(data: $0) },
            onCancel: { [weak self] in self?.window?.close() },
            onChooseAnother: { [weak self] in
                self?.window?.close()
                self?.chooseImage()
            },
            onSave: { [weak self] cropped, unitRect in
                guard let self else { return }
                if let animated {
                    self.saveGIF(animated, unitRect: unitRect)
                    return
                }
                do {
                    try self.avatar.setCustom(cropped)
                    self.window?.close()
                } catch {
                    NSAlert(error: error).runModal()
                }
            }
        )
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        w.title = "Crop Bubble Image"
        w.isReleasedWhenClosed = false
        w.contentViewController = NSHostingController(rootView: view)
        w.center()
        window = w
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }

    /// Crops every frame off the main thread (big GIFs can take a moment), then saves it.
    private func saveGIF(_ data: Data, unitRect: CGRect) {
        Task { [weak self] in
            let gif = await Task.detached(priority: .userInitiated) {
                AnimatedImage.croppedGIF(from: data, unitRect: unitRect)
            }.value
            guard let self else { return }
            do {
                guard let gif else { throw CocoaError(.fileReadCorruptFile) }
                try self.avatar.setCustomGIF(gif)
                self.window?.close()
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    /// Loads an image with its EXIF rotation applied, capped at 4096 px on the long side.
    static func loadOriented(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// Shows the picture with a draggable, resizable 1:1 square. A circle inside the square
/// shows exactly what the bubble will show.
struct CropView: View {
    /// The (first) frame, used for the still crop and the preview.
    let image: CGImage
    /// Set for GIFs, so the canvas plays while you crop.
    var animated: NSImage? = nil
    var onCancel: () -> Void
    var onChooseAnother: () -> Void
    /// The cropped still, and the square as fractions (0...1) of the picture for cropping GIF frames.
    var onSave: (CGImage, CGRect) -> Void

    private static let canvas: CGFloat = 480
    private static let minSide: CGFloat = 40

    /// Crop square in canvas coordinates (top-left origin).
    @State private var crop: CGRect = .zero
    @State private var dragStart: CGRect?

    private enum Corner: CaseIterable { case topLeft, topRight, bottomLeft, bottomRight }

    /// Where the picture sits inside the canvas, scaled to fit.
    private var imageRect: CGRect {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let scale = min(Self.canvas / w, Self.canvas / h)
        let size = CGSize(width: w * scale, height: h * scale)
        return CGRect(
            x: (Self.canvas - size.width) / 2, y: (Self.canvas - size.height) / 2,
            width: size.width, height: size.height)
    }

    var body: some View {
        VStack(spacing: 14) {
            Text("Drag the square to move it. Drag a corner to resize.")
                .font(.callout)
                .foregroundStyle(.secondary)

            ZStack(alignment: .topLeading) {
                Color.black
                Group {
                    if let animated {
                        AnimatedImageView(image: animated)
                    } else {
                        Image(decorative: image, scale: 1).resizable()
                    }
                }
                .frame(width: imageRect.width, height: imageRect.height)
                .offset(x: imageRect.minX, y: imageRect.minY)

                // Dim everything outside the square.
                Path { p in
                    p.addRect(CGRect(x: 0, y: 0, width: Self.canvas, height: Self.canvas))
                    p.addRect(crop)
                }
                .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)

                // The square: drag anywhere inside to move.
                Rectangle()
                    .strokeBorder(.white, lineWidth: 1.5)
                    .overlay(Circle().strokeBorder(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    .contentShape(Rectangle())
                    .frame(width: crop.width, height: crop.height)
                    .offset(x: crop.minX, y: crop.minY)
                    .gesture(moveGesture)

                ForEach(Corner.allCases, id: \.self) { corner in
                    let p = point(of: corner, in: crop)
                    ZStack {
                        Color.clear // bigger grab area than the dot
                        Circle()
                            .fill(.white)
                            .overlay(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 1))
                            .frame(width: 14, height: 14)
                    }
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
                    .offset(x: p.x - 13, y: p.y - 13)
                    .gesture(resizeGesture(corner))
                }
            }
            .frame(width: Self.canvas, height: Self.canvas)
            .clipped()

            HStack(spacing: 16) {
                Text("Preview").font(.callout).foregroundStyle(.secondary)
                if let preview = croppedImage() {
                    Image(decorative: preview, scale: 1)
                        .resizable()
                        .frame(width: 57, height: 57)
                        .clipShape(Circle())
                        .padding(4.5)
                        .background(Circle().fill(.white))
                        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 3)
                }
                Spacer()
                Button("Choose Another…", action: onChooseAnother)
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Use Image") {
                    if let cropped = croppedImage() { onSave(cropped, unitCrop) }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: Self.canvas + 40)
        .onAppear(perform: resetCrop)
    }

    // MARK: Gestures

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = dragStart ?? crop
                dragStart = start
                var moved = start.offsetBy(dx: value.translation.width, dy: value.translation.height)
                let bounds = imageRect
                moved.origin.x = min(max(moved.minX, bounds.minX), bounds.maxX - moved.width)
                moved.origin.y = min(max(moved.minY, bounds.minY), bounds.maxY - moved.height)
                crop = moved
            }
            .onEnded { _ in dragStart = nil }
    }

    /// Resizes from one corner while the opposite corner stays put, keeping it square
    /// and inside the picture.
    private func resizeGesture(_ corner: Corner) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = dragStart ?? crop
                dragStart = start
                let anchor = point(of: opposite(corner), in: start)
                let bounds = imageRect
                let goesRight = corner == .topRight || corner == .bottomRight
                let goesDown = corner == .bottomLeft || corner == .bottomRight
                let pointer = CGPoint(
                    x: point(of: corner, in: start).x + value.translation.width,
                    y: point(of: corner, in: start).y + value.translation.height)
                let maxW = goesRight ? bounds.maxX - anchor.x : anchor.x - bounds.minX
                let maxH = goesDown ? bounds.maxY - anchor.y : anchor.y - bounds.minY
                var side = max(abs(pointer.x - anchor.x), abs(pointer.y - anchor.y))
                side = min(max(side, Self.minSide), maxW, maxH)
                crop = CGRect(
                    x: goesRight ? anchor.x : anchor.x - side,
                    y: goesDown ? anchor.y : anchor.y - side,
                    width: side, height: side)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func point(of corner: Corner, in r: CGRect) -> CGPoint {
        switch corner {
        case .topLeft: CGPoint(x: r.minX, y: r.minY)
        case .topRight: CGPoint(x: r.maxX, y: r.minY)
        case .bottomLeft: CGPoint(x: r.minX, y: r.maxY)
        case .bottomRight: CGPoint(x: r.maxX, y: r.maxY)
        }
    }

    private func opposite(_ corner: Corner) -> Corner {
        switch corner {
        case .topLeft: .bottomRight
        case .topRight: .bottomLeft
        case .bottomLeft: .topRight
        case .bottomRight: .topLeft
        }
    }

    // MARK: Cropping

    /// Starts with the biggest centred square.
    private func resetCrop() {
        let r = imageRect
        let side = min(r.width, r.height)
        crop = CGRect(x: r.midX - side / 2, y: r.midY - side / 2, width: side, height: side)
    }

    /// The square as fractions of the picture (0...1, top-left origin).
    private var unitCrop: CGRect {
        let r = imageRect
        guard r.width > 0, r.height > 0 else { return .zero }
        return CGRect(
            x: (crop.minX - r.minX) / r.width, y: (crop.minY - r.minY) / r.height,
            width: crop.width / r.width, height: crop.height / r.height)
    }

    /// The square, mapped from the canvas back to the picture's pixels.
    private func croppedImage() -> CGImage? {
        let r = imageRect
        guard crop.width > 0, r.width > 0 else { return nil }
        let scale = CGFloat(image.width) / r.width
        let pixels = CGRect(
            x: (crop.minX - r.minX) * scale,
            y: (crop.minY - r.minY) * scale,
            width: crop.width * scale,
            height: crop.height * scale
        ).integral
        return image.cropping(to: pixels)
    }
}
