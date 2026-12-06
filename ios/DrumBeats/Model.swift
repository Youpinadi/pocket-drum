import SwiftUI

// MARK: - Instruments

/// Rows are listed top → bottom, in the same order as on the stave.
enum InstrumentId: String, CaseIterable, Codable {
    case crash, openhat, hihat, tom, snare, kick
    /// Spoken count ("1 e & a"); a grid track, but not drawn on the stave.
    case voice
}

enum Notehead { case normal, x, circleX }

struct Instrument {
    let id: InstrumentId
    let name: String
    var color: Color { Palette.current.color(id) }
    /// Staff position in half-spaces below the top line (F5 = 0, positive = lower).
    let staffStep: Int
    let notehead: Notehead
    /// Hands stems up, feet stems down.
    let stemUp: Bool
}

let INSTRUMENTS: [Instrument] = [
    Instrument(id: .crash,   name: "Crash",    staffStep: -2, notehead: .x,       stemUp: true),
    Instrument(id: .openhat, name: "Open Hat", staffStep: -1, notehead: .circleX, stemUp: true),
    Instrument(id: .hihat,   name: "Hi-Hat",   staffStep: -1, notehead: .x,       stemUp: true),
    Instrument(id: .tom,     name: "Tom",      staffStep: 1,  notehead: .normal,  stemUp: true),
    Instrument(id: .snare,   name: "Snare",    staffStep: 3,  notehead: .normal,  stemUp: true),
    Instrument(id: .kick,    name: "Kick",     staffStep: 7,  notehead: .normal,  stemUp: false),
]

/// The counting voice: shown as a grid row, not on the stave.
let VOICE = Instrument(id: .voice, name: "Voice", staffStep: 0, notehead: .normal, stemUp: true)

func instrument(_ id: InstrumentId) -> Instrument { id == .voice ? VOICE : INSTRUMENTS.first { $0.id == id }! }

// MARK: - Counting syllables

/// Words the voice speaks, pre-rendered once (see `VoiceSynth`). Index = sample index.
let VOICE_WORDS = ["one", "two", "three", "four", "e", "and", "uh", "trip", "let", "la", "li"]
private let VOICE_LABELS = ["1", "2", "3", "4", "e", "&", "a", "tri", "let", "la", "li"]

/// Word spoken on `step` of beat `beat` divided into `sub` steps:
/// 1 · 1 & · 1 trip let · 1 e & a · 1 la li & la li.
func countWord(beat: Int, step: Int, sub: Int) -> Int {
    if step == 0 { return beat % 4 }
    switch sub {
    case 2: return 5
    case 3: return [7, 8][step - 1]
    case 4: return [4, 5, 6][step - 1]
    case 6: return [9, 10, 5, 9, 10][step - 1]
    default: return beat % 4
    }
}

func countLabel(beat: Int, step: Int, sub: Int) -> String { VOICE_LABELS[countWord(beat: beat, step: step, sub: sub)] }

// MARK: - Instrument colors

/// Instrument color palettes. `current` is read once at launch from the "palette" default
/// (e.g. launch argument `-palette 2`).
struct Palette {
    let name: String
    let colors: [InstrumentId: UInt32]

    func color(_ id: InstrumentId) -> Color { Color(hex: colors[id] ?? 0xffffff) }

    static let all: [Palette] = [
        Palette(name: "Original", colors: [.crash: 0x79c0ff, .openhat: 0x58a6ff, .hihat: 0x3fb950, .tom: 0xf0883e, .snare: 0xd29922, .kick: 0xf85149, .voice: 0xbc8cff]),
        Palette(name: "Sunset", colors: [.crash: 0xffe08a, .openhat: 0xffd3a3, .hihat: 0xffb86b, .tom: 0xff8c61, .snare: 0xf25c78, .kick: 0xb95cf4, .voice: 0x6ec1e4]),
        Palette(name: "Ocean", colors: [.crash: 0xa5f3fc, .openhat: 0xcffafe, .hihat: 0x67e8f9, .tom: 0x38bdf8, .snare: 0x3b82f6, .kick: 0x6366f1, .voice: 0xf0abfc]),
        Palette(name: "Neon", colors: [.crash: 0x00f5ff, .openhat: 0xa6ff8f, .hihat: 0x39ff14, .tom: 0xffea00, .snare: 0xff3cac, .kick: 0xff2e4d, .voice: 0xb388ff]),
        Palette(name: "Pastel", colors: [.crash: 0xbde0fe, .openhat: 0xddffe2, .hihat: 0xb9fbc0, .tom: 0xffd6a5, .snare: 0xfdffb6, .kick: 0xffadad, .voice: 0xcdb4db]),
        Palette(name: "Mono + accent", colors: [.crash: 0xc9d1d9, .openhat: 0xffffff, .hihat: 0xe6edf3, .tom: 0x8b949e, .snare: 0xffb000, .kick: 0xff5a1f, .voice: 0x58a6ff]),
    ]

