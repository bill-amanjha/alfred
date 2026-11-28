import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The bubble's picture: your own cropped image if you've set one, otherwise the bundled Alfred.
@MainActor
final class AvatarStore: ObservableObject {
    @Published private(set) var image: NSImage?

    /// ~/Library/Application Support/Alfred/avatar.png
    private let customURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Alfred/avatar.png")
    }()

    init() {
        image = NSImage(contentsOf: customURL) ?? Assets.defaultAvatar
    }

    var hasCustomImage: Bool { FileManager.default.fileExists(atPath: customURL.path) }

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
        try FileManager.default.createDirectory(
            at: customURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: customURL, options: .atomic)
        image = NSImage(data: png)
    }

    func resetToDefault() {
        try? FileManager.default.removeItem(at: customURL)
        image = Assets.defaultAvatar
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
            alert.informativeText = "Try a PNG, JPEG, HEIC or WebP file."
            alert.runModal()
            return
        }
        showCropper(for: image)
    }

    private func showCropper(for image: CGImage) {
        window?.close()
        let view = CropView(
            image: image,
            onCancel: { [weak self] in self?.window?.close() },
            onChooseAnother: { [weak self] in
                self?.window?.close()
                self?.chooseImage()
            },
            onSave: { [weak self] cropped in
                guard let self else { return }
                do {
                    try self.avatar.setCustom(cropped)
                    self.window?.close()
                } catch {
                    let alert = NSAlert(error: error)
                    alert.runModal()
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
    let image: CGImage
    var onCancel: () -> Void
    var onChooseAnother: () -> Void
    var onSave: (CGImage) -> Void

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
                Image(decorative: image, scale: 1)
                    .resizable()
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
                    if let cropped = croppedImage() { onSave(cropped) }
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
