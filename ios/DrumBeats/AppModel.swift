import SwiftUI
import QuartzCore

/// Editor state with undo/redo, playback, and persistence.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var song: Song {
        didSet {
            engine.update(song: song)
            save()
        }
    }
    // Undo/redo history is kept across launches too.
    @Published private(set) var past: [Song] = loadHistory("drum-beats:past") {
        didSet { saveHistory(past, "drum-beats:past") }
    }
    @Published private(set) var future: [Song] = loadHistory("drum-beats:future") {
        didSet { saveHistory(future, "drum-beats:future") }
    }
    // Everything below is saved and restored at the next launch.
    private static let prefs = UserDefaults.standard
    @Published var editing: Part = prefs.string(forKey: "editing") == "fill" ? .fill : .groove {
        didSet { Self.prefs.set(editing == .fill ? "fill" : "groove", forKey: "editing") }
    }
    @Published var bpm: Double = prefs.object(forKey: "bpm") as? Double ?? 100 {
        didSet { engine.setBpm(bpm); Self.prefs.set(bpm, forKey: "bpm") }
    }
    @Published var volume: Double = 0.75 { didSet { engine.setVolume(volume) } }
    @Published private(set) var playing = false
    @Published private(set) var muted: Set<InstrumentId> = Set((prefs.stringArray(forKey: "muted") ?? []).compactMap(InstrumentId.init(rawValue:))) {
        didSet { engine.setMuted(muted); Self.prefs.set(muted.map(\.rawValue), forKey: "muted") }
    }
    /// Playback position lives in its own object: it changes many times a second, and only
    /// the notation cursor and the grid need it (re-rendering everything would close open menus).
    let playback = PlaybackPosition()

    let engine: DrumEngine
    private var displayLink: CADisplayLink?
    private static let storageKey = "drum-beats:song"

    init() {
        let initial = Self.load() ?? Self.defaultSong
        song = initial
        engine = DrumEngine(song: initial)
        engine.setBpm(bpm)
        engine.setVolume(volume)
        engine.setMuted(muted)
        // Render the counting voice in the background; the Voice track is silent until it's ready.
        Task { [engine] in
            let words = await VoiceSynth(sampleRate: 44_100).renderAll()
            print("VoiceSynth:", zip(VOICE_WORDS, words).map { "\($0)=\($1[0].count)" }.joined(separator: " "))
            engine.setVoice(words)
        }
    }

    static var defaultSong: Song {
        Song(groove: parsePattern(PRESETS[0].spec), fill: DEFAULT_BREAK.pattern, breakLength: .half, fillName: DEFAULT_BREAK.name)
    }

    // MARK: Editing

    /// `merge` folds the change into the previous history entry (used while dragging).
    private func commit(_ next: Song, merge: Bool = false) {
        guard next != song else { return }
        if !merge {
            past.append(song)
            if past.count > 100 { past.removeFirst() }
            future = []
        }
        song = next
    }

    private func updatePart(_ part: Part, fillName: String? = nil, merge: Bool = false, _ fn: (Pattern) -> Pattern) {
        var next = song
        let p = fn(song[part])
        guard p != song[part] else { return }
        next[part] = p
        // A generated break keeps its name only until it is edited by hand.
        if part == .fill { next.fillName = fillName }
        commit(next, merge: merge)
    }

    /// In the break view, beats before the break belong to the groove: edits there change the groove.
    private func part(forBeat beat: Int) -> Part {
        editing == .fill && beat < breakStart(song.breakLength) ? .groove : editing
    }

    func setHit(_ inst: InstrumentId, beat: Int, step: Int, value: Bool, merge: Bool) {
        updatePart(part(forBeat: beat), merge: merge) { $0.settingHit(inst, beat: beat, step: step, value: value) }
    }

    func clearStep(_ insts: [InstrumentId], beat: Int, step: Int, merge: Bool) {
        updatePart(part(forBeat: beat), merge: merge) { p in
            insts.reduce(p) { $0.settingHit($1, beat: beat, step: step, value: false) }
        }
    }

    /// Muting an instrument silences it in playback; its hits stay in the pattern.
    /// The hi-hat row mutes the closed and the open hat together.
    func toggleMute(_ id: InstrumentId) {
        let ids: Set<InstrumentId> = id == .hihat ? [.hihat, .openhat] : [id]
        if muted.contains(id) { muted.subtract(ids) } else { muted.formUnion(ids) }
    }

    func previewCount(beat: Int, step: Int, sub: Int) {
        engine.previewWord(countWord(beat: beat, step: step, sub: sub))
    }

    func setSubdivision(beat: Int, sub: Int) {
        updatePart(part(forBeat: beat)) { $0.settingSubdivision(beat: beat, sub: sub) }
    }

    func setRowSubdivision(beat: Int, inst: InstrumentId, sub: Int) {
        updatePart(part(forBeat: beat)) { $0.settingRowSubdivision(beat: beat, inst: inst, sub: sub) }
    }

    /// Whether the grid shows a subdivision select per row (above each instrument).
    @Published var showRowSubs = UserDefaults.standard.bool(forKey: "showRowSubs") {
        didSet { Self.prefs.set(showRowSubs, forKey: "showRowSubs") }
    }

    func loadPreset(_ i: Int) {
        let preset = PRESETS[i]
        // The voice track is kept when switching grooves.
        updatePart(.groove) { old in parsePattern(preset.spec).withVoice(from: old) }
        editing = .groove
        bpm = Double(preset.tempo)
    }

    func clear() { updatePart(editing) { _ in .empty() } }

    func newBreak() {
        let fill = generateFill(song.breakLength, avoid: song.fillName)
        updatePart(.fill, fillName: fill.name) { old in fill.pattern.withVoice(from: old) }
        editing = .fill
    }

    func setBreakLength(_ length: BreakLength) {
        guard length != song.breakLength else { return }
        var next = song
        next.breakLength = length
        // A generated break is regenerated at the new length; a hand-made one is kept.
        if song.fillName != nil {
            let fill = generateFill(length)
            next.fill = fill.pattern.withVoice(from: song.fill)
            next.fillName = fill.name
        }
        commit(next)
    }

    func undo() {
        guard let prev = past.popLast() else { return }
        future.insert(song, at: 0)
        song = prev
    }

    func redo() {
        guard !future.isEmpty else { return }
        past.append(song)
        song = future.removeFirst()
    }

    // MARK: Playback

    func togglePlay() {
        playing.toggle()
        engine.setPlaying(playing)
        if playing {
            let link = CADisplayLink(target: DisplayLinkProxy { [weak self] in self?.tick() }, selector: #selector(DisplayLinkProxy.fire))
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            displayLink?.invalidate()
            displayLink = nil
            playback.value = nil
        }
    }

    private func tick() {
        let p = engine.position
        if p != playback.value { playback.value = p }
    }

    func preview(_ id: InstrumentId) { engine.preview(id) }

    // MARK: Persistence

    private func save() {
        if let data = try? JSONEncoder().encode(song) { UserDefaults.standard.set(data, forKey: Self.storageKey) }
    }

    private static func load() -> Song? {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let song = try? JSONDecoder().decode(Song.self, from: data),
              song.groove.beats.count == BEATS_PER_BAR, song.fill.beats.count == BEATS_PER_BAR else { return nil }
        return song
    }
}

private func loadHistory(_ key: String) -> [Song] {
    guard let data = UserDefaults.standard.data(forKey: key),
          let songs = try? JSONDecoder().decode([Song].self, from: data) else { return [] }
    return songs.filter { $0.groove.beats.count == BEATS_PER_BAR && $0.fill.beats.count == BEATS_PER_BAR }
}

private func saveHistory(_ songs: [Song], _ key: String) {
    if let data = try? JSONEncoder().encode(songs) { UserDefaults.standard.set(data, forKey: key) }
}

private final class DisplayLinkProxy {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func fire() { action() }
}

@MainActor
final class PlaybackPosition: ObservableObject {
    @Published var value: Position?
}
