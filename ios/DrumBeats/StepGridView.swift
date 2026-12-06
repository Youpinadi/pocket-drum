import SwiftUI

/// The open hi-hat has no row: it is the third state of a hi-hat cell.
/// The counting voice is the last row.
private let ROWS = INSTRUMENTS.filter { $0.id != .openhat } + [VOICE]
private let OPEN_HAT = instrument(.openhat)

/// Subdivision names: note value glyph + musical name (short in the button, full in the list).
let SUB_GLYPH: [Int: String] = [1: "♩", 2: "♫", 4: "♬", 3: "³", 6: "⁶"]
let SUB_SHORT: [Int: String] = [1: "Quarter", 2: "8ths", 4: "16ths", 3: "Triplet", 6: "Sextuplet"]
let SUB_NAME: [Int: String] = [1: "Quarter notes", 2: "8th notes", 4: "16th notes", 3: "Triplets", 6: "Sextuplets"]

/// A subdivision select (a whole beat, or one row of a beat): opens the shared selector panel.
/// `sub` nil means the beat's rows differ ("Mixed").
struct SubdivisionButton: View {
    let kind: SelectorKind
    let sub: Int?
    var height: CGFloat = 22
    @Binding var open: SelectorKind?

    var body: some View {
        let isOpen = open == kind
        Button {
            withAnimation(.spring(duration: 0.25)) { open = isOpen ? nil : kind }
        } label: {
            HStack(spacing: 3) {
                if let sub {
                    Text(SUB_GLYPH[sub]!).font(.system(size: height < 22 ? 11 : 13, weight: .bold))
                    Text(SUB_SHORT[sub]!).font(.system(size: height < 22 ? 10 : 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                } else {
                    Text("Mixed").font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                }
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x21262d)))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(isOpen ? Color.accentColor : Color.clear, lineWidth: 1.5))
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .anchorPreference(key: SelectorAnchorKey.self, value: .bounds) { [kind: $0] }
    }
}

/// 0 = off, 1 = on (closed for the hi-hat), 2 = open hi-hat.
private func cellState(_ beat: Beat, _ inst: InstrumentId, _ step: Int) -> Int {
    if beat.hit(inst, step) { return 1 }
    return inst == .hihat && beat.hit(.openhat, step) ? 2 : 0
}

/// Tap cycles off → on → off, or off → closed → open → off on the hi-hat row.
private func nextState(_ inst: InstrumentId, _ state: Int) -> Int {
    inst == .hihat ? (state + 1) % 3 : (state == 0 ? 1 : 0)
}

struct StepGridView: View {
    @ObservedObject var model: AppModel
    let pattern: Pattern
    /// Beats shown greyed: in the break view, the groove beats before the break (still editable).
    let grooveBeats: Int
    @ObservedObject var playback: PlaybackPosition
    /// Whether the grid shows the break bar (bar 4) rather than the groove.
    let showsBreak: Bool
    @Binding var openSelector: SelectorKind?
    private var position: Position? {
        playback.value.flatMap { ($0.bar == GROOVE_REPEATS) == showsBreak ? $0 : nil }
    }

    static let labelWidth: CGFloat = 62
    private var labelWidth: CGFloat { Self.labelWidth }
    var rowHeight: CGFloat = 44
    static var rowCount: Int { ROWS.count }

    /// Height of the per-row subdivision strip above each instrument, when shown.
    static let stripHeight: CGFloat = 20
    private var strip: CGFloat { model.showRowSubs ? Self.stripHeight : 0 }
    private var rowStride: CGFloat { rowHeight + strip }

    @State private var paint: Int?
    @State private var lastCell: [Int]?

