import Foundation

/// A well-known two-beat drum fill.
struct Phrase: Equatable {
    let name: String
    let spec: [InstrumentId: String]
    /// Intensity 0–3. In a full-bar break the second half is never calmer than the first.
    let energy: Int
    var opener = false
    var doubleKick = false

    var beats: [Beat] {
        var b = [[InstrumentId: String](), [:]]
        for (id, line) in spec {
            for (i, seg) in line.split(separator: "|").enumerated() { b[i][id] = String(seg) }
        }
        return b.map(parseBeat)
    }
    var rate: Int { beats.map(\.sub).max()! }
    var isTriplet: Bool { rate % 3 == 0 }
}

private let PHRASES: [Phrase] = [
    Phrase(name: "Snare roll", spec: [.snare: "xxxx|xxxx"], energy: 2, doubleKick: true),
    Phrase(name: "Snare → tom", spec: [.snare: "xxxx|....", .tom: "....|xxxx"], energy: 2, doubleKick: true),
    Phrase(name: "Down the kit", spec: [.snare: "xx..|....", .tom: "..xx|xxxx"], energy: 2, doubleKick: true),
    Phrase(name: "Paradiddle", spec: [.tom: "x.xx|.x..", .snare: ".x..|x.xx"], energy: 2, doubleKick: true),
    Phrase(name: "Gallop", spec: [.snare: "x.xx|....", .tom: "....|x.xx"], energy: 1, doubleKick: true),
    Phrase(name: "Linear", spec: [.snare: "xx.x|....", .tom: "....|xx.x", .kick: "..x.|..x."], energy: 2),
    Phrase(name: "8ths over double kick", spec: [.snare: "x...|x...", .tom: "..x.|..x.", .kick: "xxxx|xxxx"], energy: 2),
    Phrase(name: "Blast", spec: [.snare: ".x.x|.x.x", .kick: "x.x.|x.x.", .crash: "x...|...."], energy: 3),
    Phrase(name: "3-3-2 stabs", spec: [.crash: "x..x|..x.", .kick: "x..x|..x.", .snare: "x..x|..x."], energy: 3),
    Phrase(name: "Stop", spec: [.crash: "x...|....", .kick: "x...|...."], energy: 0, opener: true),
    Phrase(name: "Bonham triplets", spec: [.snare: "x..|x..", .tom: ".x.|.x.", .kick: "..x|..x"], energy: 2),
    Phrase(name: "Triplet roll → tom", spec: [.snare: "xxx|...", .tom: "...|xxx"], energy: 2),
    Phrase(name: "Sextuplets RLRLFF", spec: [.snare: "x.x...|x.x...", .tom: ".x.x..|.x.x..", .kick: "....xx|....xx"], energy: 3),
    Phrase(name: "Sextuplet roll → tom", spec: [.snare: "xxxxxx|xxx...", .tom: "......|...xxx"], energy: 3),
]

private func fits(_ a: Phrase, _ b: Phrase) -> Bool {
    if b.opener || b.energy < a.energy { return false }
    return a.opener || a.isTriplet == b.isTriplet || b.rate == 6
}

struct Fill {
    let pattern: Pattern
    let name: String
}

private func candidates(_ length: BreakLength) -> [[Phrase]] {
    if length == .half { return PHRASES.filter { !$0.opener }.map { [$0] } }
    return PHRASES.flatMap { a in PHRASES.filter { fits(a, $0) }.map { [a, $0] } }
}

private func build(_ length: BreakLength, _ phrases: [Phrase], doubleKick: Bool) -> Fill {
    var beats = Array(repeating: Beat(), count: breakStart(length))
    for p in phrases {
        for var beat in p.beats {
            if doubleKick && p.doubleKick && beat.sub == 4 && !(beat.hits[.kick]!.contains(true)) {
                beat.hits[.kick] = Array(repeating: true, count: 4)
            }
            beats.append(beat)
        }
    }
    let a = phrases[0]
    var name = phrases.count == 1 ? a.name : a == phrases[1] ? "\(a.name) ×2" : "\(a.name) → \(phrases[1].name)"
    if doubleKick { name += " + double kick" }
    return Fill(pattern: Pattern(beats: Array(beats.prefix(BEATS_PER_BAR))), name: name)
}

/// Builds a break from well-known fills; `avoid` makes a new one always sound different.
func generateFill(_ length: BreakLength, avoid: String? = nil) -> Fill {
    let all = candidates(length)
    for attempt in 0... {
        let phrases = all.randomElement()!
        let dk = phrases.contains { $0.doubleKick } && Double.random(in: 0..<1) < 0.3
        let fill = build(length, phrases, doubleKick: dk)
        if fill.name != avoid || attempt >= 10 { return fill }
    }
    fatalError()
}

let DEFAULT_BREAK = build(.half, [PHRASES.first { $0.name == "Bonham triplets" }!], doubleKick: false)
