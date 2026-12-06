import AVFoundation

/// Renders the counting words ("one", "e", "and", "uh", "trip", "let"…) once with the
/// system speech synthesizer, into short stereo sample buffers the drum engine plays on time.
@MainActor
final class VoiceSynth {
    private let synth = AVSpeechSynthesizer()
    private let sampleRate: Double

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    /// The best installed English voice: premium, then enhanced, preferring US English, no novelty voices.
    static var bestVoice: AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice)
        }
        func score(_ v: AVSpeechSynthesisVoice) -> Int {
            v.quality.rawValue * 10 + (v.language == "en-US" ? 1 : 0)
        }
        return voices.max { score($0) < score($1) } ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    /// One buffer per entry of `VOICE_WORDS`, as [channel][frame] (L and R share the samples).
    func renderAll() async -> [[[Float]]] {
        let voice = Self.bestVoice
        var out: [[[Float]]] = []
        for word in VOICE_WORDS {
            let mono = await render(word, voice: voice)
            out.append([mono, mono])
        }
        return out
    }

    private func render(_ text: String, voice: AVSpeechSynthesisVoice?) async -> [Float] {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * 1.2)
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = 0

        var samples: [Float] = []
        var sourceRate: Double = 22_050
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var finished = false
            synth.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    if !finished { finished = true; done.resume() }
                    return
                }
                sourceRate = pcm.format.sampleRate
                let n = Int(pcm.frameLength)
                if let f = pcm.floatChannelData {
                    samples.append(contentsOf: UnsafeBufferPointer(start: f[0], count: n))
                } else if let i = pcm.int16ChannelData {
                    samples.append(contentsOf: UnsafeBufferPointer(start: i[0], count: n).map { Float($0) / 32768 })
                } else if let i = pcm.int32ChannelData {
                    samples.append(contentsOf: UnsafeBufferPointer(start: i[0], count: n).map { Float($0) / 2_147_483_648 })
                }
            }
        }
        return Self.clean(Self.resample(samples, from: sourceRate, to: sampleRate), sampleRate: sampleRate)
    }

    /// Linear-interpolation resampling (speech only, quality is ample).
    private static func resample(_ x: [Float], from: Double, to: Double) -> [Float] {
        guard !x.isEmpty, from != to else { return x }
        let ratio = from / to
        let count = Int(Double(x.count) / ratio)
        return (0..<count).map { i in
            let pos = Double(i) * ratio
            let j = Int(pos)
            let frac = Float(pos - Double(j))
            let a = x[j], b = x[min(j + 1, x.count - 1)]
            return a + (b - a) * frac
        }
    }

    /// Trims silence so the word starts right on the beat, normalizes, and fades the tail.
    private static func clean(_ x: [Float], sampleRate: Double) -> [Float] {
        let threshold: Float = 0.02
        guard let first = x.firstIndex(where: { abs($0) > threshold }),
              let last = x.lastIndex(where: { abs($0) > threshold }) else { return [] }
        let start = max(0, first - Int(sampleRate * 0.002))
        let end = min(x.count, last + Int(sampleRate * 0.02))
        var y = Array(x[start..<end])
        let peak = y.map(abs).max() ?? 1
        let gain = peak > 0 ? 0.8 / peak : 1
        let fade = min(y.count, Int(sampleRate * 0.015))
        for i in y.indices {
            var g = gain
            let fromEnd = y.count - 1 - i
            if fromEnd < fade { g *= Float(fromEnd) / Float(fade) }
            y[i] *= g
        }
        return y
    }
}
