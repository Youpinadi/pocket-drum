import SwiftUI
import CoreText

// MARK: - Bravura (SMuFL) glyphs

/// Glyph outlines from the bundled Bravura font, drawn as paths so they sit exactly on staff positions.
final class MusicFont {
    static let shared = MusicFont()
    private let font: CTFont?
    private var cache: [UInt16: CGPath] = [:]
    private static let baseSize: CGFloat = 100

    private init() {
        if let url = Bundle.main.url(forResource: "Bravura", withExtension: "otf"),
           let provider = CGDataProvider(url: url as CFURL),
           let cg = CGFont(provider) {
            font = CTFontCreateWithGraphicsFont(cg, Self.baseSize, nil, nil)
        } else {
            font = nil
        }
    }

    /// Glyph `cp` with its origin at `p`, for staff space `s` (a SMuFL em is 4 spaces).
    func path(_ cp: UInt16, at p: CGPoint, s: CGFloat) -> Path {
        guard let font else { return Path() }
        let base: CGPath
        if let cached = cache[cp] {
            base = cached
        } else {
            var ch = cp
            var glyph: CGGlyph = 0
            CTFontGetGlyphsForCharacters(font, &ch, &glyph, 1)
            base = CTFontCreatePathForGlyph(font, glyph, nil) ?? CGMutablePath()
            cache[cp] = base
        }
        let k = 4 * s / Self.baseSize
        return Path(base).applying(CGAffineTransform(a: k, b: 0, c: 0, d: -k, tx: p.x, ty: p.y))
    }
}

private enum G {
    static let noteheadBlack: UInt16 = 0xE0A4
    static let noteheadX: UInt16 = 0xE0A9
    static let noteheadCircleX: UInt16 = 0xE0B3
    static let percussionClef: UInt16 = 0xE069
    static let timeSig4: UInt16 = 0xE084
    static let restQuarter: UInt16 = 0xE4E5
    static let rest8th: UInt16 = 0xE4E6
    static let rest16th: UInt16 = 0xE4E7
    static let flag8thUp: UInt16 = 0xE240
    static let flag8thDown: UInt16 = 0xE241
    static let flag16thUp: UInt16 = 0xE242
    static let flag16thDown: UInt16 = 0xE243
    static let tuplet3: UInt16 = 0xE883
    static let tuplet6: UInt16 = 0xE886
}

// MARK: - Layout

/// One rendered bar: where time 0..4 (in beats) lands horizontally.
struct BarFrame {
    var staffTop: CGFloat
    var noteStart: CGFloat
    var noteEnd: CGFloat
    func x(_ t: Double) -> CGFloat { noteStart + CGFloat(t / 4) * (noteEnd - noteStart) }
}

struct NotationLayout {
    let s: CGFloat
    let width: CGFloat
    let stacked: Bool
    var systemHeight: CGFloat { 19 * s }
    var height: CGFloat { stacked ? 2 * systemHeight : systemHeight }

    /// `compact`: smaller staff, so everything fits on screen in landscape.
    init(width: CGFloat, compact: Bool = false) {
        self.width = width
        stacked = width < 600
        s = compact ? 5 : stacked ? 6.5 : 7
    }

    var margin: CGFloat { 1.5 * s }
    var headerWithTime: CGFloat { 6 * s }
    var headerClefOnly: CGFloat { 3.5 * s }

    /// x where the groove bar ends (its repeat barline), in system 0.
    var grooveEnd: CGFloat {
        let usable = width - 2 * margin
        return stacked ? width - margin : margin + headerWithTime + (usable - headerWithTime) / 2
    }

    var groove: BarFrame {
        BarFrame(staffTop: 8 * s, noteStart: margin + headerWithTime + 2.6 * s, noteEnd: grooveEnd - 2.6 * s)
    }

    var breakBar: BarFrame {
        if stacked {
            return BarFrame(staffTop: systemHeight + 8 * s, noteStart: margin + headerClefOnly + 1.2 * s, noteEnd: width - margin - 2.2 * s)
        }
        return BarFrame(staffTop: 8 * s, noteStart: grooveEnd + 1.5 * s, noteEnd: width - margin - 2.2 * s)
    }
}

