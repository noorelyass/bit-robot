import AppKit

/// Shows a pixel image scaled with nearest-neighbor filtering (no blur).
class PixelView: NSView {
    private let spriteLayer = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        spriteLayer.magnificationFilter = .nearest
        spriteLayer.minificationFilter = .nearest
        spriteLayer.contentsGravity = .resize
        // No implicit fades when we swap frames or resize.
        spriteLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(spriteLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ image: CGImage) {
        spriteLayer.contents = image
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        spriteLayer.frame = bounds
        CATransaction.commit()
    }

    // Let the first click act immediately, even though our app isn't active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
protocol RobotViewDelegate: AnyObject {
    func robotMouseDown(_ event: NSEvent)
    func robotMouseDragged(_ event: NSEvent)
    func robotMouseUp(_ event: NSEvent)
    func robotRightMouseDown(_ event: NSEvent)
}

/// The robot sprite. Forwards mouse events to the controller.
final class RobotView: PixelView {
    weak var delegate: RobotViewDelegate?

    override func mouseDown(with event: NSEvent) { delegate?.robotMouseDown(event) }
    override func mouseDragged(with event: NSEvent) { delegate?.robotMouseDragged(event) }
    override func mouseUp(with event: NSEvent) { delegate?.robotMouseUp(event) }
    override func rightMouseDown(with event: NSEvent) { delegate?.robotRightMouseDown(event) }
}

/// A speech bubble. The whole bubble is clickable.
final class BubbleView: PixelView {
    var onClick: (() -> Void)?
    override func mouseUp(with event: NSEvent) { onClick?() }
}