    var body: some View {
        VStack(spacing: 6) {
            // In Rows mode each row has its own selects, so the beat-wide header steps aside
            // and the Rows button moves into the empty corner above the first instrument.
            if model.showRowSubs { beatNumbers } else { header }
            GeometryReader { geo in
                let beatW = (geo.size.width - labelWidth) / CGFloat(pattern.beats.count)
                ZStack(alignment: .topLeading) {
                    ForEach(Array(ROWS.enumerated()), id: \.offset) { r, inst in
                        let isMuted = model.muted.contains(inst.id)
                        Button {
                            model.toggleMute(inst.id)
                        } label: {
                            HStack(spacing: 5) {
                                if isMuted {
                                    Image(systemName: "speaker.slash.fill").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 8)
                                } else {
                                    Circle().fill(inst.color).frame(width: 8, height: 8)
                                }
                                Text(inst.name).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
                                    .strikethrough(isMuted)
                                    .foregroundStyle(isMuted ? Color.secondary : Color.primary)
                            }
                            .frame(width: labelWidth - 4, height: rowHeight - 6, alignment: .leading)
                            .padding(.leading, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.05)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("row-\(inst.id.rawValue)")
                        .accessibilityLabel(isMuted ? "\(inst.name), muted" : inst.name)
                        .accessibilityHint("Mutes or unmutes this instrument")
                        .offset(x: 0, y: CGFloat(r) * rowStride + strip + 3)

                    }

                    // Cells layer: framed to the whole grid so every cell receives touches
                    // (cells are placed with offsets, which don't affect layout size).
                    let gridHeight = gridHeight()
                    ZStack(alignment: .topLeading) {
                        Color.white.opacity(0.001).allowsHitTesting(false)
                        ForEach(Array(ROWS.enumerated()), id: \.offset) { r, inst in
                            ForEach(pattern.beats.indices, id: \.self) { b in
                                beatCells(inst: inst, row: r, beat: b, beatW: beatW)
                            }
                        }
                    }
                    .frame(width: geo.size.width, height: gridHeight, alignment: .topLeading)
                    .contentShape(Path(CGRect(x: labelWidth, y: 0, width: geo.size.width - labelWidth, height: gridHeight)))
                    .accessibilityElement()
                    .accessibilityIdentifier("step-grid")
                    .highPriorityGesture(DragGesture(minimumDistance: 0)
                        .onChanged { g in drag(at: g.location, beatW: beatW) }
                        .onEnded { _ in paint = nil; lastCell = nil })

                    // Per-row subdivision selects, above each instrument row.
                    if model.showRowSubs {
                        rowsButton(height: 18).offset(x: 0, y: 1)
                        ForEach(Array(ROWS.enumerated()), id: \.offset) { r, inst in
                            ForEach(pattern.beats.indices, id: \.self) { b in
                                SubdivisionButton(kind: .rowSub(b, inst.id), sub: pattern.beats[b].rowSub(inst.id), height: 18, open: $openSelector)
                                    .frame(width: beatW - 4)
                                    .opacity(b < grooveBeats ? 0.35 : 1)
                                    .offset(x: labelWidth + CGFloat(b) * beatW + 2, y: CGFloat(r) * rowStride + 1)
                            }
                        }
                    }
                }
                .frame(width: geo.size.width, height: gridHeight(), alignment: .topLeading)
            }
            .frame(height: gridHeight())
        }
    }