// MARK: - Drawing

private struct Ink {
    var ctx: GraphicsContext
    let s: CGFloat
    let color = Color(hex: 0x1f2328)

    func glyph(_ cp: UInt16, _ x: CGFloat, _ y: CGFloat) {
        ctx.fill(MusicFont.shared.path(cp, at: CGPoint(x: x, y: y), s: s), with: .color(color))
    }
    func rect(_ r: CGRect) { ctx.fill(Path(r), with: .color(color)) }
    func hline(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, thick: CGFloat) {
        rect(CGRect(x: x0, y: y - thick / 2, width: x1 - x0, height: thick))
    }
    func vline(_ x: CGFloat, _ y0: CGFloat, _ y1: CGFloat, thick: CGFloat) {
        rect(CGRect(x: x - thick / 2, y: min(y0, y1), width: thick, height: abs(y1 - y0)))
    }
    func dot(_ x: CGFloat, _ y: CGFloat, r: CGFloat) {
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color))
    }
}

func drawSong(_ ctx: GraphicsContext, song: Song, layout L: NotationLayout) {
    let s = L.s
    let ink = Ink(ctx: ctx, s: s)
    let thin = 0.16 * s, thick = 0.5 * s

    func staff(_ top: CGFloat, _ x0: CGFloat, _ x1: CGFloat) {
        for i in 0..<5 { ink.hline(x0, x1, top + CGFloat(i) * s, thick: 0.13 * s) }
    }
    func header(_ top: CGFloat, time: Bool) {
        ink.vline(L.margin, top, top + 4 * s, thick: thin)
        ink.glyph(G.percussionClef, L.margin + 0.8 * s, top + 2 * s)
        if time {
            ink.glyph(G.timeSig4, L.margin + 3.3 * s, top + 1 * s)
            ink.glyph(G.timeSig4, L.margin + 3.3 * s, top + 3 * s)
        }
    }
    func repeatDots(_ x: CGFloat, _ top: CGFloat) {
        ink.dot(x, top + 1.5 * s, r: 0.25 * s)
        ink.dot(x, top + 2.5 * s, r: 0.25 * s)
    }

    let g = L.groove, b = L.breakBar
    let top0 = g.staffTop

    // System 0: groove (and break when side by side).
    staff(top0, L.margin, L.stacked ? L.grooveEnd : L.width - L.margin)
    header(top0, time: true)
    // Repeat start.
    let rs = L.margin + L.headerWithTime
    ink.vline(rs + thick / 2, top0, top0 + 4 * s, thick: thick)
    ink.vline(rs + 0.9 * s, top0, top0 + 4 * s, thick: thin)
    repeatDots(rs + 1.5 * s, top0)
    // Repeat end.
    let re = L.grooveEnd
    repeatDots(re - 1.6 * s, top0)
    ink.vline(re - 1.0 * s, top0, top0 + 4 * s, thick: thin)
    ink.vline(re - thick / 2, top0, top0 + 4 * s, thick: thick)

    let label = { (text: String, x: CGFloat, y: CGFloat, anchor: UnitPoint) in
        ctx.draw(Text(text).font(.system(size: 1.8 * s, weight: .bold)).foregroundColor(ink.color), at: CGPoint(x: x, y: y), anchor: anchor)
    }
    label("×\(GROOVE_REPEATS)", re, top0 - 5.2 * s, .bottomTrailing)

    // Break bar.
    let top1 = b.staffTop
    if L.stacked {
        staff(top1, L.margin, L.width - L.margin)
        header(top1, time: false)
    }
    let end = L.width - L.margin
    ink.vline(end - thick / 2, top1, top1 + 4 * s, thick: thick)
    ink.vline(end - 0.9 * s, top1, top1 + 4 * s, thick: thin)
    let start = breakStart(song.breakLength)
    label((start == 0 ? "Break" : "→ Break") + " · " + (song.fillName ?? "custom"), b.x(Double(start)), top1 - 5.2 * s, .bottomLeading)

    drawBar(ink, song.groove, g)
    drawBar(ink, song.breakBar, b)
}

