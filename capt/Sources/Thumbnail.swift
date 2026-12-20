// Floating thumbnail at bottom right (macOS style): drag and drop, click = Preview, send to Claude.
import Cocoa

final class ThumbnailPanel: NSPanel {
    let url: URL
    let onClose: (ThumbnailPanel) -> Void
    var timer: Timer?
    var closing = false
    var targetFrame: NSRect = .zero

    init(url: URL, image: NSImage, onClose: @escaping (ThumbnailPanel) -> Void) {
        self.url = url
        self.onClose = onClose
        let maxW: CGFloat = 200, maxH: CGFloat = 140
        let sz = image.size
        let scale = min(maxW / max(sz.width, 1), maxH / max(sz.height, 1), 1)
        let size = NSSize(width: max(96, (sz.width * scale).rounded()), height: max(64, (sz.height * scale).rounded()))
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        contentView = ThumbnailView(frame: NSRect(origin: .zero, size: size), image: image, panel: self)
    }

    func move(to frame: NSRect, animated: Bool) {
        targetFrame = frame
        guard isVisible, animated else { setFrame(frame, display: true); return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            animator().setFrame(frame, display: true)
        }
    }

    /// Slides in from the right edge.
    func present() {
        var start = targetFrame
        start.origin.x += targetFrame.width + 40
        setFrame(start, display: false)
        alphaValue = 1
        orderFrontRegardless()
        invalidateShadow()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.42
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            animator().setFrame(targetFrame, display: true)
        }
        startTimer()
    }

    func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: AppSettings.shared.thumbnailDuration, repeats: false) { [weak self] _ in
            self?.dismiss()
        }
    }

    func pauseTimer() { timer?.invalidate() }

    func dismiss(slide: Bool = true) {
        guard !closing else { return }
        closing = true
        timer?.invalidate()
        var end = frame
        if slide { end.origin.x += frame.width + 40 }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().setFrame(end, display: true)
            animator().alphaValue = slide ? 1 : 0
        }) {
            self.orderOut(nil)
            self.onClose(self)
        }
    }
}

/// Round frosted-glass button.
final class GlassButton: NSView {
    var action: () -> Void
    init(symbol: String, size: CGFloat, tooltip: String, action: @escaping () -> Void) {
        self.action = action
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        toolTip = tooltip
        let fx = NSVisualEffectView(frame: bounds)
        fx.material = .hudWindow
        fx.blendingMode = .withinWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = size / 2
        fx.layer?.masksToBounds = true
        addSubview(fx)
        let iv = NSImageView(frame: bounds.insetBy(dx: size * 0.25, dy: size * 0.25))
        iv.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)?
            .withSymbolConfiguration(.init(pointSize: size * 0.42, weight: .bold))
        iv.contentTintColor = .white
        addSubview(iv)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with event: NSEvent) { alphaValue = 0.6 }
    override func mouseUp(with event: NSEvent) {
        alphaValue = 1
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action() }
    }
}

final class ThumbnailView: NSView, NSDraggingSource {
    let image: NSImage
    unowned let panel: ThumbnailPanel
    var mouseDownEvent: NSEvent?
    var dragged = false
    var buttons: [GlassButton] = []
    let hoverLayer = CAGradientLayer()
    let nameLabel = NSTextField(labelWithString: "")

    init(frame: NSRect, image: NSImage, panel: ThumbnailPanel) {
        self.image = image
        self.panel = panel
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor(white: 0, alpha: 0.18).cgColor
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.contents = image
        layer?.contentsGravity = .resizeAspect

        let inner = CALayer()
        inner.frame = bounds.insetBy(dx: 0.5, dy: 0.5)
        inner.cornerRadius = 7.5
        inner.cornerCurve = .continuous
        inner.borderWidth = 1
        inner.borderColor = NSColor(white: 1, alpha: 0.22).cgColor
        layer?.addSublayer(inner)

        hoverLayer.frame = bounds
        hoverLayer.colors = [NSColor(white: 0, alpha: 0.6).cgColor, NSColor(white: 0, alpha: 0.05).cgColor,
                             NSColor(white: 0, alpha: 0.35).cgColor]
        hoverLayer.locations = [0, 0.5, 1]
        hoverLayer.startPoint = CGPoint(x: 0.5, y: 0)
        hoverLayer.endPoint = CGPoint(x: 0.5, y: 1)
        hoverLayer.opacity = 0
        layer?.addSublayer(hoverLayer)

        nameLabel.stringValue = appLabel(for: panel.url)
        nameLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        nameLabel.textColor = .white
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.frame = NSRect(x: 8, y: 5, width: frame.width - 16, height: 14)
        nameLabel.alphaValue = 0
        addSubview(nameLabel)

        let close = GlassButton(symbol: "xmark", size: 20, tooltip: tr("Close", "Fermer")) { [weak panel] in panel?.dismiss() }
        close.frame.origin = NSPoint(x: 6, y: frame.height - 26)
        let claude = GlassButton(symbol: "terminal.fill", size: 22, tooltip: tr("Send to Claude Code", "Envoyer à Claude Code")) { [weak panel] in
            guard let panel else { return }
            ClaudeBridge.send(panel.url)
            panel.dismiss()
        }
        claude.frame.origin = NSPoint(x: frame.width - 28, y: frame.height - 28)
        buttons = [close, claude]
        for b in buttons { b.alphaValue = 0; addSubview(b) }

        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect, .cursorUpdate],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        for b in buttons where b.alphaValue > 0.5 && b.frame.contains(local) { return b }
        return bounds.contains(local) ? self : nil
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.openHand.set() }

    func setHover(_ on: Bool) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            for b in buttons { b.animator().alphaValue = on ? 1 : 0 }
            nameLabel.animator().alphaValue = on ? 1 : 0
        }
        let anim = CABasicAnimation(keyPath: "opacity")
        anim.fromValue = hoverLayer.presentation()?.opacity ?? hoverLayer.opacity
        anim.toValue = on ? 1 : 0
        anim.duration = 0.15
        hoverLayer.opacity = on ? 1 : 0
        hoverLayer.add(anim, forKey: "opacity")
    }

    override func mouseEntered(with event: NSEvent) { panel.pauseTimer(); setHover(true) }
    override func mouseExited(with event: NSEvent) { panel.startTimer(); setHover(false); NSCursor.arrow.set() }

    override func mouseDown(with event: NSEvent) { mouseDownEvent = event; dragged = false; NSCursor.closedHand.set() }

    override func mouseDragged(with event: NSEvent) {
        guard !dragged, let down = mouseDownEvent else { return }
        let dx = event.locationInWindow.x - down.locationInWindow.x
        let dy = event.locationInWindow.y - down.locationInWindow.y
        guard dx * dx + dy * dy > 9 else { return }
        dragged = true
        let item = NSDraggingItem(pasteboardWriter: panel.url as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        let session = beginDraggingSession(with: [item], event: down, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        panel.alphaValue = 0
    }

    override func mouseUp(with event: NSEvent) {
        NSCursor.openHand.set()
        if !dragged { NSWorkspace.shared.open(panel.url); panel.dismiss(slide: false) }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if operation == [] {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
            panel.startTimer()
        } else {
            panel.dismiss(slide: false)
        }
    }
}