    static let current: Palette = all[min(max(0, UserDefaults.standard.integer(forKey: "palette")), all.count - 1)]
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

/// Closed and open hi-hat share one grid row: a hi-hat step is off, closed or open.
private let EXCLUSIVE: [InstrumentId: InstrumentId] = [.hihat: .openhat, .openhat: .hihat]

// MARK: - Pattern

/// Steps per beat: 1 = quarter, 2 = eighths, 4 = sixteenths, 3 = triplets, 6 = sextuplets.
let SUBDIVISIONS = [1, 2, 4, 3, 6]
let BEATS_PER_BAR = 4

func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
func lcm(_ a: Int, _ b: Int) -> Int { a / gcd(a, b) * b }

/// Resolutions the notation and the engine can play: mixing rows must stay within these
/// (e.g. 8ths + triplets → 6 is fine, 16ths + triplets → 12 is not).
let ALLOWED_RESOLUTIONS: Set<Int> = [1, 2, 3, 4, 6]

/// One beat. Each instrument row has its own subdivision (`subs`); hits are stored at the
/// beat's resolution `sub`, the least common multiple of the rows' subdivisions.
struct Beat: Codable, Equatable {
    private(set) var subs: [InstrumentId: Int]
    var hits: [InstrumentId: [Bool]]

    /// Steps per beat in `hits`: every row's steps fall on these.
    var sub: Int { subs.values.reduce(1, lcm) }

    init(sub: Int = 4) {
        self.init(subs: Dictionary(uniqueKeysWithValues: InstrumentId.allCases.map { ($0, sub) }))
    }

    init(subs: [InstrumentId: Int]) {
        var s = subs
        for id in InstrumentId.allCases where s[id] == nil { s[id] = subs.values.reduce(1, lcm) }
        self.subs = s
        let res = s.values.reduce(1, lcm)
        hits = Dictionary(uniqueKeysWithValues: InstrumentId.allCases.map { ($0, Array(repeating: false, count: res)) })
    }

    func rowSub(_ id: InstrumentId) -> Int { subs[id] ?? sub }
    /// Whether all rows share one subdivision.
    var isUniform: Bool { Set(subs.values).count == 1 }

    /// Index in `hits` of step `rowStep` of a row.
    func step(_ id: InstrumentId, row rowStep: Int) -> Int { rowStep * (sub / rowSub(id)) }

    func hit(_ id: InstrumentId, _ step: Int) -> Bool { hits[id]?[step] ?? false }

    /// The row's hits at its own subdivision.
    func row(_ id: InstrumentId) -> [Bool] { (0..<rowSub(id)).map { hit(id, step(id, row: $0)) } }

    /// This beat with new row subdivisions; each hit moves to the closest step of its row.
    /// Nil when the rows would mix into a resolution the notation can't show.
    func withSubs(_ newSubs: [InstrumentId: Int]) -> Beat? {
        var nb = Beat(subs: newSubs)
        guard ALLOWED_RESOLUTIONS.contains(nb.sub) else { return nil }
        for id in InstrumentId.allCases {
            let from = rowSub(id), to = nb.rowSub(id)
            for (i, on) in row(id).enumerated() where on {
                nb.hits[id]![nb.step(id, row: min(to - 1, Int((Double(i * to) / Double(from)).rounded())))] = true
            }
        }
        return nb
    }

    /// Row subdivisions after setting `ids` to `sub`.
    func subs(setting ids: [InstrumentId], to sub: Int) -> [InstrumentId: Int] {
        var s = subs
        for id in ids { s[id] = sub }
        return s
    }

    private enum CodingKeys: String, CodingKey { case sub, subs, hits }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(sub, forKey: .sub)
        try c.encode(subs, forKey: .subs)
        try c.encode(hits, forKey: .hits)
    }

    /// Songs saved before a track (or per-row subdivisions) existed still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let res = try c.decode(Int.self, forKey: .sub)
        let saved = try c.decodeIfPresent([InstrumentId: Int].self, forKey: .subs) ?? [:]
        self.init(subs: Dictionary(uniqueKeysWithValues: InstrumentId.allCases.map { ($0, saved[$0] ?? res) }))
        let rows = try c.decode([InstrumentId: [Bool]].self, forKey: .hits)
        if sub == res { for (id, row) in rows where row.count == res { hits[id] = row } }
    }
}

