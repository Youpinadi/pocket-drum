import type { DrumKit } from './audio'
import { INSTRUMENT_IDS, SONG_BARS, songBar, type Song } from './model'

export interface Position {
  /** 0..3: bars 0–2 are the groove, bar 3 the break bar. */
  bar: number
  beat: number
  step: number
}

const LOOKAHEAD_MS = 25   // how often the scheduler wakes up
const SCHEDULE_AHEAD = 0.1 // how far ahead (s) sounds are queued on the audio clock

/**
 * Sample-accurate sequencer: sounds are scheduled slightly ahead on the
 * AudioContext clock (timers only drive the scheduling), and the UI is told
 * which step is audible via requestAnimationFrame.
 *
 * Loops the song (groove ×3, then the break bar). The song and tempo are read live, so edits apply while playing.
 */
export class Sequencer {
  private timer: number | null = null
  private raf: number | null = null
  private next: Position = { bar: 0, beat: 0, step: 0 }
  private nextTime = 0
  private queue: { time: number; pos: Position }[] = []

  constructor(
    private kit: DrumKit,
    private getSong: () => Song,
    private getBpm: () => number,
    private onStep: (pos: Position | null) => void,
  ) {}

  get playing(): boolean {
    return this.timer !== null
  }

  async start() {
    if (this.playing) return
    await this.kit.resume()
    this.next = { bar: 0, beat: 0, step: 0 }
    this.nextTime = this.kit.ctx.currentTime + 0.05
    this.queue = []
    this.timer = window.setInterval(() => this.schedule(), LOOKAHEAD_MS)
    this.schedule()
    this.raf = requestAnimationFrame(this.draw)
  }

  stop() {
    if (this.timer !== null) clearInterval(this.timer)
    if (this.raf !== null) cancelAnimationFrame(this.raf)
    this.timer = this.raf = null
    this.queue = []
    this.onStep(null)
  }

  private schedule() {
    const ctx = this.kit.ctx
    while (this.nextTime < ctx.currentTime + SCHEDULE_AHEAD) {
      const { bar, beat, step } = this.next
      const pattern = songBar(this.getSong(), bar)
      const b = pattern.beats[beat]

      for (const id of INSTRUMENT_IDS) {
        if (b.hits[id][step]) this.kit.play(id, this.nextTime)
      }
      this.queue.push({ time: this.nextTime, pos: { bar, beat, step } })

      this.nextTime += 60 / this.getBpm() / b.sub
      if (step + 1 < b.sub) this.next = { bar, beat, step: step + 1 }
      else if (beat + 1 < pattern.beats.length) this.next = { bar, beat: beat + 1, step: 0 }
      else this.next = { bar: (bar + 1) % SONG_BARS, beat: 0, step: 0 }
    }
  }

  private draw = () => {
    const now = this.kit.ctx.currentTime
    let current: Position | null = null
    while (this.queue.length && this.queue[0].time <= now) current = this.queue.shift()!.pos
    if (current) this.onStep(current)
    this.raf = requestAnimationFrame(this.draw)
  }
}