    /// Just the beat numbers (Rows mode: the selects are on each row).
    private var beatNumbers: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: labelWidth)
            ForEach(pattern.beats.indices, id: \.self) { b in
                Text("\(b + 1)").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 14)
    }

    private func rowsButton(height: CGFloat) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { model.showRowSubs.toggle() }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 11, weight: .bold))
                Text("Rows").font(.system(size: 11, weight: .semibold))
            }
            .frame(width: labelWidth - 6, height: height)
            .background(RoundedRectangle(cornerRadius: 5).fill(model.showRowSubs ? Color.accentColor : Color(hex: 0x21262d)))
            .foregroundStyle(model.showRowSubs ? Color.black : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("row-subs")
        .accessibilityLabel("Subdivision per instrument")
    }

    private func gridHeight() -> CGFloat { CGFloat(ROWS.count) * rowStride }

    private var header: some View {
        HStack(spacing: 0) {
            rowsButton(height: 22)
                .frame(width: labelWidth, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .bottom)
            ForEach(pattern.beats.indices, id: \.self) { b in
                VStack(spacing: 3) {
                    if rowHeight >= 44 {
                        Text("\(b + 1)").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                    }
                    // In Rows mode each row has its own select, so the beat-wide one steps aside.
                    SubdivisionButton(kind: .sub(b), sub: pattern.beats[b].isUniform ? pattern.beats[b].sub : nil, open: $openSelector)
                        .padding(.horizontal, 2)
                        .opacity(model.showRowSubs ? 0 : b < grooveBeats ? 0.35 : 1)
                        .allowsHitTesting(!model.showRowSubs)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func beatCells(inst: Instrument, row: Int, beat b: Int, beatW: CGFloat) -> some View {
        let beat = pattern.beats[b]
        let rowSub = beat.rowSub(inst.id)
        let cellW = beatW / CGFloat(rowSub)
        let locked = b < grooveBeats
        let playingBeat = position?.beat == b
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5)
                .fill(playingBeat ? Color.white.opacity(0.08) : Color.white.opacity(0.025))
                .frame(width: beatW - 4, height: rowHeight - 2)
                .offset(x: 2, y: 1)
            ForEach(0..<rowSub, id: \.self) { s in
                let state = cellState(beat, inst.id, beat.step(inst.id, row: s))
                let current = position?.beat == b && (position?.step ?? -1) / max(1, beat.sub / rowSub) == s
                let color = inst.color
                RoundedRectangle(cornerRadius: 4)
                    .fill(state > 0 ? color : Color(hex: 0x21262d))
                    .overlay {
                        if inst.id == .voice {
                            Text(countLabel(beat: b, step: s, sub: rowSub))
                                .font(.system(size: min(13, cellW * 0.42), weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .foregroundStyle(state > 0 ? Color.black.opacity(0.8) : Color.secondary)
                        }
                        if state == 2 {
                            // Open hi-hat: same color, with a darker corner.
                            OpenCorner().fill(Color.black.opacity(0.4))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .transition(.scale(scale: 0.01, anchor: .topTrailing).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(duration: 0.3, bounce: 0.5), value: state == 2)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(current ? Color.white : Color(hex: 0x30363d), lineWidth: current ? 2 : 1))
                    .frame(width: max(cellW - 4, 4), height: rowHeight - 10)
                    .offset(x: CGFloat(s) * cellW + 2 + 2, y: 5)
            }
        }
        .opacity(locked || model.muted.contains(inst.id) ? 0.35 : 1)
        .offset(x: labelWidth + CGFloat(b) * beatW, y: CGFloat(row) * rowStride + strip)
        .allowsHitTesting(false)
    }

    private func drag(at p: CGPoint, beatW: CGFloat) {
        guard p.x >= labelWidth, p.y >= 0 else { return }
        let r = Int(p.y / rowStride), b = Int((p.x - labelWidth) / beatW)
        guard r < ROWS.count, b < pattern.beats.count, p.y - CGFloat(r) * rowStride >= strip else { return }
        let beat = pattern.beats[b]
        let inst = ROWS[r].id
        let rowSub = beat.rowSub(inst)
        let rs = min(rowSub - 1, Int((p.x - labelWidth - CGFloat(b) * beatW) / (beatW / CGFloat(rowSub))))
        let s = beat.step(inst, row: rs)
        let cell = [r, b, s]
        if cell == lastCell { return }
        let state = cellState(beat, inst, s)

        if paint == nil {
            // First touch: toggle this cell and paint the same value while dragging.
            paint = nextState(inst, state)
            lastCell = cell
            apply(inst, b, s, paint!, merge: false)
            return
        }
        lastCell = cell
        // Only the hi-hat row has an "open" state; elsewhere it paints a plain hit.
        let value = inst == .hihat ? paint! : min(paint!, 1)
        if value != state { apply(inst, b, s, value, merge: true) }
    }

    private func apply(_ inst: InstrumentId, _ b: Int, _ s: Int, _ state: Int, merge: Bool) {
        if state == 0 {
            // Clearing a hi-hat step clears both closed and open, in one undo step.
            model.clearStep(inst == .hihat ? [.hihat, .openhat] : [inst], beat: b, step: s, merge: merge)
            return
        }
        let target: InstrumentId = state == 2 ? .openhat : inst
        model.setHit(target, beat: b, step: s, value: true, merge: merge)
        if model.muted.contains(inst) { return }
        if inst == .voice {
            let beat = pattern.beats[b], vs = beat.rowSub(.voice)
            model.previewCount(beat: b, step: s / max(1, beat.sub / vs), sub: vs)
        } else { model.preview(target) }
    }
}

/// Top-right triangle marking an open hi-hat step.
struct OpenCorner: Shape {
    func path(in r: CGRect) -> Path {
        let s: CGFloat = 10 // fixed size, whatever the cell size
        var p = Path()
        p.move(to: CGPoint(x: r.maxX - s, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + s))
        p.closeSubpath()
        return p
    }
}
