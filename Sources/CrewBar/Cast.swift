import AppKit

/// A pixel sprite: rows drawn top-down, "." is empty, any other letter is a
/// colour from `palette`.
struct Sprite {
    let rows: [String]
    let palette: [Character: NSColor]
    /// Smooth vector art drawn in place of the pixels (everyone but Clawd).
    var art: ((ArtState) -> Void)? = nil
}

/// The everyday cast. The grids set each character's size and place; the drawing itself
/// is the smooth vector art in CastArt (Clawd alone stays pixel, as Claude Code's own).
///
///   Mochi the cat     video (watching), late night (curled up)
///   Benny the beaver  Excel, Sheets
///   Pip the puffin    Outlook, Gmail
///   Kiki the parrot   WhatsApp, meetings (headset)
///   Zip the firefly   low battery, charging, hot CPU
///   Bao the panda     focus timer, chai break
enum Cast {
    private static func c(_ hex: String) -> NSColor { NSColor(hex: hex) ?? .white }
    static let ink = c("#141414")

    static let mochi = Sprite(rows: [
        ".X........X...",
        ".XX......XX...",
        ".XXXXXXXXXX...",
        ".XXEXXXXEXX...",
        ".XXXXPPXXXX...",
        "..XXXXXXXX....",
        "..XXXXXXXX....",
        "..XXDXXDXX....",
        "..XX.XX.XX....",
    ], palette: ["X": c("#d8d2ca"), "D": c("#9c948a"), "E": ink, "P": c("#f0a3a8")], art: CastArt.mochi)

    static let mochiAsleep = Sprite(rows: [
        "..X......X....",
        "..XXXXXXXXXX..",
        ".XXEEXXXEEXXX.",
        ".XXXXXPXXXXXXD",
        ".XXXXXXXXXXXXD",
        "..XXXXXXXXXXD.",
    ], palette: ["X": c("#d8d2ca"), "D": c("#9c948a"), "E": ink, "P": c("#f0a3a8")], art: CastArt.mochiAsleep)

    static let hoot = Sprite(rows: [
        ".X........X.",
        "XXXXXXXXXXXX",
        "XWWWXXXXWWWX",
        "XWEWXXXXWEWX",
        "XWWWXBBXWWWX",
        ".XXXXBBXXXX.",
        ".XLLLLLLLLX.",
        ".XLLLLLLLLX.",
        "..OO....OO..",
    ], palette: ["X": c("#3b8f5a"), "W": c("#f4f4f4"), "E": ink, "B": c("#f0a640"),
                 "L": c("#a8d5b5"), "O": c("#f0a640")], art: CastArt.benny)

    static let pip = Sprite(rows: [
        "....XXX.....",
        "...XXXXX....",
        "..XXEXXXBB..",
        "..XXXXXX....",
        ".XXXXXXXX...",
        "XXWWXXXXXX..",
        "XWWWWXXXXX..",
        ".XXXXXXXX...",
        "...O..O.....",
    ], palette: ["X": c("#3c7fd9"), "W": c("#9cc3f5"), "E": ink, "B": c("#f0a640"), "O": c("#f0a640")], art: CastArt.pip)
    /// Wing rows 5 and 6 while flapping.
    static let pipWingUp = "XWWWWWXXXX.."
    static let pipWingDown = "..WWWXXXXX.."

    static let kiki = Sprite(rows: [
        "...XXXX.....",
        "..XXXXXX....",
        "..XWEXXXYY..",
        "..XXXXXXYY..",
        "..XXXXXXX...",
        ".RXXXXXXXX..",
        ".RXXXXXXXX..",
        "..XXXXXXX...",
        "...TT.TT....",
    ], palette: ["X": c("#25b864"), "Y": c("#ffd166"), "E": ink, "W": c("#ffffff"),
                 "R": c("#e24b4a"), "T": c("#1d7a45")], art: CastArt.kiki)

    static let bolt = Sprite(rows: [
        ".....A......",
        ".....X......",
        ".XXXXXXXXXX.",
        ".XSSSSSSSSX.",
        ".XSESSSSESX.",
        ".XSSSMMSSSX.",
        ".XXXXXXXXXX.",
        "XX.XSSSSX.XX",
        "...XX..XX...",
    ], palette: ["X": c("#b8c0cc"), "S": c("#1e2a33"), "E": c("#6fe3ff"), "A": c("#e24b4a"),
                 "M": c("#6fe3ff"), "G": c("#97c459"), "H": c("#ff8a6a")], art: CastArt.zip)

    static let bao = Sprite(rows: [
        ".KK......KK.",
        ".KXXXXXXXXK.",
        "XXKKXXXXKKXX",
        "XXKWXXXXWKXX",
        "XXXXXKKXXXXX",
        ".XXXXXXXXXX.",
        "KKXXXXXXXXKK",
        "KKXXXXXXXXKK",
        "..KK....KK..",
    ], palette: ["X": c("#f4f4f4"), "K": c("#1a1a1a"), "W": c("#ffffff")], art: CastArt.bao)

