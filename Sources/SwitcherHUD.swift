import AppKit

final class SwitcherHUD: NSPanel {
    private static let iconSize: CGFloat = 96
    private static let contentInset: CGFloat = 12
    private static let cornerRadius: CGFloat = 22
    private let hudContents = NSView()
    private let cutoutLayer = CALayer()
    private var surface: NSView?
    private var reducesTransparency = false
    private var emphasizesSelection = false
    private let scrollView = NSScrollView()
    private var scrollWidth: NSLayoutConstraint!
    private let stack = NSStackView()
    private let captionSurface = CaptionSurface()
    private let nameLabel = NSTextField(labelWithString: "")
    private var selection: WindowSelection?

    var hasSelection: Bool { selection != nil }
    var selectedWindow: SwitchableWindow? { selection?.selected.window }

    private var usesSelectionCutout: Bool {
        !reducesTransparency && !emphasizesSelection
    }

    var onCancel: (() -> Void)?
    var onConfirm: ((SwitchableWindow) -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 140),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        acceptsMouseMovedEvents = true

        contentView = NSView(frame: .zero)
        contentView?.wantsLayer = true
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        scrollView.documentView = stack
        scrollView.drawsBackground = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        hudContents.addSubview(scrollView)
        scrollWidth = scrollView.widthAnchor.constraint(equalToConstant: Self.iconSize)

        captionSurface.translatesAutoresizingMaskIntoConstraints = false
        hudContents.addSubview(captionSurface)
        nameLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        nameLabel.textColor = .labelColor
        nameLabel.alignment = .center
        nameLabel.lineBreakMode = .byTruncatingMiddle
        // Let long titles truncate without changing the panel's width or center.
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        hudContents.addSubview(nameLabel)