/// Rows that share one grid row: the hi-hat row holds the closed and the open hat.
func rowIds(_ id: InstrumentId) -> [InstrumentId] { id == .hihat || id == .openhat ? [.hihat, .openhat] : [id] }

struct Pattern: Codable, Equatable {
    var beats: [Beat]

    static func empty(sub: Int = 4) -> Pattern { Pattern(beats: Array(repeating: Beat(sub: sub), count: BEATS_PER_BAR)) }

    func settingHit(_ inst: InstrumentId, beat: Int, step: Int, value: Bool) -> Pattern {
        guard beat < beats.count, step >= 0, step < beats[beat].sub, beats[beat].hit(inst, step) != value else { return self }
        var p = self
        p.beats[beat].hits[inst]![step] = value
        if value, let other = EXCLUSIVE[inst] { p.beats[beat].hits[other]![step] = false }
        return p
    }

    /// Same pattern without the voice track (to compare grooves).
    var withoutVoice: Pattern {
        var p = self
        for i in p.beats.indices {
            let b = p.beats[i]
            let others = b.subs.filter { $0.key != .voice }.values.reduce(1, lcm)
            var nb = b.withSubs(b.subs(setting: [.voice], to: others)) ?? b
            nb.hits[.voice] = Array(repeating: false, count: nb.sub)
            p.beats[i] = nb
        }
        return p
    }

    /// This pattern with the voice track of `other`, each spoken step moved to the closest step in time.
    func withVoice(from other: Pattern) -> Pattern {
        var p = self
        for (i, ob) in other.beats.enumerated() where i < p.beats.count {
            let sub = p.beats[i].rowSub(.voice)
            for (s, on) in ob.row(.voice).enumerated() where on {
                let rs = min(sub - 1, Int((Double(s * sub) / Double(ob.rowSub(.voice))).rounded()))
                p.beats[i].hits[.voice]![p.beats[i].step(.voice, row: rs)] = true
            }
        }
        return p
    }

    /// Sets every row of a beat to `sub`. Each hit moves to the step closest to its original time.
    func settingSubdivision(beat: Int, sub: Int) -> Pattern {
        guard beat < beats.count else { return self }
        let b = beats[beat]
        guard !(b.isUniform && b.sub == sub), let nb = b.withSubs(b.subs(setting: InstrumentId.allCases, to: sub)) else { return self }
        var p = self
        p.beats[beat] = nb
        return p
    }

    /// Sets one row's subdivision in a beat; ignored when it can't be combined with the other rows.
    func settingRowSubdivision(beat: Int, inst: InstrumentId, sub: Int) -> Pattern {
        guard beat < beats.count else { return self }
        let b = beats[beat]
        guard b.rowSub(inst) != sub, let nb = b.withSubs(b.subs(setting: rowIds(inst), to: sub)) else { return self }
        var p = self
        p.beats[beat] = nb
        return p
    }
}

/// `x` = hit, `.` = rest, `|` between beats; the length of a beat sets its subdivision.
func parseBeat(_ spec: [InstrumentId: String]) -> Beat {
    guard !spec.isEmpty else { return Beat() }
    var subs = spec.mapValues(\.count)
    if spec[.hihat] != nil, spec[.openhat] == nil { subs[.openhat] = subs[.hihat] }
    if spec[.openhat] != nil, spec[.hihat] == nil { subs[.hihat] = subs[.openhat] }
    var beat = Beat(subs: subs)
    for (id, seg) in spec {
        for (i, c) in seg.enumerated() where c == "x" { beat.hits[id]![beat.step(id, row: i)] = true }
    }
    return beat
}

func parsePattern(_ spec: [InstrumentId: String]) -> Pattern {
    if spec.isEmpty { return .empty() }
    var beats = Array(repeating: [InstrumentId: String](), count: BEATS_PER_BAR)
    for (id, line) in spec {
        for (b, seg) in line.split(separator: "|").enumerated() { beats[b][id] = String(seg) }
    }
    return Pattern(beats: beats.map(parseBeat))
}

// MARK: - Song: groove ×3 + break

let GROOVE_REPEATS = 3
let SONG_BARS = GROOVE_REPEATS + 1

enum BreakLength: String, Codable { case half, full }
enum Part: Hashable { case groove, fill }

struct Song: Codable, Equatable {
    var groove: Pattern
    /// 4 beats; only the beats from `breakStart` on are played.
    var fill: Pattern
    var breakLength: BreakLength
    var fillName: String?

    subscript(part: Part) -> Pattern {
        get { part == .groove ? groove : fill }
        set { if part == .groove { groove = newValue } else { fill = newValue } }
    }

