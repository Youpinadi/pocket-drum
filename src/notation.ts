import { BarlineType, Beam, Dot, Formatter, Fraction, Renderer, Stave, StaveNote, Tuplet, Voice, type RenderContext } from 'vexflow/bravura'
import { GROOVE_REPEATS, INSTRUMENTS, breakBar, breakStart, type Pattern, type Song } from './model'
import { layoutBeat } from './notation-layout'

export const NOTATION_HEIGHT = 170

const VOICES = [
  { instruments: INSTRUMENTS.filter(i => i.voice === 'up'), stem: 1, restKey: 'E/5' },
  { instruments: INSTRUMENTS.filter(i => i.voice === 'down'), stem: -1, restKey: 'F/4' },
] as const

/** Maps a time in beats (0..4) within a bar to an x coordinate in the rendered SVG. */
export type TimeToX = (beats: number) => number

/** Width taken by the clef and time signature at the start of the first bar. */
const HEADER_WIDTH = 70

/**
 * Renders the song as standard percussion notation (hands stems up, feet stems down):
 * the groove bar between repeat signs marked ×3, then the break bar.
 * Returns one time → x map per rendered bar.
 */
export function renderSong(el: HTMLElement, song: Song, width: number): TimeToX[] {
  el.innerHTML = ''
  const renderer = new Renderer(el as HTMLDivElement, Renderer.Backends.SVG)
  renderer.resize(width, NOTATION_HEIGHT)
  const ctx = renderer.getContext()

  const usable = width - 20
  const grooveWidth = Math.round((usable - HEADER_WIDTH) / 2) + HEADER_WIDTH
  const groove = new Stave(10, 30, grooveWidth)
  groove.addClef('percussion').addTimeSignature('4/4')
  groove.setBegBarType(BarlineType.REPEAT_BEGIN).setEndBarType(BarlineType.REPEAT_END)
  const brk = new Stave(10 + grooveWidth, 30, usable - grooveWidth)
  brk.setBegBarType(BarlineType.NONE).setEndBarType(BarlineType.END)

  const maps = [renderBar(ctx, groove, song.groove), renderBar(ctx, brk, breakBar(song))]

  ctx.save()
  ctx.setFont('sans-serif', 13, 'bold')
  ctx.fillText(`×${GROOVE_REPEATS}`, groove.getX() + grooveWidth - 28, 22)
  const start = breakStart(song.breakLength)
  ctx.setFont('sans-serif', 12, 'bold')
  ctx.fillText(start === 0 ? 'Break' : '→ Break', maps[1](start), 22)
  ctx.restore()

  return maps
}

/** Draws one bar of notes on `stave` and returns its time → x map. */
function renderBar(ctx: RenderContext, stave: Stave, pattern: Pattern): TimeToX {
  stave.setContext(ctx).draw()

  const anchors: { time: number; note: StaveNote }[] = []
  const voices: Voice[] = []
  const beams: Beam[] = []
  const tuplets: Tuplet[] = []

  for (const v of VOICES) {
    const hasHits = pattern.beats.some(b => v.instruments.some(i => b.hits[i.id].some(Boolean)))
    if (!hasHits) continue

    const notes: StaveNote[] = []
    pattern.beats.forEach((beat, beatIdx) => {
      const { segments, tuplet } = layoutBeat(beat, v.instruments)
      const beatNotes = segments.map(seg => {
        const rest = seg.keys.length === 0
        const note = new StaveNote({
          keys: rest ? [v.restKey] : seg.keys,
          duration: seg.duration + (rest ? 'r' : ''),
          clef: 'percussion',
          stemDirection: v.stem,
        })
        if (seg.duration.endsWith('d')) Dot.buildAndAttach([note], { all: true })
        anchors.push({ time: beatIdx + seg.offset, note })
        return note
      })
      notes.push(...beatNotes)

      if (tuplet) tuplets.push(new Tuplet(beatNotes, { ...tuplet, ratioed: false, location: v.stem }))
      const beamable = beatNotes.filter(n => !n.isRest())
      if (beamable.length > 1 || tuplet) {
        beams.push(...Beam.generateBeams(beatNotes, {
          stemDirection: v.stem,
          beamRests: true,
          beamMiddleOnly: true,
          groups: [new Fraction(1, 4)],
        }))
      }
    })

    voices.push(new Voice({ numBeats: 4, beatValue: 4 }).addTickables(notes))
  }

  if (voices.length === 0) return beats => stave.getNoteStartX() + (beats / 4) * (stave.getNoteEndX() - stave.getNoteStartX())

  new Formatter().joinVoices(voices).formatToStave(voices, stave)
  voices.forEach(v => v.draw(ctx, stave))
  beams.forEach(b => b.setContext(ctx).draw())
  tuplets.forEach(t => t.setContext(ctx).draw())

  // Build a time → x map from the rendered notes, for the playback cursor.
  const points = new Map<number, number>()
  for (const { time, note } of anchors) {
    const x = note.getAbsoluteX() + note.getGlyphWidth() / 2
    points.set(time, Math.min(points.get(time) ?? Infinity, x))
  }
  points.set(4, stave.getNoteEndX())
  const sorted = [...points.entries()].sort((a, b) => a[0] - b[0])

  return (t: number) => {
    for (let i = 0; i < sorted.length - 1; i++) {
      const [t0, x0] = sorted[i]
      const [t1, x1] = sorted[i + 1]
      if (t >= t0 && t <= t1) return x0 + ((t - t0) / (t1 - t0)) * (x1 - x0)
    }
    return sorted[0][1]
  }
}
