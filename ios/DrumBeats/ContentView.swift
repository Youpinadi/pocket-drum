import SwiftUI

@main
struct DrumBeatsApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .preferredColorScheme(.dark)
                .tint(Color(hex: 0x58a6ff))
        }
        .onChange(of: phase) { _, p in if p == .active { model.engine.ensureRunning() } }
    }
}

private let pageBG = Color(hex: 0x0d1117)

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var openSelector: SelectorKind?
    /// Which side the Dynamic Island is on in landscape; updated on every rotation
    /// (the screen size is the same both ways, so layout alone would not notice).
    @State private var islandOnLeft = true

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > geo.size.height {
                // iOS insets both sides equally in landscape, but only one holds the Dynamic Island:
                // keep room on that side, and use the space on the other.
                let leading: CGFloat = islandOnLeft ? 56 : 20
                let trailing: CGFloat = islandOnLeft ? 20 : 56
                landscape(CGSize(width: geo.size.width - leading - trailing, height: geo.size.height))
                    .padding(.leading, leading)
            } else {
                portrait(geo.size)
            }
        }
        .ignoresSafeArea(.container, edges: .horizontal)
        .onAppear {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            updateIslandSide()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            updateIslandSide()
            // The scene's orientation settles a moment after the device notification.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { updateIslandSide() }
        }
        .background(pageBG.ignoresSafeArea())
        .overlayPreferenceValue(SelectorAnchorKey.self) { anchors in
            SelectorPanel(model: model, open: $openSelector, anchors: anchors)
        }
    }

    // MARK: Landscape: everything fits on one screen

    private func updateIslandSide() {
        let left = Self.interfaceOrientation != .landscapeLeft
        if left != islandOnLeft { islandOnLeft = left }
    }

    private static var interfaceOrientation: UIInterfaceOrientation {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation ?? .landscapeRight
    }

    private func landscape(_ size: CGSize) -> some View {
        let layout = NotationLayout(width: size.width, compact: true)
        let barHeight: CGFloat = 38
        let gridHeaderHeight: CGFloat = model.showRowSubs ? 20 : 26
        let spacing: CGFloat = 6
        let rows = CGFloat(StepGridView.rowCount)
        let strips = model.showRowSubs ? rows * StepGridView.stripHeight : 0
        // While the per-row selects are shown, the sheet music steps aside so the grid fits.
        let notationHeight = model.showRowSubs ? 0 : layout.height
        let rowHeight = max(22, min(model.showRowSubs ? 60 : 44, (size.height - barHeight - notationHeight - gridHeaderHeight - 4 * spacing - strips) / rows))
        return VStack(spacing: spacing) {
            if !model.showRowSubs {
                NotationView(song: model.song.without(model.muted), playback: model.playback, compact: true)
                    .frame(height: layout.height)
                    .background(Color.white)
            }
            grid(rowHeight: rowHeight)
                .padding(.horizontal, 6)
            // All controls on one line under the grid.
            // Play fills the label column, so Groove/Break starts where the grid cells start.
            HStack(spacing: 8) {
                playRect(width: StepGridView.labelWidth - 8)
                PartSelector(model: model).frame(minWidth: 270, maxWidth: .infinity)
                BPMPicker(bpm: $model.bpm, open: $openSelector)
                GenrePicker(model: model, open: $openSelector).frame(minWidth: 120, maxWidth: 220)
                editButtons
            }
            .frame(height: barHeight)
            .padding(.leading, 9).padding(.trailing, 6)
            Spacer(minLength: 0)
        }
        .frame(width: size.width, height: size.height)
    }

    // MARK: Portrait

    private func portrait(_ size: CGSize) -> some View {
        // Grid rows stretch to fill the screen height left by everything else:
        // edit buttons 32, grid header 45, controls 82, spacing and padding 52.
        let notationHeight = NotationView.height(for: size.width)
        let fixed = notationHeight + 32 + (model.showRowSubs ? 20 : 45) + 82 + 52
        let strips = model.showRowSubs ? CGFloat(StepGridView.rowCount) * StepGridView.stripHeight : 0
        let rowHeight = min(72, max(model.showRowSubs ? 30 : 44, (size.height - fixed - strips) / CGFloat(StepGridView.rowCount)))
        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                Spacer()
                editButtons
            }
            .padding(.horizontal, 12)
            NotationView(song: model.song.without(model.muted), playback: model.playback)
                .frame(height: notationHeight)
                .background(Color.white)
            grid(rowHeight: rowHeight).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
            // Play spans the height of both control lines, on their left.
            HStack(spacing: 10) {
                tallPlayButton
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        BPMPicker(bpm: $model.bpm, open: $openSelector)
                        GenrePicker(model: model, open: $openSelector)
                    }
                    PartSelector(model: model)
                }
            }
            .frame(height: 82)
            .padding(.horizontal, 8)
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    private var editButtons: some View {
        HStack(spacing: 8) {
            iconButton("arrow.uturn.backward", disabled: model.past.isEmpty) { model.undo() }
            iconButton("arrow.uturn.forward", disabled: model.future.isEmpty) { model.redo() }
            iconButton("trash", disabled: false) { model.clear() }
        }
    }

    private var tallPlayButton: some View { playRect(width: 78, iconSize: 30) }

    private func playRect(width: CGFloat, iconSize: CGFloat = 20) -> some View {
        Button { model.togglePlay() } label: {
            Image(systemName: model.playing ? "stop.fill" : "play.fill")
                .font(.system(size: iconSize, weight: .bold))
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 14).fill(model.playing ? Color(hex: 0xf85149) : Color(hex: 0x238636)))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("play")
    }

    private func playButton(size: CGFloat) -> some View {
        Button { model.togglePlay() } label: {
            Image(systemName: model.playing ? "stop.fill" : "play.fill")
                .font(size > 44 ? .title2 : .body)
                .frame(width: size, height: size)
                .background(Circle().fill(model.playing ? Color(hex: 0xf85149) : Color(hex: 0x238636)))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("play")
    }

    private func grid(rowHeight: CGFloat) -> some View {
        let inBreak = model.editing == .fill
        let song = model.song
        return StepGridView(
            model: model,
            pattern: inBreak ? song.breakBar : song.groove,
            grooveBeats: inBreak ? breakStart(song.breakLength) : 0,
            playback: model.playback,
            showsBreak: inBreak,
            openSelector: $openSelector,
            rowHeight: rowHeight)
    }

    private func iconButton(_ name: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).frame(width: 36, height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x21262d)))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
    }
}

