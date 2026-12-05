import { INSTRUMENT_IDS, type InstrumentId } from './model'

/**
 * Recorded takes per instrument, in `public/samples/<id>-<n>.flac`, built by
 * scripts/build-samples.mjs from a real metal drum kit recording
 * (see public/samples/CREDITS.md). Levels are already mixed into the files.
 */
const TAKES_PER_INSTRUMENT = 4

/** Random level variation per hit, in dB, so repeated notes don't sound mechanical. */
const HUMANIZE_DB = 1.5

const sampleUrl = (id: InstrumentId, n: number) => `${import.meta.env.BASE_URL}samples/${id}-${n}.flac`

/** Sample-based drum kit on top of Web Audio. Hits can be scheduled at a precise time. */
export class DrumKit {
  readonly ctx = new AudioContext()
  private master: GainNode
  private buffers = new Map<InstrumentId, AudioBuffer[]>()
  private lastTake = new Map<InstrumentId, number>()
  /** Ringing open hi-hat, choked by the next hi-hat hit (as on a real kit). */
  private openHat: GainNode | null = null

  /** Resolves once every sample is decoded. */
  readonly ready: Promise<void>

  constructor() {
    // Gentle bus limiting so stacked hits never clip.
    const limiter = this.ctx.createDynamicsCompressor()
    limiter.threshold.value = -3
    limiter.knee.value = 0
    limiter.ratio.value = 20
    limiter.attack.value = 0.001
    limiter.release.value = 0.1
    limiter.connect(this.ctx.destination)

    this.master = this.ctx.createGain()
    this.master.gain.value = 0.75
    this.master.connect(limiter)

    this.ready = Promise.all(INSTRUMENT_IDS.map(async id => {
      const takes = await Promise.all(Array.from({ length: TAKES_PER_INSTRUMENT }, async (_, i) => {
        const res = await fetch(sampleUrl(id, i + 1))
        if (!res.ok) throw new Error(`Failed to load ${res.url} (${res.status})`)
        return this.ctx.decodeAudioData(await res.arrayBuffer())
      }))
      this.buffers.set(id, takes)
    })).then(() => undefined)
  }

  /** Browsers only start audio after a user gesture. */
  async resume(): Promise<void> {
    if (this.ctx.state !== 'running') await this.ctx.resume()
  }

  /** 0..1 */
  setVolume(v: number) {
    this.master.gain.setTargetAtTime(v, this.ctx.currentTime, 0.01)
  }

  /** Play now (for previews). */
  preview(id: InstrumentId) {
    void this.resume()
    this.play(id, this.ctx.currentTime)
  }

  /** Schedule a hit at an AudioContext time. Silently skipped until samples are loaded. */
  play(id: InstrumentId, t: number) {
    const takes = this.buffers.get(id)
    if (!takes) return

    if (id === 'hihat' || id === 'openhat') this.chokeOpenHat(t)

    const src = this.ctx.createBufferSource()
    src.buffer = takes[this.nextTake(id, takes.length)]
    const gain = this.ctx.createGain()
    const humanize = 10 ** (((Math.random() * 2 - 1) * HUMANIZE_DB) / 20)
    gain.gain.value = humanize
    src.connect(gain).connect(this.master)
    src.start(t)

    if (id === 'openhat') this.openHat = gain
  }

  /** Round robin, never repeating the previous take. */
  private nextTake(id: InstrumentId, count: number): number {
    const last = this.lastTake.get(id) ?? -1
    let n = Math.floor(Math.random() * count)
    if (count > 1 && n === last) n = (n + 1) % count
    this.lastTake.set(id, n)
    return n
  }

  private chokeOpenHat(t: number) {
    if (!this.openHat) return
    const g = this.openHat.gain
    g.setValueAtTime(g.value, t)
    g.linearRampToValueAtTime(0, t + 0.04)
    this.openHat = null
  }
}
