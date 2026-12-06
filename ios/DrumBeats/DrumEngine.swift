import AVFoundation
import os

/// Playback position: bar 0–2 = groove, bar 3 = break bar.
struct Position: Equatable {
    var bar: Int, beat: Int, step: Int
}

/// Sample-based drum kit and sequencer. Everything audible happens inside the render
/// callback, so hits land exactly on the sample where their step starts.
final class DrumEngine {
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode!
    private let sampleRate: Double = 44_100

    /// Takes per instrument: [take][channel][frame].
    private var takes: [[[[Float]]]] = Array(repeating: [], count: InstrumentId.allCases.count)
    private var lastTake = Array(repeating: -1, count: InstrumentId.allCases.count)

    private struct Voice {
        var inst = 0, take = 0, pos = 0
        var gain: Float = 1
        /// Remaining frames of a choke fade-out (open hat), or -1.
        var choke = -1
        var active = false
    }
    private var voices = Array(repeating: Voice(), count: 48)

    // Shared with the UI thread, guarded by `lock`.
    private let lock = OSAllocatedUnfairLock()
    private var sharedSong: Song
    private var sharedBpm: Double = 100
    private var sharedVolume: Float = 0.75
    private var sharedPlaying = false
    private var sharedMuted: Set<InstrumentId> = []
    private var muted: Set<InstrumentId> = []
    private var restartRequested = false
    private var pendingPreviews: [InstrumentId] = []
    private var pendingWords: [Int] = []
    /// Spoken counting words, handed over to the render thread once rendered.
    private var pendingVoice: [[[Float]]]?
    private static let voiceIndex = InstrumentId.allCases.firstIndex(of: .voice)!
    private var sharedPosition: Position?

    // Render-thread state.
    private var song: Song
    private var bars: [Pattern] = []
    private var bpm: Double = 100
    private var volume: Float = 0.75
    private var smoothedVolume: Float = 0.75
    private var playing = false
    private var next = Position(bar: 0, beat: 0, step: 0)
    private var framesToNext: Double = 0

    private static let chokeFrames = Int(44_100 * 0.04)
    private static let humanizeDb: Float = 1.5