// MARK: - Selectors (BPM and genre share one look)

enum SelectorKind: Hashable { case bpm, genre, sub(Int), rowSub(Int, InstrumentId) }

/// Where each selector button sits, so its panel can open next to it.
struct SelectorAnchorKey: PreferenceKey {
    static var defaultValue: [SelectorKind: Anchor<CGRect>] = [:]
    static func reduce(value: inout [SelectorKind: Anchor<CGRect>], nextValue: () -> [SelectorKind: Anchor<CGRect>]) {
        value.merge(nextValue()) { a, _ in a }
    }
}

/// The selector button: value, small caption, chevron; outlined while its panel is open.
struct SelectorButton: View {
    let kind: SelectorKind
    let value: String
    let caption: String
    @Binding var open: SelectorKind?

    var body: some View {
        let isOpen = open == kind
        Button {
            withAnimation(.spring(duration: 0.25)) { open = isOpen ? nil : kind }
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: -2) {
                    Text(value).font(.body.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                    Text(caption).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x21262d)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isOpen ? Color.accentColor : Color.clear, lineWidth: 1.5))
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .anchorPreference(key: SelectorAnchorKey.self, value: .bounds) { [kind: $0] }
    }
}

struct BPMPicker: View {
    @Binding var bpm: Double
    @Binding var open: SelectorKind?

    var body: some View {
        SelectorButton(kind: .bpm, value: "\(Int(bpm))", caption: "BPM", open: $open)
            .frame(width: 92)
            .accessibilityIdentifier("bpm")
    }
}

/// The preset the groove matches, or nil once it has been edited by hand.
@MainActor func currentGenre(_ model: AppModel) -> String? {
    PRESETS.first { parsePattern($0.spec) == model.song.groove.withoutVoice }?.name
}

struct GenrePicker: View {
    @ObservedObject var model: AppModel
    @Binding var open: SelectorKind?

    var body: some View {
        SelectorButton(kind: .genre, value: currentGenre(model) ?? "Custom", caption: "GENRE", open: $open)
            .accessibilityIdentifier("genre")
    }
}

/// The open selector's panel, drawn over the whole screen next to its button:
/// a wheel in the app's panel style. Turning the wheel applies the value; tap outside to close.
struct SelectorPanel: View {
    @ObservedObject var model: AppModel
    @Binding var open: SelectorKind?
    let anchors: [SelectorKind: Anchor<CGRect>]

