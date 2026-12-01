import AppKit

/// Clawd: a little pixel creature that lives on the Touch Bar and acts out
/// what Claude is doing. Everything is drawn from a pixel grid — no assets.
///
///   idle         blinks, bobs, wanders            sleeping     lies down, z z z
///   thinking     looks up, thought dots           researching  magnifier, eyes scanning
///   editing      walks, sparks fly                running      types at a tiny terminal
///   skills       floats, stars orbit              agents       mini Clawds follow it
///   asking       hops with a "?"                  compacting   squishes in and out
///   done         ^^ eyes, flag, confetti
///
/// Everyday moods (outside Claude Code) are acted by the cast in Cast.swift:
///   watching     Mochi the cat with popcorn       night        Mochi curled up, moon, z z z
///   spreadsheet  Hoot the owl, cells light up     mailing      Pip the pigeon catches mail
///   chatting     Kiki the parrot, typing bubble   meeting      Kiki with a headset, live dot
///   lowBattery / charging / hot   Bolt the robot (chest meter, steam, fan)
///   focus / focusBreak            Bao the panda (tomato timer, chai)
///
/// Tap it to play: `slap(at:)` (recoil, combo, best). `compact` is the small Control Strip size.
/// `workingHard` adds sweat, >< eyes and double speed on top of any mood.
///
/// While Claude works, Clawd powers up anime-style (original effects): a flame
/// aura around the body; thinking charges an energy ball; running a command
/// charges and fires a beam; editing is a punch flurry with speed lines; skills
/// wave a magic wand; working hard turns the aura gold and spiky, with lightning.
final class ClawdView: NSView {
    enum Mood: String, Equatable {
        case idle, thinking, researching, editing, running, skills, agents
        case asking, compacting, done, sleeping
        case watching, spreadsheet, mailing, chatting, meeting, lowBattery, charging, hot, focus, focusBreak, night
        case calling, building, posing      // Teams, Settings, Instagram
        case wearing                        // any other app: Mimi wears its logo
    }

    var mood: Mood = .idle {
        didSet {
            guard mood != oldValue else { return }
            moodStart = CACurrentMediaTime()
            if mood == .done && !compact { confetti() }
        }
    }
    var workingHard = false
    /// Minimal mode (set once at launch): a still character, no aura, props or particles.
    static var minimal = false
    /// Battery %, shown when Bolt finishes charging up.
    var batteryPercent: Int?
    /// Focus timer left, 0…1 (drawn as a draining tomato).
    var focusLeft: CGFloat = 0
    /// Small Control Strip version: stands still, only tiny props.
    var compact = false { didSet { invalidateIntrinsicContentSize() } }
    /// Control Strip only: the 5-hour % shown next to Clawd, so usage is always in view.
    var stripPercent: (text: String, color: NSColor)? {
        didSet { if stripPercent?.text != oldValue?.text { invalidateIntrinsicContentSize(); needsDisplay = true } }
    }

    /// Touch handlers: a tap, and a press held for `longPress` seconds.
    var onTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    private static let longPress: CFTimeInterval = 0.6
    private var touchStart: CFTimeInterval?

    /// When true (the main bar), a short tap slaps the character. The small
    /// Control Strip Clawd leaves taps to `onTap` instead.
    var slappable = true
    private var touchPoint = NSPoint.zero

    override func touchesBegan(with event: NSEvent) {
        touchStart = CACurrentMediaTime()
        touchPoint = event.touches(matching: .began, in: self).first?.location(in: self) ?? touchPoint
    }
    override func touchesEnded(with event: NSEvent) { endTouch() }
    override func touchesCancelled(with event: NSEvent) { touchStart = nil }
    override func mouseDown(with event: NSEvent) {
        touchStart = CACurrentMediaTime()
        touchPoint = convert(event.locationInWindow, from: nil)
    }
    override func mouseUp(with event: NSEvent) { endTouch() }

    private func endTouch() {
        guard let s = touchStart else { return }
        touchStart = nil
        if CACurrentMediaTime() - s >= Self.longPress { onLongPress?(); return }
        if slappable { slap(at: touchPoint) }
        onTap?()
    }

    // MARK: Slap game

    /// Taps closer together than this keep the combo going.
    static let comboWindow: CFTimeInterval = 0.7
    private(set) var combo = 0
    private var lastSlap: CFTimeInterval = 0
    private var slapAt: CFTimeInterval = 0
    private var slapDir: CGFloat = 1

    /// Next combo count: a quick follow-up tap extends it, a slow one starts over.
    static func nextCombo(_ combo: Int, sinceLast: CFTimeInterval) -> Int {
        sinceLast < comboWindow ? combo + 1 : 1
    }

    /// A tap: the character recoils away from the finger, a star pops where it landed, the
    /// combo count floats up, and quick taps make it angry: annoyed at 2, angry at 4, and at 6
    /// it throws a tantrum across the whole bar (`onTantrum`), then sulks for a moment.
    func slap(at p: NSPoint) {
        guard !Self.minimal, rage >= 0, rage < 3 else { return }   // no slapping mid-tantrum or while sulking
        let now = CACurrentMediaTime()
        combo = Self.nextCombo(combo, sinceLast: now - lastSlap)
        lastSlap = now
        slapAt = now
        slapDir = p.x < x + spriteWidth / 2 ? 1 : -1
        particles.append(Particle(x: p.x, y: p.y, vx: 0, vy: 0, gravity: 0, life: 0.28, maxLife: 0.28,
                                  size: 1, color: gold, kind: .star))
        particles.append(Particle(x: x + spriteWidth / 2, y: baseTop - 3, vx: .random(in: -6...6), vy: -18,
                                  gravity: 0, life: 0.8, maxLife: 0.8, size: 1, color: .white, kind: .text,
                                  text: combo > 1 ? "×\(combo)" : "+1"))
        if Self.rageLevel(combo: combo) == 3 {
            tantrumAt = now
            combo = 0
            onTantrum?(mood)
        }
    }

    // MARK: Rage

    static let tantrumLength: CFTimeInterval = 5
    static let sulkLength: CFTimeInterval = 2.5
    static func rageLevel(combo: Int) -> Int { combo >= 6 ? 3 : combo >= 4 ? 2 : combo >= 2 ? 1 : 0 }
    /// The tantrum across the bar, for the character showing this mood.
    var onTantrum: ((Mood) -> Void)?
    private var tantrumAt: CFTimeInterval = -100
    /// 0 calm, 1 annoyed, 2 angry, 3 tantrum, -1 sulking. Rage fades if you stop tapping.
    var rage: Int {
        let now = CACurrentMediaTime(), since = now - tantrumAt
        if since < Self.tantrumLength { return 3 }
        if since < Self.tantrumLength + Self.sulkLength { return -1 }
        return now - lastSlap < 1.6 ? Self.rageLevel(combo: combo) : 0
    }