    init(song: Song) {
        self.song = song
        sharedSong = song
        bars = (0..<SONG_BARS).map { song.bar($0) }
        loadSamples()

        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        source = AVAudioSourceNode(format: format) { [unowned self] _, _, frameCount, abl in
            self.render(frames: Int(frameCount), abl: UnsafeMutableAudioBufferListPointer(abl))
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(0.005)
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()

        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
            self?.ensureRunning()
        }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.ensureRunning()
        }
    }

    func ensureRunning() {
        if !engine.isRunning {
            try? AVAudioSession.sharedInstance().setActive(true)
            try? engine.start()
        }
    }

    private func loadSamples() {
        for (i, id) in InstrumentId.allCases.enumerated() where id != .voice {
            for n in 1...4 {
                let name = "\(id.rawValue)-\(n)"
                guard let url = Bundle.main.url(forResource: name, withExtension: "flac", subdirectory: "samples")
                        ?? Bundle.main.url(forResource: name, withExtension: "flac"),
                      let file = try? AVAudioFile(forReading: url),
                      let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                      (try? file.read(into: buf)) != nil,
                      let data = buf.floatChannelData else { continue }
                let frames = Int(buf.frameLength)
                let chans = Int(buf.format.channelCount)
                let channels = (0..<2).map { c in Array(UnsafeBufferPointer(start: data[min(c, chans - 1)], count: frames)) }
                takes[i].append(channels)
            }
        }
    }

    // MARK: UI-side API

    func update(song: Song) { lock.withLock { sharedSong = song } }
    func setMuted(_ ids: Set<InstrumentId>) { lock.withLock { sharedMuted = ids } }
    func setBpm(_ v: Double) { lock.withLock { sharedBpm = v } }
    func setVolume(_ v: Double) { lock.withLock { sharedVolume = Float(v) } }

    func preview(_ id: InstrumentId) {
        ensureRunning()
        lock.withLock { pendingPreviews.append(id) }
    }

    /// Counting words, indexed like `VOICE_WORDS`.
    func setVoice(_ buffers: [[[Float]]]) { lock.withLock { pendingVoice = buffers } }

    func previewWord(_ word: Int) {
        ensureRunning()
        lock.withLock { pendingWords.append(word) }
    }

    func setPlaying(_ on: Bool) {
        ensureRunning()
        lock.withLock {
            sharedPlaying = on
            if on { restartRequested = true } else { sharedPosition = nil }
        }
    }

    var position: Position? { lock.withLock { sharedPosition } }

    // MARK: Render thread

    private func render(frames: Int, abl: UnsafeMutableAudioBufferListPointer) {
        var previews: [InstrumentId] = []
        var words: [Int] = []
        lock.withLock {
            if let v = pendingVoice { takes[Self.voiceIndex] = v; pendingVoice = nil }
            if !pendingWords.isEmpty { words = pendingWords; pendingWords.removeAll() }
            if sharedSong != song {
                song = sharedSong
                bars = (0..<SONG_BARS).map { song.bar($0) }
            }
            bpm = sharedBpm
            volume = sharedVolume
            if restartRequested {
                restartRequested = false
                next = Position(bar: 0, beat: 0, step: 0)
                framesToNext = 0
            }
            playing = sharedPlaying
            muted = sharedMuted
            if !pendingPreviews.isEmpty { previews = pendingPreviews; pendingPreviews.removeAll() }
        }
        for id in previews { trigger(id) }
        for w in words { triggerWord(w) }

        let left = abl[0].mData!.assumingMemoryBound(to: Float.self)
        let right = abl[1].mData!.assumingMemoryBound(to: Float.self)
        var newPosition: Position?

        for f in 0..<frames {
            if playing {
                if framesToNext <= 0 {
                    let pattern = bars[next.bar]
                    // Guard against a beat whose subdivision shrank under us.
                    if next.step >= pattern.beats[next.beat].sub { next.step = 0 }
                    let b = pattern.beats[next.beat]
                    for id in InstrumentId.allCases where b.hit(id, next.step) && !muted.contains(id) {
                        if id == .voice { let vs = b.rowSub(.voice); triggerWord(countWord(beat: next.beat, step: next.step / (b.sub / vs), sub: vs)) }
                        else { trigger(id) }
                    }
                    newPosition = next
                    framesToNext += sampleRate * 60 / bpm / Double(b.sub)
                    if next.step + 1 < b.sub { next.step += 1 }
                    else if next.beat + 1 < pattern.beats.count { next.beat += 1; next.step = 0 }
                    else { next = Position(bar: (next.bar + 1) % SONG_BARS, beat: 0, step: 0) }
                }
                framesToNext -= 1
            }

            smoothedVolume += (volume - smoothedVolume) * 0.002
            var l: Float = 0, r: Float = 0
            for v in voices.indices where voices[v].active {
                let take = takes[voices[v].inst][voices[v].take]
                let pos = voices[v].pos
                if pos >= take[0].count { voices[v].active = false; continue }
                var g = voices[v].gain
                if voices[v].choke >= 0 {
                    g *= Float(voices[v].choke) / Float(Self.chokeFrames)
                    voices[v].choke -= 1
                    if voices[v].choke < 0 { voices[v].active = false }
                }
                l += take[0][pos] * g
                r += take[1][pos] * g
                voices[v].pos = pos + 1
            }
            left[f] = softClip(l * smoothedVolume)
            right[f] = softClip(r * smoothedVolume)
        }

        if let p = newPosition { lock.withLock { if sharedPlaying { sharedPosition = p } } }
    }

    private func softClip(_ x: Float) -> Float {
        let t: Float = 0.8
        let a = abs(x)
        if a <= t { return x }
        let y = t + (1 - t) * tanh((a - t) / (1 - t))
        return x < 0 ? -y : y
    }

    /// Speaks counting word `w`, cutting off the previous word.
    private func triggerWord(_ w: Int) {
        let i = Self.voiceIndex
        guard w < takes[i].count, !takes[i][w][0].isEmpty else { return }
        for v in voices.indices where voices[v].active && voices[v].inst == i && voices[v].choke < 0 {
            voices[v].choke = Self.chokeFrames
        }
        let slot = voices.firstIndex { !$0.active } ?? voices.indices.max { voices[$0].pos < voices[$1].pos }!
        voices[slot] = Voice(inst: i, take: w, pos: 0, gain: 0.9, choke: -1, active: true)
    }

    private func trigger(_ id: InstrumentId) {
        let i = InstrumentId.allCases.firstIndex(of: id)!
        let count = takes[i].count
        guard count > 0 else { return }

        // A hi-hat hit chokes a ringing open hat, as on a real kit.
        if id == .hihat || id == .openhat {
            let open = InstrumentId.allCases.firstIndex(of: .openhat)!
            for v in voices.indices where voices[v].active && voices[v].inst == open && voices[v].choke < 0 {
                voices[v].choke = Self.chokeFrames
            }
        }

        var n = Int.random(in: 0..<count)
        if count > 1 && n == lastTake[i] { n = (n + 1) % count }
        lastTake[i] = n

        let slot = voices.firstIndex { !$0.active } ?? voices.indices.max { voices[$0].pos < voices[$1].pos }!
        let db = Float.random(in: -1...1) * Self.humanizeDb
        voices[slot] = Voice(inst: i, take: n, pos: 0, gain: powf(10, db / 20), choke: -1, active: true)
    }
}
