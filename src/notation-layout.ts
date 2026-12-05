import type { Beat, Instrument } from './model'

export type NoteDuration = '16' | '8' | '8d' | 'q'

/** One rhythmic event within a beat for one voice: a chord, or a rest when `keys` is empty. */
export interface Segment {
  keys: string[]
  duration: NoteDuration
  /** Start inside the beat, as a fraction 0..1. */
  offset: number
}

export interface BeatLayout {
  segments: Segment[]
  /** Tuplet ratio to draw over the beat, e.g. 3:2 for eighth triplets. */
  tuplet: { numNotes: number; notesOccupied: number } | null
}

const SIXTEENTH_LEN: Record<number, NoteDuration> = { 1: '16', 2: '8', 3: '8d', 4: 'q' }

/**
 * Turns one beat of one voice (a set of instruments) into readable notation,
 * following common engraving rules:
 *  - a lone hit on the downbeat becomes a quarter note, an empty beat a quarter rest;
 *  - straight subdivisions merge a hit with the silence that follows it
 *    (x . x . → two eighths, x . . x → dotted eighth + sixteenth),
 *    never letting an off-beat sixteenth cross the middle of the beat;
 *  - triplets / sextuplets are written step by step under a tuplet bracket.
 */
export function layoutBeat(beat: Beat, instruments: readonly Instrument[]): BeatLayout {
  const chords: string[][] = Array.from({ length: beat.sub }, (_, step) =>
    instruments.filter(inst => beat.hits[inst.id][step]).map(inst => inst.noteKey),
  )

  const hitSteps = chords.flatMap((c, i) => (c.length ? [i] : []))
  if (hitSteps.length === 0) return { segments: [{ keys: [], duration: 'q', offset: 0 }], tuplet: null }
  if (hitSteps.length === 1 && hitSteps[0] === 0) {
    return { segments: [{ keys: chords[0], duration: 'q', offset: 0 }], tuplet: null }
  }

  if (beat.sub === 3 || beat.sub === 6) {
    const duration: NoteDuration = beat.sub === 3 ? '8' : '16'
    return {
      segments: chords.map((keys, i) => ({ keys, duration, offset: i / beat.sub })),
      tuplet: { numNotes: beat.sub, notesOccupied: beat.sub === 3 ? 2 : 4 },
    }
  }

  // Straight time: work on a grid of four sixteenths.
  const unit = 4 / beat.sub
  const grid: string[][] = Array.from({ length: 4 }, () => [])
  chords.forEach((c, i) => { grid[i * unit] = c })

  const segments: Segment[] = []
  let pos = 0
  while (pos < 4) {
    const isHit = grid[pos].length > 0
    // An event starting before the half-beat may not run past it, except on the downbeat.
    const limit = pos < 2 && (pos !== 0 || !isHit) ? 2 : 4
    let end = pos + 1
    while (end < limit && grid[end].length === 0) end++
    segments.push({ keys: grid[pos], duration: SIXTEENTH_LEN[end - pos], offset: pos / 4 })
    pos = end
  }
  return { segments, tuplet: null }
}