        NSLayoutConstraint.activate([
            scrollView.centerXAnchor.constraint(equalTo: hudContents.centerXAnchor),
            scrollView.topAnchor.constraint(equalTo: hudContents.topAnchor, constant: Self.contentInset),
            scrollView.heightAnchor.constraint(equalToConstant: Self.iconSize),
            scrollWidth,
            captionSurface.centerXAnchor.constraint(equalTo: hudContents.centerXAnchor),
            captionSurface.leadingAnchor.constraint(greaterThanOrEqualTo: hudContents.leadingAnchor,
                                                     constant: Self.contentInset),
            captionSurface.trailingAnchor.constraint(lessThanOrEqualTo: hudContents.trailingAnchor,
                                                      constant: -Self.contentInset),
            captionSurface.topAnchor.constraint(equalTo: nameLabel.topAnchor, constant: -3),
            captionSurface.bottomAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 3),
            nameLabel.leadingAnchor.constraint(equalTo: captionSurface.leadingAnchor, constant: 8),
            nameLabel.trailingAnchor.constraint(equalTo: captionSurface.trailingAnchor, constant: -8),
            nameLabel.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: 6),
            nameLabel.bottomAnchor.constraint(equalTo: hudContents.bottomAnchor, constant: -Self.contentInset),
        ])

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(displayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(cutoutGeometryChanged),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(cutoutGeometryChanged),
            name: NSWindow.didChangeBackingPropertiesNotification,
            object: self
        )
        displayOptionsChanged()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func displayOptionsChanged(_ notification: Notification? = nil) {
        let workspace = NSWorkspace.shared
        applyDisplayOptions(
            reduceTransparency: workspace.accessibilityDisplayShouldReduceTransparency,
            emphasizeSelection: workspace.accessibilityDisplayShouldIncreaseContrast
                || workspace.accessibilityDisplayShouldDifferentiateWithoutColor
        )
    }

    private func applyDisplayOptions(reduceTransparency: Bool, emphasizeSelection: Bool) {
        let replaceSurface = surface == nil || reducesTransparency != reduceTransparency
        reducesTransparency = reduceTransparency
        emphasizesSelection = emphasizeSelection
        // A window shadow would still darken the backdrop inside the cutout.
        hasShadow = !usesSelectionCutout
        captionSurface.solid = !usesSelectionCutout
        if replaceSurface {
            installSurface()
        }
        updateSelectionAppearance()
    }

    private func installSurface() {
        guard let root = contentView else { return }
        if #available(macOS 26.0, *), let glass = surface as? NSGlassEffectView {
            glass.contentView = nil
        }
        hudContents.removeFromSuperview()
        surface?.removeFromSuperview()

        let replacement: NSView
        if #available(macOS 26.0, *), !reducesTransparency {
            let glass = NSGlassEffectView(frame: root.bounds)
            glass.style = .clear
            glass.cornerRadius = Self.cornerRadius
            hudContents.translatesAutoresizingMaskIntoConstraints = true
            glass.contentView = hudContents
            replacement = glass
        } else {
            if reducesTransparency {
                let solid = OpaqueSwitcherSurface(frame: root.bounds)
                solid.cornerRadius = Self.cornerRadius
                replacement = solid
            } else {
                let material = NSVisualEffectView(frame: root.bounds)
                material.material = .hudWindow
                material.blendingMode = .behindWindow
                material.state = .active
                material.wantsLayer = true
                material.layer?.cornerRadius = Self.cornerRadius
                material.layer?.masksToBounds = true
                replacement = material
            }
            hudContents.translatesAutoresizingMaskIntoConstraints = false
            replacement.addSubview(hudContents)
            NSLayoutConstraint.activate([
                hudContents.leadingAnchor.constraint(equalTo: replacement.leadingAnchor),
                hudContents.trailingAnchor.constraint(equalTo: replacement.trailingAnchor),
                hudContents.topAnchor.constraint(equalTo: replacement.topAnchor),
                hudContents.bottomAnchor.constraint(equalTo: replacement.bottomAnchor),
            ])
        }
        replacement.autoresizingMask = [.width, .height]
        root.addSubview(replacement)
        surface = replacement
        root.layoutSubtreeIfNeeded()
        invalidateShadow()
    }

    func show(_ selection: WindowSelection, frontmostWindowBounds: CGRect?) {
        self.selection = selection
        rebuildTiles(for: selection.entries)
        fit(on: activeScreen(frontmostWindowBounds: frontmostWindowBounds))
        contentView?.layoutSubtreeIfNeeded()
        scrollView.contentView.scroll(to: .zero)
        updateSelectionAppearance()
        orderFrontRegardless()
    }

    func hide() {
        orderOut(nil)
        selection = nil
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        updateSelectionCutout()
    }

    func moveSelection(_ direction: WindowSelection.Direction) {
        selection?.move(direction)
        updateSelectionAppearance()
    }

    private func rebuildTiles(for entries: [WindowSelection.Entry]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        for entry in entries {
            let tile = WindowTile(frame: .zero)
            tile.image = entry.window.icon
            tile.imageScaling = .scaleProportionallyUpOrDown
            tile.toolTip = entry.label
            tile.setAccessibilityRole(.button)
            tile.setAccessibilityLabel(entry.label)
            tile.onActivate = { [weak self] in self?.onConfirm?(entry.window) }
            tile.addGestureRecognizer(NSClickGestureRecognizer(target: tile, action: #selector(WindowTile.clicked)))
            tile.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                tile.widthAnchor.constraint(equalToConstant: Self.iconSize),
                tile.heightAnchor.constraint(equalToConstant: Self.iconSize),
            ])
            stack.addArrangedSubview(tile)
        }

        let width = CGFloat(entries.count) * Self.iconSize + CGFloat(max(0, entries.count - 1)) * stack.spacing
        stack.setFrameSize(NSSize(width: width, height: Self.iconSize))
    }

    private func updateSelectionAppearance() {
        guard let selection else {
            nameLabel.stringValue = ""
            return
        }
        let blurUnfocused = !reducesTransparency && !emphasizesSelection
        for (index, view) in stack.arrangedSubviews.enumerated() {
            let selected = index == selection.index
            (view as? WindowTile)?.update(selected: selected, emphasized: emphasizesSelection,
                                          blurred: blurUnfocused && !selected)
        }
        nameLabel.stringValue = selection.selected.label
        stack.layoutSubtreeIfNeeded()
        stack.scrollToVisible(stack.arrangedSubviews[selection.index].frame)
        updateSelectionCutout()
    }

    @objc private func cutoutGeometryChanged(_ notification: Notification) {
        if isVisible {
            updateSelectionCutout()
        }
    }

    private func updateSelectionCutout() {
        guard let root = contentView, let layer = root.layer else { return }
        guard usesSelectionCutout, let selectedIndex = selection?.index,
              stack.arrangedSubviews.indices.contains(selectedIndex),
              let tile = stack.arrangedSubviews[selectedIndex] as? WindowTile else {
            layer.mask = nil
            cutoutLayer.contents = nil
            return
        }

        let tileRect = tile.convert(tile.bounds, to: root)
        let clipView = scrollView.contentView
        let visible = clipView.convert(clipView.bounds, to: root)
        guard tileRect.intersects(visible) else {
            layer.mask = nil
            return
        }

        let scale = backingScaleFactor
        let bounds = root.bounds
        let pixelWidth = Int(ceil(bounds.width * scale))
        let pixelHeight = Int(ceil(bounds.height * scale))
        guard let raster = CGContext(data: nil, width: pixelWidth, height: pixelHeight,
                                     bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            layer.mask = nil
            return
        }

        raster.scaleBy(x: scale, y: scale)
        raster.setFillColor(NSColor.white.cgColor)
        raster.fill(bounds)
        raster.clip(to: visible)
        tile.clipToCutout(in: raster, rect: tileRect)
        // Reveal the backdrop between the two selection outlines.
        raster.clear(tileRect)

        guard let mask = raster.makeImage() else {
            layer.mask = nil
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cutoutLayer.frame = layer.bounds
        cutoutLayer.contents = mask
        layer.mask = cutoutLayer
        CATransaction.commit()
    }

    private func activeScreen(frontmostWindowBounds: CGRect?) -> NSScreen? {
        let screens = NSScreen.screens
        if let bounds = frontmostWindowBounds, let primary = screens.first {
            // WindowServer coordinates start at the upper-left of the primary display.
            let window = NSRect(x: bounds.minX, y: primary.frame.maxY - bounds.maxY,
                                width: bounds.width, height: bounds.height)
            let overlaps = screens.compactMap { screen -> (screen: NSScreen, area: CGFloat)? in
                let overlap = screen.frame.intersection(window)
                guard !overlap.isEmpty else { return nil }
                return (screen, overlap.width * overlap.height)
            }
            if let best = overlaps.max(by: { $0.area < $1.area }) {
                return best.screen
            }
        }
        let pointer = NSEvent.mouseLocation
        return screens.first { $0.frame.contains(pointer) } ?? NSScreen.main ?? screens.first
    }

    private func fit(on screen: NSScreen?) {
        let padding = 2 * Self.contentInset
        var width = max(128, stack.frame.width + padding)
        if let screen {
            let visible = screen.visibleFrame
            // Keep the frame centered when the Dock limits one side of the display.
            let halfWidth = min(screen.frame.midX - visible.minX, visible.maxX - screen.frame.midX)
            width = min(width, max(1, 2 * halfWidth))
        }
        scrollWidth.constant = min(stack.frame.width, max(0, width - padding))
        let size = NSSize(width: width, height: hudContents.fittingSize.height)
        guard let screen else {
            setContentSize(size)
            return
        }
        let origin = NSPoint(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.midY - size.height / 2
        )
        setFrame(NSRect(origin: origin, size: size), display: true)
    }

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .mouseMoved {
            selectHoveredWindow(at: event.locationInWindow)
        }
        super.sendEvent(event)
    }

    private func selectHoveredWindow(at location: NSPoint) {
        guard let root = contentView else { return }
        let point = root.superview?.convert(location, from: nil) ?? location
        guard let tile = root.hitTest(point) as? WindowTile,
              let index = stack.arrangedSubviews.firstIndex(where: { $0 === tile }),
              selection?.select(index) == true else { return }
        updateSelectionAppearance()
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: // Escape
            onCancel?()
        case 36, 76: // Return / keypad enter
            if let window = selectedWindow {
                onConfirm?(window)
            }
        case 48: // Tab
            moveSelection(event.modifierFlags.contains(.shift) ? .previous : .next)
        case 123: // left
            moveSelection(.previous)
        case 124: // right
            moveSelection(.next)
        default:
            super.keyDown(with: event)
        }
    }
}

private final class OpaqueSwitcherSurface: NSView {
    var cornerRadius: CGFloat = 0

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).fill()
    }
}

private final class CaptionSurface: NSView {
    var solid = false {
        didSet { needsDisplay = true }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.withAlphaComponent(solid ? 1 : 0.9).setFill()
        let radius = bounds.height / 2
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}
