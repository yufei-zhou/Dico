import AppKit

/// A line of text in a cell too narrow for it: it fades out at the right edge, and while the pointer rests on it
/// it scrolls slowly to its end, stays there a moment and comes back, over and over; the pointer leaving brings
/// it back to its start. A line that fits is a plain label.
@MainActor
final class MarqueeLabel: NSView {
    private let field: NSTextField
    private let fade = CAGradientLayer()
    private var tracking: NSTrackingArea?
    private var hovering = false
    static let fadeWidth: CGFloat = 18
    static let speed: CGFloat = 45           // points a second, about a word every half second

    init(_ text: NSAttributedString) {
        field = NSTextField(labelWithAttributedString: text)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        field.lineBreakMode = .byClipping
        // (Not in single-line mode: in it a label draws its baseline 1 pt under where it says it does.)
        field.isSelectable = false
        addSubview(field)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: field.intrinsicContentSize.height) }
    override var isFlipped: Bool { true }

    /// How much of the line does not fit.
    var overflow: CGFloat { max(0, field.intrinsicContentSize.width - bounds.width) }

    override func layout() {
        super.layout()
        // Its capitals in the middle (`RowText.capitals`): it is a dictionary's name.
        let size = field.intrinsicContentSize
        field.frame = NSRect(x: 0, y: 0, width: max(size.width, bounds.width), height: size.height)
        let text = field.attributedStringValue
        let font = text.length > 0 ? text.attribute(.font, at: text.length - 1, effectiveRange: nil) as? NSFont : nil
        let baseline = RowText.capitals(middle: bounds.midY, font: font ?? .systemFont(ofSize: 13), scale: window?.backingScaleFactor ?? 2)
        field.frame.origin.y = baseline - field.firstBaselineOffsetFromTop
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateFade()
        CATransaction.commit()
        // A dragged column edge while it scrolls: it starts over with the new length.
        if hovering { stop(animated: false); start() }
    }

    /// Opaque where the text shows, clear at the right edge (and at the left while it is scrolled).
    private func colors(leftClear: Bool) -> [CGColor] {
        let on = NSColor.black.cgColor, off = NSColor.black.withAlphaComponent(0).cgColor
        return [leftClear ? off : on, on, on, off]
    }

    private func updateFade() {
        guard let layer else { return }
        guard overflow > 0, bounds.width > 2 * Self.fadeWidth else { layer.mask = nil; return }
        fade.frame = layer.bounds
        let f = Self.fadeWidth / bounds.width
        fade.locations = [0, NSNumber(value: Double(f)), NSNumber(value: Double(1 - f)), 1]
        fade.colors = colors(leftClear: false)
        layer.mask = fade
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }

    private func hover(_ on: Bool) {
        guard on != hovering else { return }
        hovering = on
        if on { start() } else { stop(animated: true) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { hovering = false; stop(animated: false) }
    }

    private func start() {
        guard overflow > 0, layer?.mask != nil, let text = field.layer else { return }
        // Far enough that the end of the line clears the fade.
        let distance = overflow + Self.fadeWidth
        let wait = 0.6, go = Double(distance / Self.speed), stay = 1.2, back = max(0.35, go / 3)
        let total = wait + go + stay + back
        let times = [0, wait, wait + go, wait + go + stay, total].map { NSNumber(value: $0 / total) }
        let linear = CAMediaTimingFunction(name: .linear), ease = CAMediaTimingFunction(name: .easeInEaseOut)
        let move = CAKeyframeAnimation(keyPath: "transform.translation.x")
        move.values = [0, 0, -distance, -distance, 0]
        move.keyTimes = times
        move.timingFunctions = [linear, ease, linear, ease]
        move.duration = total
        move.repeatCount = .infinity
        text.add(move, forKey: "marquee")
        // The left edge fades too while the start of the line is out of sight.
        let edge = CAKeyframeAnimation(keyPath: "colors")
        edge.values = [colors(leftClear: false), colors(leftClear: false), colors(leftClear: true), colors(leftClear: true), colors(leftClear: false)]
        edge.keyTimes = times
        edge.timingFunctions = [linear, ease, linear, ease]
        edge.duration = total
        edge.repeatCount = .infinity
        fade.add(edge, forKey: "marquee")
    }

    private func stop(animated: Bool) {
        let edge = fade.presentation()?.colors
        fade.removeAnimation(forKey: "marquee")
        guard let text = field.layer, text.animation(forKey: "marquee") != nil else { return }
        let x = (text.presentation()?.value(forKeyPath: "transform.translation.x") as? NSNumber)?.doubleValue ?? 0
        text.removeAnimation(forKey: "marquee")
        guard animated, abs(x) > 0.5 else { return }
        let home = CABasicAnimation(keyPath: "transform.translation.x")
        home.fromValue = x
        home.toValue = 0
        home.duration = 0.3
        home.timingFunction = CAMediaTimingFunction(name: .easeOut)
        text.add(home, forKey: "home")
        // (The left edge comes back with the line: cut at once, the letters still coming in were cut hard there.)
        guard let edge else { return }
        let back = CABasicAnimation(keyPath: "colors")
        back.fromValue = edge
        back.toValue = colors(leftClear: false)
        back.duration = home.duration
        back.timingFunction = home.timingFunction
        fade.add(back, forKey: "home")
    }

    /// Tests: whether the line is cut off, and whether it is scrolling.
    var debugState: [String: Any] { ["overflow": Double(overflow), "faded": layer?.mask != nil, "scrolling": field.layer?.animation(forKey: "marquee") != nil] }

    /// Tests: as if the pointer came to rest on it, or left it.
    func debugHover(_ on: Bool) { hover(on) }
}
