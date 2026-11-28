import CoreGraphics

/// Screen maths for the bubble and overlay, in AppKit coordinates (y grows upwards).
public enum PanelGeometry {
    /// Moves `frame` the least amount needed to sit fully inside `bounds`.
    public static func clamp(_ frame: CGRect, to bounds: CGRect) -> CGRect {
        var f = frame
        f.origin.x = min(max(f.minX, bounds.minX), bounds.maxX - f.width)
        f.origin.y = min(max(f.minY, bounds.minY), bounds.maxY - f.height)
        return f
    }

    /// Where the overlay goes next to the bubble, as in the Figma: to its right with a
    /// small gap, bottoms aligned. Flips to the left side if there's no room on the right,
    /// and to top-aligned if it would run off the top of the screen.
    public static func overlayFrame(bubble: CGRect, size: CGSize, gap: CGFloat, visible: CGRect) -> CGRect {
        var x = bubble.maxX + gap
        if x + size.width > visible.maxX {
            x = bubble.minX - gap - size.width
        }
        var y = bubble.minY
        if y + size.height > visible.maxY {
            y = bubble.maxY - size.height
        }
        return clamp(CGRect(origin: CGPoint(x: x, y: y), size: size), to: visible)
    }

    /// Same, but lines up a point `anchorFromTop` down the overlay with the bubble's centre
    /// (in the Figma, the bubble sits level with the gap between the task and quote cards).
    /// Falls back to keeping it on screen if that would overflow.
    public static func overlayFrame(
        bubble: CGRect, size: CGSize, anchorFromTop: CGFloat, gap: CGFloat, visible: CGRect
    ) -> CGRect {
        var x = bubble.maxX + gap
        if x + size.width > visible.maxX {
            x = bubble.minX - gap - size.width
        }
        let y = bubble.midY + anchorFromTop - size.height
        return clamp(CGRect(origin: CGPoint(x: x, y: y), size: size), to: visible)
    }

    /// True once the pointer has moved far enough for a press to count as a drag.
    public static func isDrag(from start: CGPoint, to current: CGPoint, threshold: CGFloat = 4) -> Bool {
        hypot(current.x - start.x, current.y - start.y) > threshold
    }
}
