import AppKit
import CoreImage

final class WindowTile: NSImageView {
    var onActivate: (() -> Void)?

    private static let unfocusedBlur: [CIFilter] = {
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return [] }
        filter.setValue(0.9, forKey: kCIInputRadiusKey)
        return [filter]
    }()

    private var selected = false
    private var emphasized = false
    private var blurred = false
    private lazy var selectionBorder = makeSelectionBorder(width: 6)
    private lazy var selectionRim = makeSelectionBorder(width: 2)
    private lazy var selectionCutout = makeSelectionBorder(width: 2, inset: 2)
    private lazy var emphasizedBorder = makeSelectionBorder(width: 9)
    private lazy var emphasizedRim = makeSelectionBorder(width: 3)

    func update(selected: Bool, emphasized: Bool, blurred: Bool) {
        if self.blurred != blurred {
            self.blurred = blurred
            contentFilters = blurred ? Self.unfocusedBlur : []
        }
        guard self.selected != selected || self.emphasized != emphasized else { return }
        self.selected = selected
        self.emphasized = emphasized
        setAccessibilitySelected(selected)
        needsDisplay = true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc func clicked(_ recognizer: NSClickGestureRecognizer) {
        if recognizer.state == .ended {
            _ = accessibilityPerformPress()
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard window?.isVisible == true, let onActivate else { return false }
        onActivate()
        return true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard selected, let context = NSGraphicsContext.current?.cgContext else { return }
        let darkAppearance = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let darkGray = emphasized ? NSColor.black : NSColor(white: 0.17, alpha: 1)
        let lightGray = emphasized ? NSColor.white : NSColor(white: 0.82, alpha: 1)
        drawBorder(emphasized ? emphasizedBorder : selectionBorder, width: emphasized ? 9 : 6,
                   color: darkAppearance ? darkGray : lightGray, in: context)
        drawBorder(emphasized ? emphasizedRim : selectionRim, width: emphasized ? 3 : 2,
                   color: darkAppearance ? lightGray : darkGray, in: context)
    }

    func clipToCutout(in context: CGContext, rect: CGRect) {
        clipToBorder(selectionCutout, width: 2, inset: 2, in: context, rect: rect)
    }

    private func drawBorder(_ border: CGImage?, width: CGFloat, color: NSColor, in context: CGContext) {
        context.saveGState()
        clipToBorder(border, width: width, in: context, rect: bounds)
        color.setFill()
        context.fill(bounds)
        context.restoreGState()
    }

    private func clipToBorder(_ border: CGImage?, width: CGFloat, inset: CGFloat = 0,
                              in context: CGContext, rect: CGRect) {
        if let border {
            context.clip(to: rect, mask: border)
        } else {
            let distance = inset + width / 2
            let outline = CGPath(roundedRect: rect.insetBy(dx: distance, dy: distance),
                                 cornerWidth: 12 - distance, cornerHeight: 12 - distance, transform: nil)
            context.addPath(outline)
            context.setLineWidth(width)
            context.replacePathWithStrokedPath()
            context.clip()
        }
    }

    private func makeSelectionBorder(width: Int, inset: Int = 0) -> CGImage? {
        var proposedRect = bounds
        guard let artwork = image?.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil),
              !bounds.isEmpty else { return nil }

        // Trace just inside the artwork's alpha edge so transparent icon margins never become selection padding.
        let scale = 2
        let pixelWidth = Int(bounds.width) * scale
        let pixelHeight = Int(bounds.height) * scale
        let thickness = (width + inset) * scale
        let bytesPerPixel = 4
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let grayscale = CGColorSpaceCreateDeviceGray()
        guard let raster = CGContext(data: nil, width: pixelWidth + 2 * thickness,
                                     height: pixelHeight + 2 * thickness, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo),
              let pixels = raster.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let fit = min(CGFloat(pixelWidth) / CGFloat(artwork.width), CGFloat(pixelHeight) / CGFloat(artwork.height))
        let artworkWidth = CGFloat(artwork.width) * fit
        let artworkHeight = CGFloat(artwork.height) * fit
        raster.draw(artwork, in: CGRect(
            x: CGFloat(thickness) + (CGFloat(pixelWidth) - artworkWidth) / 2,
            y: CGFloat(thickness) + (CGFloat(pixelHeight) - artworkHeight) / 2,
            width: artworkWidth, height: artworkHeight
        ))

        let stride = raster.bytesPerRow
        let horizontalOffset = thickness * bytesPerPixel
        let verticalOffset = thickness * stride
        let innerHorizontalOffset = inset * scale * bytesPerPixel
        let innerVerticalOffset = inset * scale * stride
        let alphaChannel = bytesPerPixel - 1
        var mask = [UInt8](repeating: 0, count: pixelWidth * pixelHeight)
        for y in 0..<pixelHeight {
            let row = (y + thickness) * stride + horizontalOffset + alphaChannel
            for x in 0..<pixelWidth {
                let i = row + x * bytesPerPixel
                let neighbor = min(pixels[i - horizontalOffset], pixels[i + horizontalOffset],
                                   pixels[i - verticalOffset], pixels[i + verticalOffset])
                let innerNeighbor = min(pixels[i], pixels[i - innerHorizontalOffset], pixels[i + innerHorizontalOffset],
                                        pixels[i - innerVerticalOffset], pixels[i + innerVerticalOffset])
                if innerNeighbor > neighbor {
                    mask[y * pixelWidth + x] = edgeCoverage(innerNeighbor) - edgeCoverage(neighbor)
                }
            }
        }

        guard mask.contains(where: { $0 > 0 }),
              let provider = CGDataProvider(data: Data(mask) as CFData) else { return nil }
        return CGImage(width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: pixelWidth, space: grayscale,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private func edgeCoverage(_ alpha: UInt8) -> UInt8 {
        // Discard faint icon shadows while keeping a smooth transition at the artwork edge.
        UInt8(clamping: (Int(alpha) - 96) * 255 / 96)
    }
}
