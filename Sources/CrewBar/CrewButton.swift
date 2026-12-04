import AppKit

/// A Touch Bar button with a bit of life:
///  - spring press: shrinks on touch, bounces back on release
///  - ripple from the exact touch point
///  - hold-to-confirm: fills over `holdDuration`; letting go early cancels
///  - `shake()`, `flash(...)` (success morph) and a breathing `glowing` ring
/// Works with Touch Bar touches and with the mouse (handy for testing).
final class CrewButton: NSView {
    enum Style { case primary, normal, danger, chip }

    var onTap: (() -> Void)?
    var holdDuration: CFTimeInterval = 0   // 0 = plain tap
    var glowing = false { didSet { updateGlow() } }

    private let style: Style
    private var title: String
    private var symbol: String?
    private let tint: NSColor?
    private let label = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    private let stack = NSStackView()
    private let fill = CALayer()
    private var holdTimer: Timer?
    private var flashing = false
    /// A press in progress. The Touch Bar can deliver one lift twice (measured), and a double fire undoes a toggle like play/pause.
    private var pressed = false

    private static let coral = NSColor(srgbRed: 0.77, green: 0.4, blue: 0.3, alpha: 1)
    private static let fillCoral = NSColor(srgbRed: 0.88, green: 0.5, blue: 0.36, alpha: 1)
    private static let okGreen = NSColor(srgbRed: 0.23, green: 0.43, blue: 0.07, alpha: 1)

    /// `tight`: less padding, for rows with many buttons (app packs).
    init(title: String, symbol: String? = nil, tint: NSColor? = nil, style: Style = .normal, tight: Bool = false) {
        self.style = style; self.title = title; self.symbol = symbol; self.tint = tint
        super.init(frame: .zero)
        wantsLayer = true
        allowedTouchTypes = [.direct]
        layer?.cornerRadius = 8
        layer?.masksToBounds = true

        fill.backgroundColor = Self.fillCoral.cgColor
        fill.anchorPoint = .zero
        fill.frame = .zero
        layer?.addSublayer(fill)

        label.font = .systemFont(ofSize: 13, weight: .medium)
        icon.imageScaling = .scaleProportionallyDown
        stack.orientation = .horizontal
        stack.spacing = 5
        let pad: CGFloat = tight ? 8 : 12
        stack.edgeInsets = NSEdgeInsets(top: 0, left: pad, bottom: 0, right: pad)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(label)
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 30),
        ])
        reset()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var intrinsicContentSize: NSSize { NSSize(width: stack.fittingSize.width, height: 30) }

    /// Back to the resting look with a new title.
    func reset(title newTitle: String) {
        title = newTitle
        reset()
    }

    /// Back to the resting look (after a flash, or when the row comes back).
    func reset() {
        flashing = false
        layer?.backgroundColor = restColor.cgColor
        layer?.borderWidth = style == .danger ? 1.5 : style == .chip ? 1 : 0
        layer?.borderColor = (style == .danger ? NSColor(srgbRed: 0.64, green: 0.23, blue: 0.18, alpha: 1)
                              : NSColor(white: 0.24, alpha: 1)).cgColor
        label.textColor = style == .danger ? NSColor(srgbRed: 0.94, green: 0.64, blue: 0.6, alpha: 1) : .white
        setContent(title, symbol, color: tint ?? label.textColor ?? .white)
        fill.frame = NSRect(x: 0, y: 0, width: 0, height: bounds.height)
        updateGlow()
    }

    /// Success morph: new colour, icon and text for a moment.
    /// A new icon (e.g. play ↔ pause as the video changes).
    func setSymbol(_ s: String) { guard s != symbol else { return }; symbol = s; reset() }

    /// `tappable`: a look that stays on show (an alert, a stop button), so taps still fire.
    func flash(_ text: String, symbol: String = "checkmark", color: NSColor = okGreen, tappable: Bool = false) {
        flashing = !tappable
        layer?.removeAnimation(forKey: "glow")
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.allowsImplicitAnimation = true
            layer?.backgroundColor = color.cgColor
            layer?.borderWidth = 0
        }
        label.textColor = .white
        setContent(text, symbol, color: .white)
    }

    func shake() {
        let a = CAKeyframeAnimation(keyPath: "transform.translation.x")
        a.values = [0, -4, 4, -3, 2, 0]
        a.duration = 0.35
        layer?.add(a, forKey: "shake")
    }

    private var restColor: NSColor {
        switch style {
        case .primary: return Self.coral
        case .normal: return NSColor(white: 0.17, alpha: 1)
        case .danger, .chip: return NSColor(white: 0.11, alpha: 1)
        }
    }

    private func setContent(_ text: String, _ name: String?, color: NSColor) {
        label.stringValue = text
        label.isHidden = text.isEmpty
        // The Touch Bar ignores contentTintColor on template symbols, so bake the
        // colour into the image (palette symbols are not templates).
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        icon.image = name.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }?
            .withSymbolConfiguration(config)
        icon.isHidden = icon.image == nil
        invalidateIntrinsicContentSize()
    }

    private func updateGlow() {
        guard let layer = layer else { return }
        layer.removeAnimation(forKey: "glow")
        guard glowing, !flashing else { layer.borderWidth = style == .chip ? 1 : layer.borderWidth; return }
        layer.borderWidth = 2
        let a = CABasicAnimation(keyPath: "borderColor")
        a.fromValue = Self.fillCoral.withAlphaComponent(0).cgColor
        a.toValue = NSColor(srgbRed: 1, green: 0.7, blue: 0.58, alpha: 0.9).cgColor
        a.duration = 0.8
        a.autoreverses = true
        a.repeatCount = .infinity
        layer.add(a, forKey: "glow")
    }

    // MARK: - Input

    override func touchesBegan(with event: NSEvent) {
        TouchGate.saw(event)
        guard let t = event.touches(matching: .began, in: self).first else { return }
        press(at: t.location(in: self))
    }
    override func touchesMoved(with event: NSEvent) { TouchGate.saw(event) }
    override func touchesEnded(with event: NSEvent) {
        let inside = event.touches(matching: .ended, in: self).first.map { bounds.contains($0.location(in: self)) } ?? false
        release(fire: inside && !TouchGate.blocked(event))   // part of a 2- or 3-finger swipe: not a tap
    }
    override func touchesCancelled(with event: NSEvent) { release(fire: false) }
    override func mouseDown(with event: NSEvent) { press(at: convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) {
        release(fire: bounds.contains(convert(event.locationInWindow, from: nil)))
    }

    private func press(at point: NSPoint) {
        guard !flashing else { return }
        pressed = true
        scale(to: 0.92, spring: false)
        ripple(at: point)
        guard holdDuration > 0 else { return }
        // Hold-to-confirm: sweep the fill across, fire when it's full.
        CATransaction.begin()
        CATransaction.setAnimationDuration(holdDuration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        fill.frame = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        CATransaction.commit()
        holdTimer = Timer.duringTouches(holdDuration, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.holdTimer = nil
            self.scale(to: 1, spring: true)
            guard !TouchGate.recent else { return }   // a swipe that began on a hold button never fires it
            self.onTap?()
        }
    }

    private func release(fire: Bool) {
        guard pressed else { return }   // this press already ended
        pressed = false
        scale(to: 1, spring: true)
        if holdDuration > 0 {
            guard let timer = holdTimer else { return } // already fired
            timer.invalidate(); holdTimer = nil
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.25)
            fill.frame = NSRect(x: 0, y: 0, width: 0, height: bounds.height)
            CATransaction.commit()
            return
        }
        if fire, !flashing { onTap?() }
    }

    private func scale(to s: CGFloat, spring: Bool) {
        guard let layer = layer else { return }
        let w = bounds.width / 2, h = bounds.height / 2
        var target = CATransform3DMakeTranslation(w, h, 0)
        target = CATransform3DScale(target, s, s, 1)
        target = CATransform3DTranslate(target, -w, -h, 0)
        let from = layer.presentation()?.transform ?? layer.transform
        let a: CABasicAnimation
        if spring {
            let sp = CASpringAnimation(keyPath: "transform")
            sp.damping = 11; sp.stiffness = 260; sp.mass = 0.6; sp.initialVelocity = 6
            sp.duration = sp.settlingDuration
            a = sp
        } else {
            a = CABasicAnimation(keyPath: "transform")
            a.duration = 0.08
        }
        a.fromValue = NSValue(caTransform3D: from)
        a.toValue = NSValue(caTransform3D: target)
        layer.transform = target
        layer.add(a, forKey: "press")
    }

    private func ripple(at p: NSPoint) {
        guard let layer = layer else { return }
        let d = max(bounds.width, bounds.height)
        let r = CAShapeLayer()
        r.path = CGPath(ellipseIn: CGRect(x: -d / 2, y: -d / 2, width: d, height: d), transform: nil)
        r.fillColor = NSColor.white.withAlphaComponent(0.3).cgColor
        r.position = p
        r.transform = CATransform3DMakeScale(0.01, 0.01, 1)
        r.opacity = 0
        layer.addSublayer(r)
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.05; grow.toValue = 2
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0
        let g = CAAnimationGroup()
        g.animations = [grow, fade]
        g.duration = 0.45
        g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin()
        CATransaction.setCompletionBlock { r.removeFromSuperlayer() }
        r.add(g, forKey: "ripple")
        CATransaction.commit()
    }
}