    /// Red tint, steam and a "!" while angry; "hmph" while sulking.
    private func drawRage(_ r: Int, t: CGFloat) {
        guard r != 0, !compact else { return }
        let cx = x + spriteWidth / 2
        if r >= 2 {
            NSColor(srgbRed: 1, green: 0.15, blue: 0.1, alpha: r == 3 ? 0.45 : 0.3).set()
            bounds.fill(using: .sourceAtop)    // tints only what's drawn: the character and its props
            for k in 0..<3 {
                let ph = (t * 2.5 + CGFloat(k) / 3).truncatingRemainder(dividingBy: 1)
                NSColor(white: 0.9, alpha: 0.85 * (1 - ph)).setFill()
                NSBezierPath(ovalIn: NSRect(x: cx - 8 + CGFloat(k) * 7, y: baseTop - 2 - ph * 6, width: 3 + ph * 2, height: 2 + ph)).fill()
            }
        }
        let label: (String, NSColor)? = r == 1 ? ("!", red) : r == -1 ? ("hmph", NSColor(white: 0.7, alpha: 1)) : nil
        if let (text, color) = label {
            NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: r == 1 ? 12 : 8.5, weight: .bold), .foregroundColor: color,
            ]).draw(at: NSPoint(x: x + spriteWidth - 2, y: 0))
        }
    }

    /// Cast characters' idle life, a 12 s loop: two hops, a little dance, a stretch.
    private func idleMotion(t: CGFloat) -> (dx: CGFloat, dy: CGFloat, dancing: Bool) {
        let q = t.truncatingRemainder(dividingBy: 12)
        switch q {
        case 0..<1.2: return (0, -abs(sin(q / 0.6 * .pi)) * 3, false)
        case 4..<6: return (sin(t * 10) * 1, -abs(sin(t * 10)) * 1.2, true)
        case 8.5..<9.3: return (0, -sin((q - 8.5) / 0.8 * .pi) * 1.5, false)
        default: return (0, 0, false)
        }
    }

    /// Recoil after a slap: pushed away from the finger, squashed, then bounces back.
    private var idleDY: CGFloat = 0
    private var slapRecoil: (dx: CGFloat, squash: CGFloat) {
        let since = CGFloat(CACurrentMediaTime() - slapAt)
        guard since < 0.3 else { return (0, 0) }
        let k = sin(since / 0.3 * .pi)
        return (slapDir * k * 4, k)
    }

    // MARK: Sprite

    private static let body = [
        "..XXXXXXXXXX..",
        "..XXXXXXXXXX..",
        "..XXXXXXXXXX..",
        "XXXXXXXXXXXXXX",
        "XXXXXXXXXXXXXX",
        "..XXXXXXXXXX..",
        "..XXXXXXXXXX..",
    ]
    private static let legsA = "..X.X....X.X.."
    private static let legsB = "...X.X..X.X..."
    private typealias Px = (c: Int, r: Int)
    private static let eyesOpen: [Px] = [(4, 1), (4, 2), (9, 1), (9, 2)]
    private static let eyesBlink: [Px] = [(4, 2), (9, 2)]
    private static let eyesUp: [Px] = [(5, 1), (10, 1)]
    private static let eyesHappy: [Px] = [(3, 2), (4, 1), (5, 2), (8, 2), (9, 1), (10, 2)]
    private static let eyesEffort: [Px] = [(3, 1), (4, 2), (3, 3), (10, 1), (9, 2), (10, 3)]
    private static let eyesFlat: [Px] = [(3, 2), (4, 2), (5, 2), (8, 2), (9, 2), (10, 2)]
    private static let eyesClosed: [Px] = [(3, 2), (4, 2), (9, 2), (10, 2)]

    private let coral = NSColor(srgbRed: 0.85, green: 0.47, blue: 0.36, alpha: 1)
    private let minion = NSColor(srgbRed: 0.78, green: 0.41, blue: 0.31, alpha: 1)
    private let ink = NSColor(white: 0.08, alpha: 1)
    private let paper = NSColor(white: 0.91, alpha: 1)
    private let gold = NSColor(srgbRed: 1, green: 0.82, blue: 0.4, alpha: 1)
    private let sky = NSColor(srgbRed: 0.49, green: 0.77, blue: 1, alpha: 1)
    private let pink = NSColor(srgbRed: 0.93, green: 0.58, blue: 0.69, alpha: 1)
    private let red = NSColor(srgbRed: 0.89, green: 0.29, blue: 0.29, alpha: 1)
    private let leaf = NSColor(srgbRed: 0.39, green: 0.6, blue: 0.13, alpha: 1)
    private let px: CGFloat = 2

    // MARK: State

    private struct Particle {
        var x, y, vx, vy, gravity, life, maxLife, size: CGFloat
        var color: NSColor
        var kind: Kind = .dot
        var text: String? = nil
        enum Kind { case dot, heart, star, text }
    }
    private var particles: [Particle] = []
    private var followers: [(x: CGFloat, left: Bool)] = []
    private var x: CGFloat = 4
    private var facingLeft = false
    private var moodStart = CACurrentMediaTime()
    private var lastTick = CACurrentMediaTime()
    private var spawnClock: CGFloat = 0
    private var timer: Timer?

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: compact ? (stripPercent == nil ? 46 : 72) : 104, height: 30)
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        allowedTouchTypes = [.direct]
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    deinit { timer?.invalidate() }

    private var spriteWidth: CGFloat { 14 * px }
    /// Centred vertically, like the Touch Bar's own buttons and icons.
    private var baseTop: CGFloat { ((bounds.height - 9 * px) / 2).rounded() + 1 }
    private static let followGap: CGFloat = 17   // distance between Clawd and each mini Clawd
    private var minX: CGFloat {
        switch mood {
        case .agents: return 2 * Self.followGap + 2
        case .compacting: return 4 * px
        default: return 2
        }
    }
    private var maxX: CGFloat {
        let room: CGFloat
        switch mood {
        case .agents: room = 2 * Self.followGap + 2
        case .running: room = 9 * px
        default: room = 6 * px
        }
        return max(minX, bounds.width - spriteWidth - room)
    }
    private var walkSpeed: CGFloat {
        guard !compact else { return 0 }
        let base: CGFloat
        switch mood {
        case .editing: base = 0       // stands and throws punches
        case .agents: base = 20
        case .researching: base = 10
        default: base = 0
        }
        return workingHard ? base * 1.9 : base
    }

    // 30 fps keeps it smooth; the timer only runs while Clawd is on screen.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate(); timer = nil
        guard window != nil else { return }
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: Self.minimal ? 0.5 : 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Simulation

    private func tick() {
        guard !isHiddenOrHasHiddenAncestor else { return }   // e.g. the peek's Clawd while the peek is hidden
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - lastTick, 0.1))
        lastTick = now
        if Self.minimal {
            x = compact ? 3 : minX; facingLeft = false; particles.removeAll(); followers.removeAll()
            needsDisplay = true
            return
        }

        if walkSpeed > 0 {
            x += (facingLeft ? -walkSpeed : walkSpeed) * dt
            if x >= maxX { x = maxX; facingLeft = true }
            if x <= minX { x = minX; facingLeft = false }
        } else if compact {
            x = 3; facingLeft = false
        } else if mood == .idle {
            let d = minX - x
            if abs(d) > 0.5 { facingLeft = d < 0; x += max(-14 * dt, min(14 * dt, d)) } else { facingLeft = false }
        } else if Self.castMoods.contains(mood) {
            x = 2; facingLeft = false     // the app's character sits right after esc
        } else {
            // Standing moods settle at the left edge too, right after esc.
            x = min(max(x + max(-14 * dt, min(14 * dt, minX - x)), minX), maxX)
            facingLeft = false     // standing still: always face the bar, so props (wand, beam) point the right way
        }

        if mood == .agents {
            // Each mini Clawd eases toward its spot behind the leader, so turns look natural.
            if followers.isEmpty { followers = [(x, facingLeft), (x, facingLeft)] }
            for k in followers.indices {
                let gap = CGFloat(k + 1) * Self.followGap
                let goal = facingLeft ? x + spriteWidth - spriteWidth * 0.55 + gap : x - gap
                let step = (goal - followers[k].x) * min(1, dt * (5 - CGFloat(k)))
                if abs(step) > 0.05 { followers[k].left = step < 0 }
                followers[k].x += step
            }
        } else if !followers.isEmpty {
            followers.removeAll()
        }

        spawnClock += dt
        let top = currentTop
        switch mood {
        case .editing where !compact:
            // Punch flurry: an impact star at the fist every few frames.
            while spawnClock > 0.11 {
                spawnClock -= 0.11
                particles.append(Particle(x: gx(18), y: top + .random(in: 2.5...4.5) * px, vx: 0, vy: 0, gravity: 0,
                                          life: 0.16, maxLife: 0.16, size: 1, color: .white, kind: .star))
            }
        case .thinking where !compact, .running where !compact:
            // Charging: sparks get pulled into the energy ball.
            while spawnClock > 0.06 {
                spawnClock -= 0.06
                let a = CGFloat.random(in: 0...(2 * .pi)), d: CGFloat = .random(in: 9...14)
                let cx = gx(16.5), cy = top + 3.5 * px
                particles.append(Particle(x: cx + cos(a) * d, y: cy + sin(a) * d, vx: -cos(a) * d / 0.3, vy: -sin(a) * d / 0.3,
                                          gravity: 0, life: 0.3, maxLife: 0.3, size: 1.2, color: aura))
            }
        case .skills where !compact:
            // Wand sparkles spiral off the tip.
            while spawnClock > 0.07 {
                spawnClock -= 0.07
                let a = CGFloat.random(in: 0...(2 * .pi))
                particles.append(Particle(x: gx(18), y: top + 0.5 * px, vx: cos(a) * 14, vy: sin(a) * 14 - 6, gravity: 20,
                                          life: 0.5, maxLife: 0.5, size: .random(in: 1...1.8), color: [gold, .white].randomElement()!))
            }
        default:
            spawnClock = 0
        }
        if mood == .hot, !compact, CGFloat.random(in: 0...1) < dt * 5 {
            // Bolt lets off steam.
            particles.append(Particle(x: x + .random(in: 3...9) * px, y: baseTop, vx: .random(in: -4...4), vy: -14,
                                      gravity: -4, life: 1, maxLife: 1, size: 2.5, color: NSColor(white: 0.82, alpha: 1)))
        }
        if workingHard, !compact, CGFloat.random(in: 0...1) < dt * 8 {
            let left = Bool.random()
            particles.append(Particle(x: x + (left ? 2 : 11) * px, y: currentTop, vx: (left ? -1 : 1) * .random(in: 12...28),
                                      vy: .random(in: -45 ... -28), gravity: 160, life: 0.45, maxLife: 0.45,
                                      size: 1.6, color: sky))
        }
        for i in particles.indices {
            particles[i].vy += particles[i].gravity * dt
            particles[i].x += particles[i].vx * dt
            particles[i].y += particles[i].vy * dt
            particles[i].life -= dt
        }
        particles.removeAll { $0.life <= 0 }
        needsDisplay = true
    }

    private func confetti() {
        guard !Self.minimal else { return }
        for i in 0..<18 {
            particles.append(Particle(x: x + spriteWidth / 2, y: baseTop - 2, vx: .random(in: -50...50),
                                      vy: .random(in: -70 ... -25), gravity: 110, life: 1, maxLife: 1,
                                      size: .random(in: 1.2...2), color: [gold, .white, coral, sky][i % 4]))
        }
    }

    // MARK: Drawing

    private var t: CGFloat { CGFloat(CACurrentMediaTime() - moodStart) }
    private var isMoving: Bool { walkSpeed > 0 || (mood == .idle && abs(minX - x) > 0.5) }

    /// Vertical offset for this frame (hops, floats, bobs).
    private var currentTop: CGFloat {
        if Self.minimal { return baseTop + (mood == .sleeping ? 2 * px : 0) }
        let t = self.t
        var dy: CGFloat = 0
        switch mood {
        case .asking: dy = -abs(sin(t * 5)) * 4
        case .done: dy = t < 0.6 ? -sin(t / 0.6 * .pi) * 5 : 0
        case .skills: dy = sin(t * 2.2) * 2 - 2
        case .running: dy = Int(t * 10) % 2 == 0 ? 0 : -0.5
        case .sleeping: dy = 2 * px + sin(t * 1.4) * 0.4
        default: dy = isMoving ? 0 : sin(t * 2) * 0.5
        }
        return baseTop + dy
    }

    /// Drawn mirrored, so a Clawd at the right end of a bar faces left and his
    /// beam, punches and wand point into the bar (the peek).
    var mirrored = false

    /// The front app's logo, for Mimi (the automatic pack). Pixelated once per change;
    /// Mimi fades from the old colors to the new ones.
    var logo: NSImage? {
        didSet {
            guard logo !== oldValue else { return }
            let new = logo.flatMap(Logo.pixelate)
            guard new != logoPixels else { return }   // same logo, new NSImage: don't replay the change
            let old = logoPixels
            logoPixels = new
            if let o = old { fromColors = (o.body, o.stripe) }
            logoAt = CACurrentMediaTime()
        }
    }
    private var logoPixels: Logo.Pixels?
    private var fromColors: (NSColor, NSColor)?
    private var logoAt: CFTimeInterval = 0

    override func draw(_ dirtyRect: NSRect) {
        if mirrored {
            let flip = NSAffineTransform()
            flip.translateX(by: bounds.width, yBy: 0)
            flip.scaleX(by: -1, yBy: 1)
            flip.concat()
        }
        let t = self.t
        let rage = self.rage
        NSGraphicsContext.saveGraphicsState()
        if rage == -1 && !compact {      // sulking: turned away
            let turn = NSAffineTransform()
            turn.translateX(by: 2 * x + spriteWidth, yBy: 0)
            turn.scaleX(by: -1, yBy: 1)
            turn.concat()
        }
        defer { NSGraphicsContext.restoreGraphicsState(); drawRage(rage, t: t) }
        // Slap recoil shifts whoever is on screen for a moment; anger makes it tremble.
        let home = x
        x += slapRecoil.dx + (rage >= 2 ? sin(t * 50) * (rage == 3 ? 1.2 : 0.7) : rage == 1 ? sin(t * 40) * 0.4 : 0)
        idleDY = 0
        if rage == 0 && Self.castMoods.contains(mood) && !compact && !Self.minimal {
            let idle = idleMotion(t: t)
            x += idle.dx; idleDY = idle.dy
            if idle.dancing {
                NSAttributedString(string: "♪", attributes: [.font: NSFont.systemFont(ofSize: 8, weight: .bold),
                                                             .foregroundColor: gold])
                    .draw(at: NSPoint(x: x + spriteWidth - 4, y: -1 + sin(t * 5) * 1.5))
            }
        }
        if rage == 3 && !compact { idleDY = -abs(sin(t * 14)) * 2 }   // stomping
        defer { x = home }
        // The Control Strip is too small for the crew and their props (they'd cover the %):
        // it always shows Clawd, with a small badge for the mood.
        if Self.minimal && Self.castMoods.contains(mood) && !compact {
            Cast.paint(Self.castSprite(mood), x: x, top: mood == .night ? baseTop + 3 * px : baseTop, px: px)
            return
        }
        if Self.castMoods.contains(mood) && !compact {
            drawCast(t: t)
            if compact { drawBadge(top: baseTop) }
            drawParticles()
            return
        }
        var pxX = px, pxY = px
        var top = currentTop
        if mood == .compacting {
            let q = (sin(t * 4) + 1) / 2
            pxX = px * (1 + 0.28 * q); pxY = px * (1 - 0.32 * q)
            top = baseTop + 9 * (px - pxY)
        }

        if mood == .agents { drawMinions(t: t) }

        var eyes = Self.eyesOpen
        switch mood {
        case .idle where t.truncatingRemainder(dividingBy: 3.4) < 0.13: eyes = Self.eyesBlink
        case .thinking, .skills: eyes = Self.eyesUp
        case .researching:
            let e = Int((sin(t * 1.7)).rounded())
            eyes = Self.eyesOpen.map { ($0.c + e, $0.r) }
        case .done: eyes = Self.eyesHappy
        case .compacting: eyes = Self.eyesFlat
        case .sleeping: eyes = Self.eyesClosed
        default: break
        }
        let hit = slapRecoil.squash
        if hit > 0 {
            eyes = Self.eyesEffort                  // >< while being slapped
            pxX = px * (1 + 0.15 * hit); pxY = px * (1 - 0.15 * hit)
            top = currentTop + 9 * (px - pxY)
        }
        if workingHard && mood != .asking && mood != .done { eyes = Self.eyesEffort }

        // Typing: the front arm flickers.
        let hidden: Px? = mood == .running ? (Int(t * 8) % 2 == 0 ? (13, 3) : (13, 4)) : nil
        let legsB = isMoving && Int(t * (workingHard ? 14 : 8)) % 2 == 1

        let cell = cellPainter(x: x, top: top, pxX: pxX, pxY: pxY, left: facingLeft)
        if !compact && !Self.minimal && (Self.poweredMoods.contains(mood) || workingHard) { drawAura(cell, t: t) }
        drawSprite(cell, color: coral, legsB: legsB, fold: mood == .sleeping, eyes: eyes, hidden: hidden)
        if compact { drawBadge(top: top) } else if !Self.minimal || mood == .asking { drawProps(cell, top: top, t: t) }
        drawParticles()
    }

    private func drawParticles() {
        for p in particles {
            let c = p.color.withAlphaComponent(min(1, p.life / p.maxLife * 1.6))
            switch p.kind {
            case .heart: drawHeart(at: NSPoint(x: p.x, y: p.y), color: c)
            case .star:
                // Impact star: grows and fades where the finger landed.
                let r = 2 + (1 - p.life / p.maxLife) * 5
                c.setFill()
                NSRect(x: p.x - r, y: p.y - 0.75, width: 2 * r, height: 1.5).fill()
                NSRect(x: p.x - 0.75, y: p.y - r, width: 1.5, height: 2 * r).fill()
                NSRect(x: p.x - r * 0.5, y: p.y - r * 0.5, width: r, height: r).fill()
            case .text:
                let s = NSAttributedString(string: p.text ?? "", attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .bold), .foregroundColor: c])
                s.draw(at: NSPoint(x: p.x - s.size().width / 2, y: max(0, p.y)))
            case .dot:
                c.setFill()
                NSRect(x: p.x.rounded(), y: p.y.rounded(), width: p.size, height: p.size).fill()
            }
        }
    }

    /// Paints one grid cell; rounds both edges so neighbours meet with no seams.
    private func cellPainter(x: CGFloat, top: CGFloat, pxX: CGFloat, pxY: CGFloat, left: Bool)
        -> (CGFloat, CGFloat, NSColor, CGFloat) -> Void {
        return { c, r, color, size in
            let col = left ? 13 - c - (size - 1) : c
            let x0 = (x + col * pxX).rounded(), x1 = (x + (col + size) * pxX).rounded()
            let y0 = (top + r * pxY).rounded(), y1 = (top + (r + size) * pxY).rounded()
            color.setFill()
            NSRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).fill()
        }
    }

    private func drawSprite(_ cell: (CGFloat, CGFloat, NSColor, CGFloat) -> Void, color: NSColor,
                            legsB: Bool, fold: Bool, eyes: [Px], hidden: Px?) {
        for (r, line) in Self.body.enumerated() {
            for (c, ch) in line.enumerated() where ch == "X" {
                if let h = hidden, h.c == c, h.r == r { continue }
                cell(CGFloat(c), CGFloat(r), color, 1)
            }
        }
        if !fold {
            let legs = legsB ? Self.legsB : Self.legsA
            for r in 7..<9 { for (c, ch) in legs.enumerated() where ch == "X" { cell(CGFloat(c), CGFloat(r), color, 1) } }
        }
        for e in eyes { cell(CGFloat(e.c), CGFloat(e.r), ink, 1) }
    }

    private func drawMinions(t: CGFloat) {
        let small = px * 0.55
        for (k, f) in followers.enumerated() {
            // Feet on the same line as the big Clawd's.
            let top = baseTop + 9 * px - 9 * small + (Int(t * 8 + CGFloat(k)) % 2 == 0 ? 0 : -0.5)
            let cell = cellPainter(x: f.x, top: top, pxX: small, pxY: small, left: f.left)
            drawSprite(cell, color: minion, legsB: Int(t * 10 + CGFloat(k)) % 2 == 1, fold: false,
                       eyes: Self.eyesOpen, hidden: nil)
        }
    }

    // MARK: Power-ups

    static let poweredMoods: Set<Mood> = [.thinking, .researching, .editing, .running, .skills, .agents]
    private var aura: NSColor {
        workingHard ? NSColor(srgbRed: 1, green: 0.84, blue: 0.25, alpha: 1)
            : NSColor(srgbRed: 0.45, green: 0.85, blue: 1, alpha: 1)
    }

    /// Grid column → screen x, mirrored when Clawd faces left.
    private func gx(_ c: CGFloat) -> CGFloat { facingLeft ? x + (14 - c) * px : x + c * px }

    /// Cells just outside Clawd's silhouette, where the aura burns.
    private static let auraCells: [Px] = {
        var body = Set<Int>()
        let rows = ClawdView.body + [ClawdView.legsA, ClawdView.legsA]
        for (r, line) in rows.enumerated() { for (c, ch) in line.enumerated() where ch == "X" { body.insert(r * 100 + c) } }
        var out: [Px] = []
        for r in -1...9 { for c in -1...14 where !body.contains(r * 100 + c) {
            let near = [(-1, 0), (1, 0), (0, -1), (0, 1)].contains { body.contains((r + $0.1) * 100 + c + $0.0) }
            if near { out.append((c, r)) }
        } }
        return out
    }()

    /// Flickering flame aura; gold, taller and crackling with lightning when working hard.
    private func drawAura(_ cell: (CGFloat, CGFloat, NSColor, CGFloat) -> Void, t: CGFloat) {
        let color = aura
        for p in Self.auraCells {
            let a = 0.22 + 0.33 * (sin(t * 11 + CGFloat(p.c) * 1.9 + CGFloat(p.r) * 2.7) + 1) / 2
            cell(CGFloat(p.c), CGFloat(p.r), color.withAlphaComponent(a), 1)
            if p.r <= 0 {
                // Flames rising off the top.
                let rise = (t * 3 + CGFloat(p.c) * 0.37).truncatingRemainder(dividingBy: 1)
                let tall: CGFloat = workingHard && p.c % 2 == 0 ? 2.5 : 1.4
                cell(CGFloat(p.c), CGFloat(p.r) - rise * tall, color.withAlphaComponent(0.5 * (1 - rise)), 1)
            }
        }
        // Super mode: lightning crackles now and then.
        // Lightning crackles behind Clawd: a blue bolt and a yellow one. Now and then
        // while working; constantly when working hard.
        let period: CGFloat = workingHard ? 0.45 : 1.3
        guard t.truncatingRemainder(dividingBy: period) < 0.14 else { return }
        var seed = UInt64(Int(t / period)) &* 6364136223846793005 &+ 1442695040888963407
        func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 40) / CGFloat(1 << 24) }
        let colors = [NSColor(srgbRed: 0.45, green: 0.78, blue: 1, alpha: 0.95), NSColor(srgbRed: 1, green: 0.84, blue: 0.25, alpha: 0.95)]
        for color in colors {
            let bolt = NSBezierPath()
            var p = NSPoint(x: x + (-2 + rnd() * 18) * px, y: max(0, baseTop - 3))
            bolt.move(to: p)
            for _ in 0..<4 { p = NSPoint(x: p.x + (rnd() - 0.5) * 9, y: p.y + 4 + rnd() * 3); bolt.line(to: p) }
            bolt.lineWidth = workingHard ? 1.3 : 1
            color.setStroke()
            bolt.stroke()
        }
    }

    /// A glowing ball of energy: soft outer glow, bright rim, white core.
    private func drawEnergyBall(at c: NSPoint, scale: CGFloat, t: CGFloat) {
        let r = px * (1.3 + 0.35 * sin(t * 14)) * scale
        for (k, alpha) in [(2.4, 0.18), (1.6, 0.45), (1.0, 1.0)] as [(CGFloat, CGFloat)] {
            (k == 1.0 ? NSColor.white : aura).withAlphaComponent(alpha).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - r * k, y: c.y - r * k, width: 2 * r * k, height: 2 * r * k)).fill()
        }
    }

    /// The beam: a white core inside a wide glow, shooting to the edge of the strip.
    private func drawBeam(from startX: CGFloat, y: CGFloat, reach: CGFloat, alpha: CGFloat, t: CGFloat) {
        let end = facingLeft ? 0 : bounds.width
        let length = (end - startX) * reach
        let h: CGFloat = 5 + sin(t * 40)
        let minX = min(startX, startX + length), w = abs(length)
        aura.withAlphaComponent(0.45 * alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: minX, y: y - h, width: w, height: 2 * h), xRadius: h, yRadius: h).fill()
        NSColor.white.withAlphaComponent(0.95 * alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: minX, y: y - h * 0.35, width: w, height: h * 0.7), xRadius: h * 0.35, yRadius: h * 0.35).fill()
        drawEnergyBall(at: NSPoint(x: startX, y: y), scale: 1.3 * alpha, t: t)
    }

    private func drawProps(_ cell: (CGFloat, CGFloat, NSColor, CGFloat) -> Void, top: CGFloat, t: CGFloat) {
        let headRight = x + spriteWidth
        switch mood {
        case .researching:
            let b = sin(t * 3) * 0.5
            let ring: [Px] = [(15, -1), (16, -1), (14, 0), (17, 0), (14, 1), (17, 1), (15, 2), (16, 2)]
            for p in ring { cell(CGFloat(p.c), CGFloat(p.r) + b, paper, 1) }
            for p in [(15, 0), (16, 0), (15, 1), (16, 1)] {
                cell(CGFloat(p.0), CGFloat(p.1) + b, NSColor(srgbRed: 0.5, green: 0.78, blue: 0.94, alpha: 1), 1)
            }
            let wood = NSColor(srgbRed: 0.61, green: 0.42, blue: 0.29, alpha: 1)
            cell(14, 2 + b, wood, 1); cell(14, 3, wood, 1)

        case .running:
            // Charge, then fire a beam across the bar, then cool down.
            let q = t.truncatingRemainder(dividingBy: 2.6)
            if q < 0.8 {
                drawEnergyBall(at: NSPoint(x: gx(16.5), y: top + 3.5 * px), scale: 0.4 + q / 0.8, t: t)
            } else if q < 2.0 {
                let fade = q < 1.7 ? 1 : 1 - (q - 1.7) / 0.3
                let reach = min(1, (q - 0.8) / 0.15)
                drawBeam(from: gx(15.5), y: top + 3.5 * px, reach: reach, alpha: fade, t: t)
            }

        case .editing:
            // Punch flurry: fists jab forward at two heights, speed lines behind.
            let row: CGFloat = Int(t * 12) % 2 == 0 ? 3 : 4
            let reach = abs(sin(t * 24)) * 3
            cell(14 + reach, row, coral, 1); cell(15 + reach, row, coral, 1)
            for (k, r) in [2.0, 4.5, 6.5].enumerated() {
                let len = 2 + CGFloat((Int(t * 10) + k) % 3)
                paper.withAlphaComponent(0.35).setFill()
                let lx = facingLeft ? x + (14 + 1) * px : x - (len + 1) * px
                NSRect(x: lx, y: top + CGFloat(r) * px, width: len * px, height: 0.8).fill()
            }

        case .skills:
            // A magic wand held up, its star tip twinkling.
            let wobble = sin(t * 5) * 0.4
            let wand = NSBezierPath()
            wand.move(to: NSPoint(x: gx(14), y: top + 3.5 * px))
            wand.line(to: NSPoint(x: gx(18), y: top + (0.5 + wobble) * px))
            wand.lineWidth = 1.4
            NSColor(srgbRed: 0.55, green: 0.36, blue: 0.22, alpha: 1).setStroke()
            wand.stroke()
            let tip = NSPoint(x: gx(18), y: top + (0.5 + wobble) * px), r: CGFloat = Int(t * 6) % 2 == 0 ? 2.6 : 1.6
            gold.setFill()
            NSRect(x: tip.x - r, y: tip.y - 0.6, width: 2 * r, height: 1.2).fill()
            NSRect(x: tip.x - 0.6, y: tip.y - r, width: 1.2, height: 2 * r).fill()
            gold.setFill()
            for k in 0..<3 {
                let a = t * 1.6 + CGFloat(k) * 2.09
                let sx = x + (6.5 + cos(a) * 10) * px, sy = top + (3 + sin(a) * 4.5) * px
                if (Int(t * 4) + k) % 2 == 0 {
                    NSRect(x: sx - px * 1.5, y: sy - px / 2, width: px * 3, height: px).fill()
                    NSRect(x: sx - px / 2, y: sy - px * 1.5, width: px, height: px * 3).fill()
                } else {
                    NSRect(x: sx - px / 2, y: sy - px / 2, width: px, height: px).fill()
                }
            }

        case .thinking:
            // Charging an energy ball between the hands.
            drawEnergyBall(at: NSPoint(x: gx(16.5), y: top + 3.5 * px), scale: 0.7 + 0.25 * sin(t * 3), t: t)

        case .asking:
            let r = NSRect(x: headRight + 1, y: max(0, top - 4), width: 12, height: 12)
            NSColor.white.setFill()
            NSBezierPath(ovalIn: r).fill()
            let s = NSAttributedString(string: "?", attributes: [.font: NSFont.boldSystemFont(ofSize: 9), .foregroundColor: ink])
            s.draw(at: NSPoint(x: r.midX - s.size().width / 2, y: r.midY - s.size().height / 2))

        case .done:
            // Finish flag planted beside Clawd (there's no room above it on the bar).
            for r in -1...8 { cell(15, CGFloat(r), .white, 1) }
            for i in 0..<3 { for j in 0..<2 {
                cell(CGFloat(16 + i), CGFloat(-1 + j), (i + j) % 2 == 0 ? .white : ink, 1)
            } }

        case .sleeping:
            for k in 0..<3 {
                let ph = (t * 0.45 + CGFloat(k) / 3).truncatingRemainder(dividingBy: 1)
                let s = px * (0.5 + ph * 0.6)
                let zx = headRight + (ph * 5 - 1) * px, zy = max(0, top - (1 + ph * 6) * px)
                paper.withAlphaComponent(1 - ph).setFill()
                NSRect(x: zx, y: zy, width: 3 * s, height: s).fill()
                NSRect(x: zx + s, y: zy + s, width: s, height: s).fill()
                NSRect(x: zx, y: zy + 2 * s, width: 3 * s, height: s).fill()
            }

        case .compacting:
            let q = (sin(t * 4) + 1) / 2
            NSColor(white: 0.6, alpha: 1).setFill()
            let mid = top + 3 * px
            for (dx, dy) in [(0, 1), (1, 0), (1, 2)] as [(CGFloat, CGFloat)] {
                NSRect(x: x - (3 - dx + q) * px, y: mid + (dy - 1) * px, width: px, height: px).fill()
                NSRect(x: headRight + (2 - dx + q) * px, y: mid + (dy - 1) * px, width: px, height: px).fill()
            }

        default:
            break
        }
    }

    // MARK: Everyday props

    private static let heartPx: [Px] = [(1, 0), (2, 0), (4, 0), (5, 0), (0, 1), (1, 1), (2, 1), (3, 1), (4, 1), (5, 1),
        (6, 1), (0, 2), (1, 2), (2, 2), (3, 2), (4, 2), (5, 2), (6, 2), (1, 3), (2, 3), (3, 3), (4, 3), (5, 3),
        (2, 4), (3, 4), (4, 4), (3, 5)]

    private func drawHeart(at p: NSPoint, color: NSColor) {
        color.setFill()
        for h in Self.heartPx { NSRect(x: p.x + CGFloat(h.c), y: max(0, p.y) + CGFloat(h.r), width: 1, height: 1).fill() }
    }

    /// Control Strip size: just a tiny badge for the moods that need attention.
    private func drawBadge(top: CGFloat) {
        let bx = x + spriteWidth + 2, by = max(1, top - 3)
        switch mood {
        case .asking:
            NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: bx, y: by, width: 11, height: 11)).fill()
            let s = NSAttributedString(string: "?", attributes: [.font: NSFont.boldSystemFont(ofSize: 8), .foregroundColor: ink])
            s.draw(at: NSPoint(x: bx + 5.5 - s.size().width / 2, y: by + 5.5 - s.size().height / 2))
        case .done: leaf.setFill(); NSBezierPath(ovalIn: NSRect(x: bx, y: by, width: 9, height: 9)).fill()
        case .meeting, .lowBattery: red.setFill(); NSBezierPath(ovalIn: NSRect(x: bx + 1, y: by + 1, width: 7, height: 7)).fill()
        case .focus:
            red.setFill(); NSRect(x: bx, y: by + 9 * (1 - focusLeft), width: 7, height: 9 * focusLeft).fill()
        default:
            // Usage: the 5-hour %, centred beside Clawd.
            guard let p = stripPercent else { break }
            let s = NSAttributedString(string: p.text, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold), .foregroundColor: p.color])
            s.draw(at: NSPoint(x: x + spriteWidth + 3, y: (bounds.height - s.size().height) / 2))
        }
    }

    // MARK: Cast (everyday characters)

    static let castMoods: Set<Mood> = [.watching, .night, .spreadsheet, .mailing, .chatting, .meeting,
                                       .lowBattery, .charging, .hot, .focus, .focusBreak,
                                       .calling, .building, .posing, .wearing]

    /// Draws a sprite; `rows` swaps in animated rows, `recolor` overrides palette letters.
    private func paint(_ s: Sprite, rows: [String]? = nil, x: CGFloat, top: CGFloat,
                       recolor: [Character: NSColor] = [:]) {
        let cell = cellPainter(x: x, top: top, pxX: px, pxY: px, left: false)
        for (r, line) in (rows ?? s.rows).enumerated() {
            for (c, ch) in line.enumerated() where ch != "." {
                guard let color = recolor[ch] ?? s.palette[ch] else { continue }
                cell(CGFloat(c), CGFloat(r), color, 1)
            }
        }
    }

    /// Bolt plugs in: a pixel charger rises and clicks into its side port (spark, flash,
    /// blue and yellow lightning), the chest cells fill one by one inside a growing green
    /// glow, then Bolt spins, hops, bursts into stars and shows the battery %. About 4 s.
    private func drawCharging(t: CGFloat) {
        let connect: CGFloat = 0.9, cellDur: CGFloat = 0.55
        let fullAt = connect + 0.3 + 4 * cellDur, spinEnd = fullAt + 0.7
        let cells = t < connect + 0.3 ? 0 : min(4, Int((t - connect - 0.3) / cellDur) + 1)
        let full = t >= fullAt
        let spinning = t > fullAt && t < spinEnd
        let hop = spinning ? sin((t - fullAt) / (spinEnd - fullAt) * .pi) * 4 : 0
        let flip = spinning && Int((t - fullAt) / 0.12) % 2 == 1
        let bx = x + 2, y = baseTop - hop
        let portX = bx + 24, portY = baseTop + 10
        func R(_ rx: CGFloat, _ ry: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
            c.setFill(); NSRect(x: rx.rounded(), y: ry.rounded(), width: w, height: h).fill()
        }
        let green = NSColor(srgbRed: 0.59, green: 0.77, blue: 0.35, alpha: 1)
        let blue = NSColor(srgbRed: 0.45, green: 0.78, blue: 1, alpha: 1)
        let yellow = NSColor(srgbRed: 1, green: 0.83, blue: 0.25, alpha: 1)

        // Flash as the plug clicks in.
        if t > connect && t < connect + 0.08 { NSColor(srgbRed: 1, green: 0.94, blue: 0.7, alpha: 0.35).setFill(); bounds.fill() }
        // Green glow, brighter with every cell.
        if cells > 0 {
            let glow = CGFloat(cells) / 4
            for k in stride(from: 3, through: 1, by: -1) {
                let kk = CGFloat(k)
                green.withAlphaComponent(0.07 * glow * (4 - kk) * (0.8 + 0.2 * sin(t * 10))).setFill()
                NSBezierPath(ovalIn: NSRect(x: bx - kk * 3, y: y - kk * 2, width: 24 + kk * 6, height: 18 + kk * 4)).fill()
            }
        }
        // Lightning: on connect, now and then while filling, and when full.
        if (t > connect && t < connect + 0.5) || (cells > 0 && !full && Int(t * 6) % 5 == 0) || (t > fullAt && t < fullAt + 0.4) {
            let sd = UInt64(Int(t * 12))
            lightning(from: NSPoint(x: bx + 4, y: y - 2), color: blue, seed: sd &* 7 &+ 1)
            lightning(from: NSPoint(x: bx + 18, y: y - 2), color: yellow, seed: sd &* 13 &+ 5)
        }
        // Bolt: cells fill, antenna blinks green, ^^ eyes when full.
        var rows = Cast.bolt.rows
        rows[7] = "XX.X" + String((0..<4).map { $0 < cells ? Character("G") : Character("S") }) + "X.XX"
        if full {
            rows[3] = Cast.setting(rows[3], [3, 8], to: "E")
            rows[4] = Cast.setting(Cast.setting(rows[4], [3, 8], to: "S"), [2, 4, 7, 9], to: "E")
        }
        let antenna = t > connect
            ? (sin(t * 8) > 0 ? NSColor(srgbRed: 0.71, green: 0.94, blue: 0.48, alpha: 1) : NSColor(srgbRed: 0.29, green: 0.48, blue: 0.16, alpha: 1))
            : (Cast.bolt.palette["A"] ?? red)
        Cast.paint(Cast.bolt, rows: rows, x: bx, top: y, px: px, flip: flip, recolor: ["A": antenna])
        R(portX, portY - hop, 2, 4, NSColor(white: 0.24, alpha: 1))   // side port

        // The charger rises from below, cable swaying, and clicks in.
        let ease = 1 - pow(1 - min(1, t / connect), 3)
        let plugY = bounds.height + 8 - (bounds.height + 8 - portY) * ease, plugX = portX + 2
        let cable = NSColor(white: 0.92, alpha: 1), shade = NSColor(srgbRed: 0.67, green: 0.7, blue: 0.74, alpha: 1)
        var yy = (plugY + 5).rounded()
        while yy < bounds.height {
            let sway = (sin(yy * 0.5 + t * 2) * 0.6 * (1 - ease * 0.7)).rounded()
            R(plugX + 6 + sway, yy, 2, 1, cable); R(plugX + 7 + sway, yy, 1, 1, shade)
            yy += 1
        }
        R(plugX + 2, plugY + 1, 6, 4, NSColor(srgbRed: 0.81, green: 0.84, blue: 0.86, alpha: 1))
        R(plugX + 2, plugY + 1, 6, 1, .white); R(plugX + 3, plugY + 5, 4, 1, shade)
        R(plugX, plugY + 1.5, 2, 1, gold); R(plugX, plugY + 3.5, 2, 1, gold)
        if t >= connect { R(plugX + 4, plugY + 2, 2, 2, sin(t * 6) > 0 ? green : NSColor(srgbRed: 0.18, green: 0.29, blue: 0.1, alpha: 1)) }

        // Spark burst at the port.
        if t > connect && t < connect + 0.45 {
            let k = (t - connect) / 0.45
            for i in 0..<8 {
                let a = CGFloat(i) * 0.785
                R(portX + 1 + cos(a) * (2 + k * 9), portY + 2 + sin(a) * (2 + k * 7), 2, 2, yellow.withAlphaComponent(1 - k))
            }
        }
        // "+" floating up while filling.
        if cells > 0 && !full {
            for i in 0..<3 {
                let ph = (t * 1.3 + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
                let px0 = bx + 2 + CGFloat(i) * 8, py0 = y - 3 - ph * 6
                R(px0, py0 + 1, 3, 1, green.withAlphaComponent(1 - ph)); R(px0 + 1, py0, 1, 3, green.withAlphaComponent(1 - ph))
            }
        }
        // Star burst when full.
        if t > fullAt && t < fullAt + 0.8 {
            let k = (t - fullAt) / 0.8
            for i in 0..<10 {
                let a = CGFloat(i) * 0.628
                let cx = bx + 12 + cos(a) * (4 + k * 16), cy = y + 9 + sin(a) * (3 + k * 10)
                let c = (i % 2 == 0 ? blue : yellow).withAlphaComponent(1 - k)
                R(cx - 1, cy, 3, 1, c); R(cx, cy - 1, 1, 3, c)
            }
        }
        // Then the real battery %.
        if full, t < fullAt + 2.2, let b = batteryPercent {
            let s = NSAttributedString(string: "\(b)%", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold), .foregroundColor: green])
            s.draw(at: NSPoint(x: portX + 13, y: (bounds.height - s.size().height) / 2))
        }
    }

    /// A short jagged bolt going down from `p`, the same shape for the same seed.
    private func lightning(from p: NSPoint, color: NSColor, seed: UInt64) {
        var s = seed
        func rnd() -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(s >> 40) / CGFloat(1 << 24) }
        let path = NSBezierPath()
        var q = p
        path.move(to: q)
        for _ in 0..<4 { q = NSPoint(x: q.x + (rnd() - 0.5) * 10, y: q.y + 3 + rnd() * 3); path.line(to: q) }
        path.lineWidth = 1.2
        color.setStroke()
        path.stroke()
    }

    /// The plain character for a cast mood (minimal mode).
    static func castSprite(_ m: Mood) -> Sprite {
        switch m {
        case .night: return Cast.mochiAsleep
        case .spreadsheet: return Cast.hoot
        case .mailing: return Cast.pip
        case .chatting, .meeting: return Cast.kiki
        case .lowBattery, .charging, .hot: return Cast.bolt
        case .focus, .focusBreak, .calling: return Cast.bao
        case .building: return Cast.rivet
        case .posing: return Cast.flo
        case .wearing: return Cast.mimi
        default: return Cast.mochi
        }
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    private static let teamsPurple = rgb(0.36, 0.37, 0.78)

    /// Teams: Bao in a headset; sound bars while talking, a hand goes up now and then,
    /// a laptop with the call's video tiles (the one speaking lights up).
    private func drawCalling(t: CGFloat, top: CGFloat, blink: Bool) {
        let bob = sin(t * 2) * 0.4
        let cell = cellPainter(x: x, top: top + bob, pxX: px, pxY: px, left: false)
        paint(Cast.bao, x: x, top: top + bob, recolor: blink ? ["W": Cast.bao.palette["X"]!] : [:])
        let band = NSColor(white: 0.62, alpha: 1), cup = NSColor(white: 0.3, alpha: 1)
        for c in 2...9 { cell(CGFloat(c), -1, band, 1) }
        cell(1, 0, band, 1); cell(10, 0, band, 1)
        for r in 1...3 { cell(0, CGFloat(r), cup, 1); cell(11, CGFloat(r), cup, 1) }
        cell(12, 4, band, 1); cell(12, 5, band, 1); cell(11, 6, Self.teamsPurple, 1)
        let talking = t.truncatingRemainder(dividingBy: 4) < 2.4
        if talking {
            for i in 0..<3 {
                let h = 1 + Int((sin(t * 9 + CGFloat(i) * 1.7) + 1) * 1.5)
                for r in 0..<h { cell(14 + CGFloat(i) * 1.5, 7 - CGFloat(r), Self.teamsPurple, 1) }
            }
        }
        if t.truncatingRemainder(dividingBy: 8) > 5.5 {          // raise hand
            let hand = NSColor(srgbRed: 1, green: 0.82, blue: 0.4, alpha: 1)
            for r in -2...2 { cell(13, CGFloat(r), hand, 1) }
            for c in 12...14 { cell(CGFloat(c), -3, hand, 1) }
        }
        // Laptop with three video tiles.
        let lap = cellPainter(x: x, top: top, pxX: px, pxY: px, left: false)
        let frame = NSColor(white: 0.32, alpha: 1)
        for c in 19...30 { for r in 1...7 { lap(CGFloat(c), CGFloat(r), frame, 1) } }
        let speaking = Int(t / 1.2) % 3
        let tiles = [Self.teamsPurple, Self.rgb(0.59, 0.77, 0.35), Self.rgb(0.88, 0.5, 0.36)]
        for (i, color) in tiles.enumerated() {
            let c0 = 21 + i * 3
            for c in c0...(c0 + 1) { for r in 2...5 { lap(CGFloat(c), CGFloat(r), color.withAlphaComponent(i == speaking ? 1 : 0.55), 1) } }
        }
        for c in 18...31 { lap(CGFloat(c), 8, NSColor(white: 0.7, alpha: 1), 1) }
    }

    /// Settings: a construction crew. Rivet hammers (sparks fly), Brick turns a big gear
    /// with a wrench, a crane hook sways, a traffic cone stands by.
    private func drawBuilding(t: CGFloat, top: CGFloat) {
        let cell = cellPainter(x: x, top: top, pxX: px, pxY: px, left: false)
        let steel = NSColor(white: 0.62, alpha: 1), wood = Self.rgb(0.54, 0.35, 0.17)
        let yellow = Self.rgb(1, 0.78, 0.24), orange = Self.rgb(1, 0.48, 0.1)
        paint(Cast.rivet, x: x, top: top)
        // Hammer: up, then down on the bolt with sparks.
        let swing = t * 3.2
        let down = swing.truncatingRemainder(dividingBy: 2) >= 1
        if down {
            for c in 11...14 { cell(CGFloat(c), 6, wood, 1) }
            for r in 5...7 { cell(15, CGFloat(r), steel, 1) }
            let since = swing.truncatingRemainder(dividingBy: 1)
            if since < 0.5 {
                for k in 0..<4 {
                    let a = CGFloat(k) * 0.9 + 0.3, d = 1 + since * 5
                    cell(16 + cos(a) * d, 7 - sin(a) * d, (k % 2 == 0 ? yellow : orange).withAlphaComponent(1 - since * 2), 1)
                }
            }
        } else {
            for r in 3...6 { cell(11, CGFloat(r), wood, 1) }
            for c in 10...12 { cell(CGFloat(c), 2, steel, 1) }
        }
        for c in 15...17 { cell(CGFloat(c), 8, NSColor(white: 0.45, alpha: 1), 1) }
        // The big gear, turning.
        let gx = x + 23 * px, gy = top + 4.5 * px
        NSColor(srgbRed: 0.72, green: 0.75, blue: 0.8, alpha: 1).setFill()
        for k in 0..<8 {
            let a = t * 1.2 + CGFloat(k) * .pi / 4
            let tooth = NSBezierPath(rect: NSRect(x: -1.6, y: -9, width: 3.2, height: 4))
            var tr = AffineTransform(translationByX: gx, byY: gy)
            tr.rotate(byRadians: a)
            tooth.transform(using: tr)
            tooth.fill()
        }
        NSBezierPath(ovalIn: NSRect(x: gx - 6, y: gy - 6, width: 12, height: 12)).fill()
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: gx - 2, y: gy - 2, width: 4, height: 4)).fill()
        // Brick pushes the wrench against the gear.
        let push = sin(t * 2.4) * 0.5
        Cast.paint(Cast.brick, x: x + (30 + push) * px, top: top, px: px, flip: true)
        for c in 27...29 { cell(CGFloat(c) + push, 6, steel, 1) }
        cell(27 + push, 5, steel, 1)
        // Crane arm and swaying hook.
        for c in 36...46 { cell(CGFloat(c), -2, yellow, 1) }
        let sway = sin(t * 1.5) * 0.8
        for r in -1...2 { cell(42 + sway, CGFloat(r), NSColor(white: 0.5, alpha: 1), 1) }
        cell(42 + sway, 3, steel, 1); cell(43 + sway, 4, steel, 1); cell(41 + sway, 4, steel, 1)
        // Traffic cone.
        for r in 5...8 { let w = r - 4; for c in (47 - w / 2)...(47 + w / 2) {
            cell(CGFloat(c), CGFloat(r), r == 7 ? .white : orange, 1)
        } }
    }

    /// Instagram: Flo the flamingo poses with a camera; the flash pops, hearts float
    /// up, and a story ring fills.
    private func drawPosing(t: CGFloat, top: CGFloat) {
        let cell = cellPainter(x: x, top: top, pxX: px, pxY: px, left: false)
        let pink = Self.rgb(1, 0.44, 0.66)
        paint(Cast.flo, x: x, top: top)
        if t.truncatingRemainder(dividingBy: 6) >= 3 { cell(6, 8, Cast.flo.palette["D"]!, 1) }  // both legs down
        let body = NSColor(white: 0.2, alpha: 1)
        for c in 9...14 { for r in 4...7 { cell(CGFloat(c), CGFloat(r), body, 1) } }
        cell(10, 3, body, 1); cell(11, 3, body, 1)
        Self.rgb(0.5, 0.78, 0.94).setFill()
        NSBezierPath(ovalIn: NSRect(x: x + 10.6 * px, y: top + 4.6 * px, width: 2.8 * px, height: 2.8 * px)).fill()
        let f = t.truncatingRemainder(dividingBy: 3)
        if f < 0.3 {
            NSColor.white.withAlphaComponent(1 - f / 0.3).setFill()
            NSBezierPath(ovalIn: NSRect(x: x + 13 * px, y: top + 1 * px, width: 3.5 * px, height: 3 * px)).fill()
        }
        let heart = Self.rgb(1, 0.3, 0.43)
        for k in 0..<3 {
            let p = (t * 0.5 + CGFloat(k) / 3).truncatingRemainder(dividingBy: 1)
            let hx = 17 + CGFloat(k) * 6 + sin(t * 2 + CGFloat(k)) * 0.8, hy = 8 - p * 10
            let h = heart.withAlphaComponent(1 - p)
            for (dc, dr) in [(0, 0), (1, 0), (3, 0), (4, 0), (0, 1), (1, 1), (2, 1), (3, 1), (4, 1), (1, 2), (2, 2), (3, 2), (2, 3)] { cell(hx + CGFloat(dc), hy + CGFloat(dr), h, 1) }
        }
        // Story ring: pink circle, a gold arc filling.
        let cx = x + 39 * px, cy = top + 4 * px, r: CGFloat = 7
        let ring = NSBezierPath(ovalIn: NSRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
        ring.lineWidth = 1.5; pink.setStroke(); ring.stroke()
        let arc = NSBezierPath()
        let end = 90 - t.truncatingRemainder(dividingBy: 2) / 2 * 360
        arc.appendArc(withCenter: NSPoint(x: cx, y: cy), radius: r, startAngle: 90, endAngle: end, clockwise: true)
        arc.lineWidth = 1.5; Self.rgb(1, 0.82, 0.25).setStroke(); arc.stroke()
        pink.withAlphaComponent(0.8).setFill()
        NSBezierPath(ovalIn: NSRect(x: cx - 3.5, y: cy - 3.5, width: 7, height: 7)).fill()
    }

    /// Any app: Mimi the chameleon turns the colors of the app's logo and holds it up on a sign.
    private func drawWearing(t: CGFloat, top: CGFloat, blink: Bool) {
        let cell = cellPainter(x: x, top: top, pxX: px, pxY: px, left: false)
        let base = (Cast.mimi.palette["G"]!, Cast.mimi.palette["S"]!)
        let goal = logoPixels.map { ($0.body, $0.stripe) } ?? base
        let from = fromColors ?? base
        let k = CGFloat(min(1, (CACurrentMediaTime() - logoAt) / 0.8))
        func mix(_ a: NSColor, _ b: NSColor) -> NSColor { a.usingColorSpace(.sRGB)?.blended(withFraction: k, of: b) ?? b }
        let body = mix(from.0, goal.0), stripe = mix(from.1, goal.1)
        var recolor: [Character: NSColor] = ["G": body, "T": body, "S": stripe]
        if blink { recolor["E"] = body; recolor["W"] = body }
        let bob = sin(t * 1.6) * 0.4
        paint(Cast.mimi, x: x, top: top + 2 * px + bob, recolor: recolor)
        if t.truncatingRemainder(dividingBy: 4) > 3.5 {          // tongue flick
            for c in -1...0 { cell(CGFloat(c), 5 + bob / px, NSColor(srgbRed: 1, green: 0.44, blue: 0.57, alpha: 1), 1) }
        }
        // The sign: a post and a dark board with the logo, 10×10.
        for r in 2...9 { cell(15, CGFloat(r), NSColor(srgbRed: 0.54, green: 0.35, blue: 0.17, alpha: 1), 1) }
        let n = Logo.size
        for c in 16...(17 + n) { for r in -1...(n) { cell(CGFloat(c), CGFloat(r), NSColor(white: 0.17, alpha: 1), 1) } }
        if let cells = logoPixels?.cells {
            let pop = min(1, k * 1.4)                           // the new logo pops in
            let lp = cellPainter(x: x + (17 + CGFloat(n) / 2 * (1 - pop)) * px, top: top + (CGFloat(n) / 2 * (1 - pop)) * px,
                                 pxX: px * pop, pxY: px * pop, left: false)
            for (r, row) in cells.enumerated() { for (c, color) in row.enumerated() {
                if let color = color { lp(CGFloat(c), CGFloat(r), color, 1) }
            } }
        }
        // Sparkles in the logo's color.
        for i in 0..<3 {
            let a = t * 2 + CGFloat(i) * 2.1
            cell(32 + cos(a) * 2.5, 4 + sin(a) * 2.5, body, 0.75)
        }
    }

    private func drawCast(t: CGFloat) {
        let top = baseTop + 9 * px * 0.12 * slapRecoil.squash + idleDY
        let cell = cellPainter(x: x, top: top, pxX: px, pxY: px, left: false)
        let blink = t.truncatingRemainder(dividingBy: 3.2) < 0.14
        let white = NSColor(white: 0.98, alpha: 1)

        switch mood {
        case .watching:
            // Mochi: eyes follow the action, tail swishes, popcorn now and then.
            var rows = Cast.mochi.rows
            let look = Int(sin(t * 1.3).rounded())
            rows[3] = Cast.setting(rows[3].replacingOccurrences(of: "E", with: "X"), blink ? [] : [3 + look, 8 + look], to: "E")
            paint(Cast.mochi, rows: rows, x: x, top: top)
            let tail = Int(t * 2) % 2 == 0 ? [(10, 7), (11, 6), (11, 5)] : [(10, 7), (11, 7), (12, 6)]
            for (c, r) in tail { cell(CGFloat(c), CGFloat(r), Cast.mochi.palette["D"]!, 1) }
            for c in 13...16 { for r in 4...8 { cell(CGFloat(c), CGFloat(r), c % 2 == 0 ? red : .white, 1) } }
            for c in 13...16 { cell(CGFloat(c), c % 2 == 0 ? 3 : 3.5, white, 1) }
            let q = t.truncatingRemainder(dividingBy: 2.4)
            if q < 0.6 { let k = q / 0.6; cell(14.5 - k * 9, 3 - sin(k * .pi) * 3, white, 1) }

        case .night:
            // Mochi curled up asleep under the moon.
            paint(Cast.mochiAsleep, x: x, top: top + 3 * px + sin(t * 1.4) * 0.4)
            let moon = NSColor(srgbRed: 0.95, green: 0.89, blue: 0.65, alpha: 1)
            for (c, r) in [(17, -1), (18, -1), (16, 0), (16, 1), (16, 2), (17, 3), (18, 3)] { cell(CGFloat(c), CGFloat(r), moon, 1) }
            for k in 0..<3 {
                let ph = (t * 0.45 + CGFloat(k) / 3).truncatingRemainder(dividingBy: 1)
                let s = px * (0.5 + ph * 0.6)
                let zx = x + (13 + ph * 4) * px, zy = max(0, top + (4 - ph * 5) * px)
                paper.withAlphaComponent(1 - ph).setFill()
                NSRect(x: zx, y: zy, width: 3 * s, height: s).fill()
                NSRect(x: zx + s, y: zy + s, width: s, height: s).fill()
                NSRect(x: zx, y: zy + 2 * s, width: 3 * s, height: s).fill()
            }

        case .spreadsheet:
            // Hoot: blinks, tilts its head, cells light up as it scans.
            var rows = Cast.hoot.rows
            if blink { for r in 2...4 { rows[r] = rows[r].replacingOccurrences(of: "W", with: "X").replacingOccurrences(of: "E", with: "X") } }
            let tilt: CGFloat = Int(t / 2.5) % 2 == 1 ? 1 : 0
            paint(Cast.hoot, rows: rows, x: x + tilt, top: top + sin(t * 2) * 0.5)
            for a in 0..<4 { for b in 0..<4 {
                let lit = Int(t * 3) % 16 == b * 4 + a
                let color: NSColor = b == 0 ? NSColor(srgbRed: 0.13, green: 0.45, blue: 0.29, alpha: 1)
                    : lit ? NSColor(srgbRed: 0.5, green: 0.86, blue: 0.5, alpha: 1) : NSColor(white: 0.85, alpha: 1)
                cell(14 + CGFloat(a) * 1.5, 1 + CGFloat(b) * 1.5, color, 1)
            } }

        case .mailing:
            // Pip: every 3 s an envelope flies in; Pip flaps and catches it.
            let q = t.truncatingRemainder(dividingBy: 3)
            let flying = q < 0.7
            var rows = Cast.pip.rows
            if flying {
                let up = Int(t * 8) % 2 == 0
                rows[5] = up ? Cast.pipWingUp : Cast.pipWingDown
                rows[6] = up ? Cast.pipWingDown : Cast.pipWingUp
            }
            let hop = flying ? -sin(q / 0.7 * .pi) * 3 : 0
            paint(Cast.pip, rows: rows, x: x, top: top + hop)
            let off = max(0, 1 - q / 0.7) * 30
            for c in 13...17 { for r in 3...6 { cell(CGFloat(c) + off, CGFloat(r), .white, 1) } }
            for (c, r) in [(13, 3), (14, 4), (15, 5), (16, 4), (17, 3)] { cell(CGFloat(c) + off, CGFloat(r), NSColor(white: 0.55, alpha: 1), 1) }

        case .chatting, .meeting:
            // Kiki: head bobs, beak moves; typing bubble in chats, headset on calls.
            let bob: CGFloat = Int(t * 4) % 2 == 0 ? 0 : -1
            var rows = Cast.kiki.rows
            if Int(t * 6) % 2 == 1 { rows[3] = Cast.setting(rows[3], [9], to: ".") }
            let k = cellPainter(x: x, top: top + bob, pxX: px, pxY: px, left: false)
            paint(Cast.kiki, rows: rows, x: x, top: top + bob, recolor: blink ? ["E": Cast.kiki.palette["X"]!] : [:])
            if mood == .chatting {
                let green = Cast.kiki.palette["X"]!
                for c in 12...18 { for r in -1...1 { k(CGFloat(c), CGFloat(r), green, 1) } }
                k(12, 2, green, 1)
                for i in 0..<3 {
                    let on = Int(t * 3) % 3 == i
                    k(CGFloat(13 + i * 2), on ? -0.4 : 0, on ? .white : NSColor(white: 0.75, alpha: 1), 1)
                }
            } else {
                let band = NSColor(white: 0.75, alpha: 1)
                for c in 2...7 { k(CGFloat(c), -1, band, 1) }
                k(1, 1, NSColor(white: 0.35, alpha: 1), 1); k(1, 2, NSColor(white: 0.35, alpha: 1), 1)
                k(8, 1, NSColor(white: 0.35, alpha: 1), 1); k(9, 3, band, 1); k(10, 4, band, 1)
                (Int(t * 1.5) % 2 == 0 ? red : red.withAlphaComponent(0.3)).setFill()
                NSBezierPath(ovalIn: NSRect(x: x + 13 * px, y: top + 2, width: 6, height: 6)).fill()
            }

        case .calling:
            drawCalling(t: t, top: top, blink: blink)
        case .building:
            drawBuilding(t: t, top: top)
        case .posing:
            drawPosing(t: t, top: top)
        case .wearing:
            drawWearing(t: t, top: top, blink: blink)

        case .charging:
            drawCharging(t: t)

        case .lowBattery, .hot:
            // Bolt: chest meter shows the battery; >< eyes, jitter and a fan when hot.
            var rows = Cast.bolt.rows
            var recolor: [Character: NSColor] = [:]
            let meter: [Character]
            switch mood {
            case .lowBattery:
                meter = []
                if Int(t * 2) % 2 == 0 { rows[7] = "XX.XHSSSX.XX"; recolor["H"] = red }   // last cell blinks red
                recolor["A"] = Int(t * 2) % 2 == 0 ? red : red.withAlphaComponent(0.3)
            case .charging:
                let n = Int(t * 2.5) % 5
                meter = (0..<4).map { $0 < n ? "G" : "S" }
            default:
                meter = ["H", "H", "H", "H"]
                rows[4] = ".XSHSSSSHSX."
            }
            if mood != .lowBattery { rows[7] = "XX.X" + String(meter) + "X.XX" }
            let jitter: CGFloat = mood == .hot && Int(t * 10) % 2 == 1 ? 0.5 : 0
            let wiggle: CGFloat = mood == .charging ? sin(t * 14) * 0.6 : 0
            paint(Cast.bolt, rows: rows, x: x + jitter + wiggle, top: top + (mood == .lowBattery ? 1 : 0), recolor: recolor)
            if mood == .hot {
                let cx = x + 15 * px, cy = top + 4 * px
                NSColor(white: 0.75, alpha: 1).setFill()
                for k in 0..<3 {
                    let a = t * 14 + CGFloat(k) * 2.09
                    let blade = NSBezierPath(ovalIn: NSRect(x: -3.2, y: -1.4, width: 6.4, height: 2.8))
                    var tr = AffineTransform(translationByX: cx + cos(a) * 3, byY: cy + sin(a) * 3)
                    tr.rotate(byRadians: a)
                    blade.transform(using: tr)
                    blade.fill()
                }
            }

        case .focus, .focusBreak:
            // Bao: a tomato timer drains during focus; chai with steam on the break.
            paint(Cast.bao, x: x, top: top + sin(t * 1.5) * 0.4, recolor: blink ? ["W": Cast.bao.palette["X"]!] : [:])
            if mood == .focus {
                let h = Int((focusLeft * 4).rounded(.up))
                for c in 13...16 { for r in 3...6 {
                    cell(CGFloat(c), CGFloat(r), (6 - r) < h ? red : NSColor(srgbRed: 0.32, green: 0.1, blue: 0.08, alpha: 1), 1)
                } }
                cell(14, 2, leaf, 1); cell(15, 2, leaf, 1)
            } else {
                let cup = NSColor(srgbRed: 0.95, green: 0.94, blue: 0.91, alpha: 1)
                for c in 13...16 { for r in 4...7 {
                    cell(CGFloat(c), CGFloat(r), r == 4 ? NSColor(srgbRed: 0.79, green: 0.55, blue: 0.32, alpha: 1) : cup, 1)
                } }
                cell(17, 5, cup, 1); cell(17, 6, cup, 1)
                let sway = sin(t * 3) * 0.5
                cell(14 + sway, 2.5, NSColor(white: 0.8, alpha: 1), 1); cell(15 - sway, 1.2, NSColor(white: 0.8, alpha: 1), 1)
            }

        default:
            break
        }
    }
}