    var body: some View {
        GeometryReader { proxy in
            if let kind = open, let anchor = anchors[kind] {
                let button = proxy[anchor]
                let width: CGFloat = {
                    switch kind {
                    case .bpm: return 130
                    case .genre: return min(proxy.size.width - 16, genreWheelWidth)
                    case .sub, .rowSub: return subdivisionListWidth
                    }
                }()
                let height: CGFloat = { switch kind { case .sub, .rowSub: return CGFloat(SUBDIVISIONS.count) * 38 + 8; default: return 140 } }()
                let x = min(max(8, button.midX - width / 2), proxy.size.width - width - 8)
                // Open upwards when there is no room under the button.
                let above = button.maxY + 10 + height > proxy.size.height
                let y = above ? button.minY - 10 - height : button.maxY + 10
                let caretX = min(max(x + 16, button.midX), x + width - 16)
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { open = nil } }
                    Group {
                        switch kind {
                        case .bpm: BPMWheel(model: model)
                        case .genre: GenreWheel(model: model)
                        case .sub(let beat): SubdivisionList(model: model, beat: beat, inst: nil, open: $open)
                        case .rowSub(let beat, let inst): SubdivisionList(model: model, beat: beat, inst: inst, open: $open)
                        }
                    }
                    .frame(width: width, height: height)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x1c2128)))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0x30363d)))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
                    .offset(x: x, y: y)
                    .transition(.asymmetric(insertion: .scale(scale: 0.92, anchor: y < button.minY ? .bottom : .top).combined(with: .opacity), removal: .opacity))
                    // Small caret pointing at the button.
                    Caret(down: above)
                        .fill(Color(hex: 0x1c2128))
                        .overlay(Caret(down: above, open: true).stroke(Color(hex: 0x30363d)))
                        .frame(width: 16, height: 8)
                        .offset(x: caretX - 8, y: above ? y + height - 0.5 : y - 7.5)
                        .transition(.opacity)
                }
            }
        }
    }
}

/// Width that fits the longest genre name and its tempo badge without truncation:
/// text widths + badge padding + row padding + the wheel's own insets.
@MainActor let genreWheelWidth: CGFloat = {
    let name = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .semibold)
    let badge = UIFont.monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .bold)
    let widest = PRESETS.map { p in
        (p.name as NSString).size(withAttributes: [.font: name]).width
            + ("\(p.tempo) BPM" as NSString).size(withAttributes: [.font: badge]).width
    }.max() ?? 200
    return ceil(widest + 12 + 8 + 28 + 72)
}()

/// Width that fits the longest subdivision name (bold) with glyph, checkmark and padding.
@MainActor let subdivisionListWidth: CGFloat = {
    let font = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .bold)
    let widest = SUB_NAME.values.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 150
    return ceil(widest + 22 + 10 + 10 + 14 + 20 + 8 + 12)
}()

/// The five subdivisions of one beat; tapping one applies it and closes the panel.
private struct SubdivisionList: View {
    @ObservedObject var model: AppModel
    let beat: Int
    /// One instrument row, or nil for the whole beat.
    let inst: InstrumentId?
    @Binding var open: SelectorKind?

    var body: some View {
        let pattern = model.editing == .fill ? model.song.breakBar : model.song.groove
        let b = beat < pattern.beats.count ? pattern.beats[beat] : Beat()
        let current = inst.map { b.rowSub($0) } ?? (b.isUniform ? b.sub : 0)
        VStack(spacing: 2) {
            ForEach(SUBDIVISIONS, id: \.self) { sub in
                let selected = sub == current
                // A row can't mix with the others into a resolution the notation can't show.
                let allowed = inst.map { b.withSubs(b.subs(setting: rowIds($0), to: sub)) != nil } ?? true
                Button {
                    if let inst { model.setRowSubdivision(beat: beat, inst: inst, sub: sub) }
                    else { model.setSubdivision(beat: beat, sub: sub) }
                    withAnimation(.easeOut(duration: 0.15)) { open = nil }
                } label: {
                    HStack(spacing: 10) {
                        Text(SUB_GLYPH[sub]!).font(.system(size: 18, weight: .bold)).frame(width: 22)
                        Text(SUB_NAME[sub]!).font(.body.weight(selected ? .bold : .medium)).fixedSize()
                        Spacer(minLength: 0)
                        if selected { Image(systemName: "checkmark").font(.caption.bold()) }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.18) : Color.clear))
                    .foregroundStyle(selected ? Color.accentColor : Color.primary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!allowed)
                .opacity(allowed ? 1 : 0.3)
            }
        }
        .padding(4)
    }
}