extension NSColor {
    /// "#7fc8f0" or "7fc8f0" → colour; nil if it doesn't parse.
    convenience init?(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                  blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
}

/// Tells a tap from a multi-finger swipe across the bar. Views tap only when this says so.
enum TouchGate {
    private static var multiUntil: CFTimeInterval = 0
    private static var swipeUntil: CFTimeInterval = 0
    /// Any touch event: more than one finger down means a gesture, not a tap.
    static func saw(_ e: NSEvent) {
        if e.touches(matching: .touching, in: nil).count > 1 { multiUntil = CACurrentMediaTime() + 0.4 }
    }
    /// The bar's swipe recognizer is running.
    static func swiping() { swipeUntil = CACurrentMediaTime() + 0.35 }
    static func blocked(_ e: NSEvent) -> Bool { saw(e); return recent }
    /// A second finger or a swipe just now. (No "is any finger still down" check: one stuck touch would block every tap.)
    static var recent: Bool { let now = CACurrentMediaTime(); return now < multiUntil || now < swipeUntil }
}

extension Timer {
    /// A timer that also runs while a finger is on the Touch Bar (plain scheduled timers wait until it lifts).
    @discardableResult
    static func duringTouches(_ interval: TimeInterval, repeats: Bool, _ block: @escaping (Timer) -> Void) -> Timer {
        let t = Timer(timeInterval: interval, repeats: repeats, block: block)
        RunLoop.main.add(t, forMode: .common)
        return t
    }
}