    /// The Settings construction crew: hard hat, hi-vis vest with a reflective stripe.
    static func builder(vest: String) -> Sprite {
        Sprite(rows: [
            "...YYYYYY...",
            "..YYYYYYYY..",
            "..SSSSSSSS..",
            "..SESSSSES..",
            "..SSSSSSSS..",
            "..VVVVVVVV..",
            ".SVVRVVRVVS.",
            "..BBBBBBBB..",
            "..BB....BB..",
        ], palette: ["Y": c("#ffc83d"), "S": c("#e8b48a"), "E": ink, "V": c(vest), "R": c("#f4f4f4"), "B": c("#3c5a99")], art: CastArt.moe(vest: c(vest)))
    }
    static let rivet = builder(vest: "#ff7a1a")
    static let brick = builder(vest: "#a6e22e")

    /// Flo the flamingo (Instagram), on one leg.
    static let flo = Sprite(rows: [
        "....FFF.....",
        "...FFFFN....",
        "...FEFFNN...",
        "....FF......",
        "....FF......",
        "..FFFFFF....",
        ".FDFFFFFF...",
        "..FFFFFF....",
        "....D.......",
    ], palette: ["F": c("#ff6fa8"), "D": c("#d94f8a"), "N": c("#222222"), "E": ink], art: CastArt.flo)

    /// Mimi the chameleon (any app without its own pack): takes the colors of the app's logo.
    static let mimi = Sprite(rows: [
        "...GGGGG......",
        "..GGGGGGG.....",
        ".GGWEGGGGG....",
        "GGGGGGGGGGG...",
        ".GSGSGSGSGGG.T",
        "..GGGGGGGGGG.T",
        "...GG...GG.TT.",
    ], palette: ["G": c("#5dd17a"), "S": c("#2e8b57"), "W": c("#ffffff"), "E": ink, "T": c("#5dd17a")], art: CastArt.mimi)

    /// Clawd as a plain sprite, for the desktop scene and the peek (ClawdView has the full act).
    static let clawd = Sprite(rows: [
        "..XXXXXXXXXX..",
        "..XXEXXXXEXX..",
        "..XXEXXXXEXX..",
        "XXXXXXXXXXXXXX",
        "XXXXXXXXXXXXXX",
        "..XXXXXXXXXX..",
        "..XXXXXXXXXX..",
        "..X.X....X.X..",
        "..X.X....X.X..",
    ], palette: ["X": c("#d97857"), "E": ink])

    /// Paints a sprite at `px` points per cell, mirrored when `flip`; `recolor` overrides letters.
    static func paint(_ s: Sprite, rows: [String]? = nil, x: CGFloat, top: CGFloat, px: CGFloat,
                      flip: Bool = false, recolor: [Character: NSColor] = [:]) {
        if drawArt(s, rows: rows, x: x, top: top, px: px, flip: flip, recolor: recolor) { return }
        let lines = rows ?? s.rows
        let w = lines.map(\.count).max() ?? 0
        for (r, line) in lines.enumerated() {
            for (c, ch) in line.enumerated() where ch != "." {
                guard let color = recolor[ch] ?? s.palette[ch] else { continue }
                let col = CGFloat(flip ? w - 1 - c : c)
                let x0 = (x + col * px).rounded(), x1 = (x + (col + 1) * px).rounded()
                let y0 = (top + CGFloat(r) * px).rounded(), y1 = (top + CGFloat(r + 1) * px).rounded()
                color.setFill()
                NSRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).fill()
            }
        }
    }

    /// Draws a sprite's vector art in its grid box (mirrored when `flip`). False when it has none.
    @discardableResult
    static func drawArt(_ s: Sprite, rows: [String]?, x: CGFloat, top: CGFloat, px: CGFloat,
                        flip: Bool = false, recolor: [Character: NSColor] = [:]) -> Bool {
        guard let art = s.art else { return false }
        let w = CGFloat(s.rows.map(\.count).max() ?? 0)
        NSGraphicsContext.saveGraphicsState()
        let tr = NSAffineTransform()
        tr.translateX(by: flip ? x + w * px : x, yBy: top)
        tr.scaleX(by: flip ? -px : px, yBy: px)
        tr.concat()
        art(ArtState(blink: recolor["E"] != nil, alt: rows.map { $0 != s.rows } ?? false, recolor: recolor))
        NSGraphicsContext.restoreGraphicsState()
        return true
    }

    /// Replaces the characters at `cols` in `row` with `ch`.
    static func setting(_ row: String, _ cols: [Int], to ch: Character) -> String {
        var a = Array(row)
        for c in cols where a.indices.contains(c) { a[c] = ch }
        return String(a)
    }
}