    /// Bar 4 as played: the groove up to the break, then the break.
    var breakBar: Pattern {
        let start = breakStart(breakLength)
        return Pattern(beats: groove.beats.indices.map { $0 < start ? groove.beats[$0] : fill.beats[$0] })
    }

    func bar(_ i: Int) -> Pattern { i < GROOVE_REPEATS ? groove : breakBar }
}

func breakStart(_ length: BreakLength) -> Int { length == .half ? BEATS_PER_BAR / 2 : 0 }

// MARK: - Presets

let PRESETS: [(name: String, tempo: Int, spec: [InstrumentId: String])] = [
    ("Metal", 160, [.crash: "x...|....|....|....", .hihat: "..x.|x.x.|x.x.|x.x.", .snare: "....|x...|....|x...", .kick: "xxxx|xxxx|xxxx|xxxx"]),
    ("Blast", 190, [.crash: "x.x.|x.x.|x.x.|x.x.", .snare: ".x.x|.x.x|.x.x|.x.x", .kick: "x.x.|x.x.|x.x.|x.x."]),
    ("Breakdown", 90, [.crash: "x...|....|x...|....", .snare: "....|....|x...|....", .kick: "x.xx|.x..|..x.|xx.x"]),
    ("Rock", 110, [.hihat: "xx|xx|xx|xx", .snare: "..|x.|..|x.", .kick: "x.|..|xx|.."]),
    ("Hip Hop", 90, [.hihat: "x.x.|x.x.|x.x.|x.x.", .snare: "....|x...|....|x...", .kick: "x..x|....|x.x.|...x"]),
    ("House", 124, [.openhat: "..x.|..x.|..x.|..x.", .hihat: "x...|x...|x...|x...", .snare: "....|x...|....|x...", .kick: "x...|x...|x...|x..."]),
    ("Funk", 100, [.hihat: "xxxx|xxxx|xxxx|xxxx", .snare: "....|x..x|.x..|x...", .kick: "x.x.|....|..x.|.x.."]),
    ("Shuffle", 110, [.hihat: "x.x|x.x|x.x|x.x", .snare: "...|x..|...|x..", .kick: "x..|..x|x..|..."]),
    ("Reggae", 75, [.hihat: "x.x.|x.x.|x.x.|x.x.", .snare: "....|....|x...|....", .kick: "....|....|x...|...."]),
    ("Disco", 120, [.openhat: "..x.|..x.|..x.|..x.", .hihat: "xx.x|xx.x|xx.x|xx.x", .snare: "....|x...|....|x...", .kick: "x...|x...|x...|x..."]),
    ("Bossa Nova", 130, [.hihat: "x.x.|x.x.|x.x.|x.x.", .snare: "x..x|..x.|..x.|.x..", .kick: "x..x|x..x|x..x|x..x"]),
    ("Trap", 140, [.hihat: "x.x.|x.x.|x.x.|xxxxxx", .snare: "....|....|x...|......", .kick: "x...|...x|..x.|......"]),
    ("Drum & Bass", 174, [.hihat: "x.x.|x.x.|x.x.|x.x.", .snare: "....|x...|....|x...", .kick: "x...|....|..x.|...."]),
    ("Punk", 180, [.hihat: "xx|xx|xx|xx", .snare: ".x|.x|.x|.x", .kick: "x.|x.|x.|x."]),
    ("Jazz Swing", 140, [.hihat: "x..|x.x|x..|x.x", .snare: "...|..x|...|..x", .kick: "x..|...|...|..."]),
    ("Motown", 110, [.hihat: "x.x.|x.x.|x.x.|x.x.", .snare: "x...|x...|x...|x...", .kick: "x...|....|x...|...."]),
    ("Afrobeat", 110, [.hihat: "x.xx|x.xx|x.xx|x.xx", .snare: "....|x..x|....|x...", .kick: "x...|..x.|x...|..x."]),
    ("Half-time Shuffle", 85, [.hihat: "x.x|x.x|x.x|x.x", .snare: "...|.x.|x..|.x.", .kick: "x.x|...|..x|..."]),
]

extension Song {
    /// The song with the given instruments' hits removed (muted tracks aren't shown in the score).
    func without(_ ids: Set<InstrumentId>) -> Song {
        if ids.isEmpty { return self }
        func strip(_ p: Pattern) -> Pattern {
            var p = p
            for i in p.beats.indices { for id in ids { p.beats[i].hits[id] = Array(repeating: false, count: p.beats[i].sub) } }
            return p
        }
        var s = self
        s.groove = strip(groove)
        s.fill = strip(fill)
        return s
    }
}
