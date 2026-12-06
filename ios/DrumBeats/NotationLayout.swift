import Foundation

/// Note value in sixteenths: 1 = 16th, 2 = 8th, 3 = dotted 8th, 4 = quarter.
struct Segment {
    var instruments: [Instrument]
    var sixteenths: Int
    /// Start inside the beat, 0..<1.
    var offset: Double
    var isRest: Bool { instruments.isEmpty }
}

struct BeatLayout {
    var segments: [Segment]
    /// 3 or 6 for a tuplet beat.
    var tuplet: Int?
}

/// Turns one beat of one voice into readable notation (same rules as the web version):
/// a lone downbeat hit is a quarter, an empty beat a quarter rest; straight subdivisions
/// merge a hit with the silence after it, never letting an off-beat cross the half beat;
/// triplets/sextuplets are written step by step under a tuplet number.
func layoutBeat(_ beat: Beat, _ instruments: [Instrument]) -> BeatLayout {
    let chords = (0..<beat.sub).map { step in instruments.filter { beat.hit($0.id, step) } }
    let hitSteps = chords.indices.filter { !chords[$0].isEmpty }
    if hitSteps.isEmpty { return BeatLayout(segments: [Segment(instruments: [], sixteenths: 4, offset: 0)], tuplet: nil) }
    if hitSteps == [0] { return BeatLayout(segments: [Segment(instruments: chords[0], sixteenths: 4, offset: 0)], tuplet: nil) }

    if beat.sub == 3 || beat.sub == 6 {
        let len = beat.sub == 3 ? 2 : 1
        return BeatLayout(
            segments: chords.enumerated().map { Segment(instruments: $1, sixteenths: len, offset: Double($0) / Double(beat.sub)) },
            tuplet: beat.sub)
    }

    let unit = 4 / beat.sub
    var grid = Array(repeating: [Instrument](), count: 4)
    for (i, c) in chords.enumerated() { grid[i * unit] = c }

    var segments: [Segment] = []
    var pos = 0
    while pos < 4 {
        let isHit = !grid[pos].isEmpty
        let limit = pos < 2 && (pos != 0 || !isHit) ? 2 : 4
        var end = pos + 1
        while end < limit && grid[end].isEmpty { end += 1 }
        segments.append(Segment(instruments: grid[pos], sixteenths: end - pos, offset: Double(pos) / 4))
        pos = end
    }
    return BeatLayout(segments: segments, tuplet: nil)
}