private struct Note {
    var x: CGFloat
    var seg: Segment
    var heads: [(inst: Instrument, y: CGFloat)]
    var stemX: CGFloat = 0
    var tip: CGFloat = 0
}

private func drawBar(_ ink: Ink, _ pattern: Pattern, _ frame: BarFrame) {
    let s = ink.s
    let headW = 1.18 * s
    let stemW = 0.12 * s
    let top = frame.staffTop
    let stepY = { (step: Int) in top + CGFloat(step) * s / 2 }

    for stemUp in [true, false] {
        let insts = INSTRUMENTS.filter { $0.stemUp == stemUp }
        let hasHits = pattern.beats.contains { b in insts.contains { i in b.hits[i.id]?.contains(true) ?? false } }
        if !hasHits { continue }
        let dir: CGFloat = stemUp ? -1 : 1

        for (beatIdx, beat) in pattern.beats.enumerated() {
            let layout = layoutBeat(beat, insts)
            var notes: [Note] = layout.segments.map { seg in
                let x = frame.x(Double(beatIdx) + seg.offset)
                let heads = seg.instruments.map { (inst: $0, y: stepY($0.staffStep)) }
                var n = Note(x: x, seg: seg, heads: heads)
                if !seg.isRest {
                    let ys = heads.map(\.y)
                    n.stemX = stemUp ? x + headW - stemW / 2 : x + stemW / 2
                    n.tip = stemUp ? ys.min()! - 3.5 * s : ys.max()! + 3.5 * s
                }
                return n
            }

            // Beam the notes of the beat when there are at least two (rests inside are covered).
            let hitIdx = notes.indices.filter { !notes[$0].seg.isRest && notes[$0].seg.sixteenths < 4 }
            let beamed = hitIdx.count >= 2
            if beamed {
                let beamY = stemUp ? hitIdx.map { notes[$0].tip }.min()! : hitIdx.map { notes[$0].tip }.max()!
                for i in hitIdx { notes[i].tip = beamY }
                let x0 = notes[hitIdx.first!].stemX - stemW / 2, x1 = notes[hitIdx.last!].stemX + stemW / 2
                let bt = 0.5 * s
                let primaryY = stemUp ? beamY : beamY - bt
                ink.rect(CGRect(x: x0, y: primaryY, width: x1 - x0, height: bt))
                let secY = primaryY - dir * 0.75 * s
                for (k, i) in hitIdx.enumerated() where notes[i].seg.sixteenths == 1 {
                    let prev16 = k > 0 && notes[hitIdx[k - 1]].seg.sixteenths == 1
                    let next16 = k + 1 < hitIdx.count && notes[hitIdx[k + 1]].seg.sixteenths == 1
                    if next16 {
                        let a = notes[i].stemX - stemW / 2, b = notes[hitIdx[k + 1]].stemX + stemW / 2
                        ink.rect(CGRect(x: a, y: secY, width: b - a, height: bt))
                    } else if !prev16 {
                        let stub = 1.0 * s
                        let toLeft = k == hitIdx.count - 1
                        let a = toLeft ? notes[i].stemX - stub : notes[i].stemX - stemW / 2
                        ink.rect(CGRect(x: a, y: secY, width: stub + stemW / 2, height: bt))
                    }
                }
            }

            var extreme = stemUp ? top : top + 4 * s
            for n in notes {
                if n.seg.isRest {
                    let y = stemUp ? top + 1 * s : top + 3 * s
                    let cp = n.seg.sixteenths == 4 ? G.restQuarter : n.seg.sixteenths == 1 ? G.rest16th : G.rest8th
                    ink.glyph(cp, n.x, y)
                    if n.seg.sixteenths == 3 { ink.dot(n.x + 1.4 * s, y - 0.5 * s, r: 0.2 * s) }
                    extreme = stemUp ? min(extreme, y - 1.5 * s) : max(extreme, y + 1.5 * s)
                    continue
                }
                // Noteheads; a head a step away from the previous one goes on the other side of the stem.
                let sorted = n.heads.sorted { stemUp ? $0.inst.staffStep > $1.inst.staffStep : $0.inst.staffStep < $1.inst.staffStep }
                var lastStep: Int?
                var lastShifted = false
                for h in sorted {
                    let step = h.inst.staffStep
                    let shift = !lastShifted && lastStep.map { abs($0 - step) == 1 } == true
                    lastShifted = shift
                    lastStep = step
                    let hx = n.x + (shift ? (stemUp ? headW - stemW : -(headW - stemW)) : 0)
                    if step <= -2 { ink.hline(hx - 0.35 * s, hx + headW + 0.35 * s, stepY(-2), thick: 0.16 * s) }
                    switch h.inst.notehead {
                    case .normal: ink.glyph(G.noteheadBlack, hx, h.y)
                    case .x: ink.glyph(G.noteheadX, hx + 0.01 * s, h.y)
                    case .circleX: ink.glyph(G.noteheadCircleX, hx + 0.09 * s, h.y)
                    }
                    if n.seg.sixteenths == 3 {
                        ink.dot(n.x + headW + 0.5 * s, h.y - (step % 2 == 0 ? 0.5 * s : 0), r: 0.2 * s)
                    }
                }
                let ys = n.heads.map(\.y)
                let base = stemUp ? ys.max()! - 0.15 * s : ys.min()! + 0.15 * s
                ink.vline(n.stemX, base, n.tip, thick: stemW)
                if !beamed && n.seg.sixteenths < 4 {
                    let cp = n.seg.sixteenths == 1 ? (stemUp ? G.flag16thUp : G.flag16thDown) : (stemUp ? G.flag8thUp : G.flag8thDown)
                    ink.glyph(cp, n.stemX - stemW / 2, n.tip)
                }
                extreme = stemUp ? min(extreme, n.tip - (beamed ? 0 : 0.5 * s)) : max(extreme, n.tip)
            }

            if let t = layout.tuplet {
                let cp = t == 3 ? G.tuplet3 : G.tuplet6
                let x0 = notes.first!.x, x1 = notes.last!.x + headW
                let gx = (x0 + x1) / 2 - 0.62 * s
                let y = stemUp ? extreme - 0.5 * s : extreme + 2.0 * s
                ink.glyph(cp, gx, y)
            }
        }
    }
}