/// One wheel row: label and an optional grey badge.
private func wheelRow(_ label: String, badge: String?) -> some View {
    HStack(spacing: 8) {
        Text(label).font(.body.weight(.semibold).monospacedDigit()).lineLimit(1)
        Spacer(minLength: 4)
        if let badge {
            Text(badge).font(.caption.monospacedDigit().bold())
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                .foregroundStyle(.secondary)
        }
    }
    .padding(.horizontal, 14)
}

private struct BPMWheel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Picker("BPM", selection: Binding(get: { Int(model.bpm) }, set: { model.bpm = Double($0) })) {
            ForEach(40...220, id: \.self) { v in
                (Text("\(v)").font(.body.weight(.semibold).monospacedDigit())
                 + Text(" BPM").font(.caption.bold()).foregroundStyle(.secondary))
                    .tag(v)
            }
        }
        .pickerStyle(.wheel)
        .accessibilityIdentifier("bpm-wheel")
    }
}

private struct GenreWheel: View {
    @ObservedObject var model: AppModel
    @State private var index: Int

    init(model: AppModel) {
        self.model = model
        _index = State(initialValue: PRESETS.firstIndex { $0.name == currentGenre(model) } ?? 0)
    }

    var body: some View {
        Picker("Genre", selection: $index) {
            ForEach(PRESETS.indices, id: \.self) { i in
                wheelRow(PRESETS[i].name, badge: "\(PRESETS[i].tempo) BPM").tag(i)
            }
        }
        .pickerStyle(.wheel)
        .accessibilityIdentifier("genre-wheel")
        .onChange(of: index) { _, i in model.loadPreset(i) }
    }
}

/// Triangle caret; `open` draws only the two slanted sides (for the border).
struct Caret: Shape {
    var down: Bool
    var open = false
    func path(in r: CGRect) -> Path {
        var p = Path()
        let base = down ? r.minY : r.maxY, tip = down ? r.maxY : r.minY
        p.move(to: CGPoint(x: r.minX, y: base))
        p.addLine(to: CGPoint(x: r.midX, y: tip))
        p.addLine(to: CGPoint(x: r.maxX, y: base))
        if !open { p.closeSubpath() }
        return p
    }
}

/// "Groove ×3", or "Groove 2/3" while the groove is playing, so you know which repeat you're on.
struct GrooveLabel: View {
    @ObservedObject var playback: PlaybackPosition
    var body: some View {
        if let bar = playback.value?.bar, bar < GROOVE_REPEATS {
            Text("Groove \(bar + 1)/\(GROOVE_REPEATS)").font(.subheadline.bold().monospacedDigit())
        } else {
            Text("Groove ×\(GROOVE_REPEATS)").font(.subheadline.bold())
        }
    }
}

/// Groove / Break selector. The Break segment holds the break's own controls
/// (length ½ or 1 bar, and a new random break), so the two segments never resize.
struct PartSelector: View {
    @ObservedObject var model: AppModel
    private let height: CGFloat = 38

    var body: some View {
        let inBreak = model.editing == .fill
        HStack(spacing: 2) {
            segment(active: !inBreak) {
                GrooveLabel(playback: model.playback)
            }
            .onTapGesture { model.editing = .groove }

            segment(active: inBreak) {
                HStack(spacing: 6) {
                    Text("Break").font(.subheadline.bold())
                    lengthToggle
                    Button { model.newBreak() } label: {
                        Image(systemName: "dice.fill").font(.system(size: 13, weight: .semibold))
                            .frame(width: 28, height: 24)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x8957e5)))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            .onTapGesture { model.editing = .fill }
        }
        .padding(2)
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x21262d)))
    }

    private func segment<Content: View>(active: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(active ? Color.primary : Color.secondary)
            .background(RoundedRectangle(cornerRadius: 8).fill(active ? Color(hex: 0x484f58) : Color.clear))
            .contentShape(Rectangle())
    }

    /// Small two-way switch: ½ bar or 1 bar.
    private var lengthToggle: some View {
        HStack(spacing: 0) {
            ForEach([BreakLength.half, .full], id: \.self) { len in
                let on = model.song.breakLength == len
                Button { model.setBreakLength(len) } label: {
                    Text(len == .half ? "½" : "1").font(.system(size: 12, weight: .bold))
                        .frame(width: 24, height: 22)
                        .background(RoundedRectangle(cornerRadius: 5).fill(on ? Color.accentColor : Color.clear))
                        .foregroundStyle(on ? Color.black : Color.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(1)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.3)))
    }
}