// MARK: - View

struct NotationView: View {
    let song: Song
    @ObservedObject var playback: PlaybackPosition
    var compact = false

    var body: some View {
        GeometryReader { geo in
            let layout = NotationLayout(width: geo.size.width, compact: compact)
            ZStack(alignment: .topLeading) {
                ScoreCanvas(song: song, layout: layout)
                if let p = playback.value {
                    let frame = p.bar < GROOVE_REPEATS ? layout.groove : layout.breakBar
                    let sub = song.bar(p.bar).beats[p.beat].sub
                    let x = frame.x(Double(p.beat) + Double(p.step) / Double(sub)) + 0.6 * layout.s
                    Rectangle()
                        .fill(Color(hex: 0x3fb950))
                        .frame(width: 2, height: 15 * layout.s)
                        .offset(x: x - 1, y: frame.staffTop - 6 * layout.s)
                }
            }
        }
    }

    static func height(for width: CGFloat) -> CGFloat { NotationLayout(width: width).height }
}

/// The score itself; only redrawn when the song or size changes, not on cursor ticks.
private struct ScoreCanvas: View, Equatable {
    let song: Song
    let layout: NotationLayout

    static func == (a: Self, b: Self) -> Bool { a.song == b.song && a.layout.width == b.layout.width && a.layout.s == b.layout.s }

    var body: some View {
        Canvas { ctx, _ in drawSong(ctx, song: song, layout: layout) }
    }
}
