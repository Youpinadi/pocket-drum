// ─── Instruments ────────────────────────────────────────────────────────────

export const INSTRUMENT_IDS = ['crash', 'openhat', 'hihat', 'tom', 'snare', 'kick'] as const
export type InstrumentId = (typeof INSTRUMENT_IDS)[number]

export interface Instrument {
  id: InstrumentId
  name: string
  /** Keyboard shortcut used to preview the sound. */
  key: string
  color: string
  /** VexFlow key on a percussion stave: pitch/octave[/notehead]. */
  noteKey: string
  /** Stem direction in drum notation: hands up (1), feet down (-1). */
  voice: 'up' | 'down'
}

/** Rows are listed top → bottom, in the same order as on the stave. */
export const INSTRUMENTS: readonly Instrument[] = [
  { id: 'crash',   name: 'Crash',    key: '6', color: '#79c0ff', noteKey: 'A/5/x2', voice: 'up' },
  { id: 'openhat', name: 'Open Hat', key: '4', color: '#58a6ff', noteKey: 'G/5/cx', voice: 'up' },
  { id: 'hihat',   name: 'Hi-Hat',   key: '3', color: '#3fb950', noteKey: 'G/5/x2', voice: 'up' },
  { id: 'tom',     name: 'Tom',      key: '5', color: '#f0883e', noteKey: 'E/5',    voice: 'up' },
  { id: 'snare',   name: 'Snare',    key: '2', color: '#d29922', noteKey: 'C/5',    voice: 'up' },
  { id: 'kick',    name: 'Kick',     key: '1', color: '#f85149', noteKey: 'F/4',    voice: 'down' },
]

/**
 * Closed and open hi-hat share one row in the grid: a hi-hat step is off, closed or open.
 * In the pattern they are two instruments that are never on at the same step.
 */
export const HAT_PAIR = { closed: 'hihat', open: 'openhat' } as const
const EXCLUSIVE: Partial<Record<InstrumentId, InstrumentId>> = { hihat: 'openhat', openhat: 'hihat' }

export function getInstrument(id: InstrumentId): Instrument {
  return INSTRUMENTS.find(i => i.id === id)!
}

// ─── Pattern ────────────────────────────────────────────────────────────────

/**
 * Number of equal steps a beat is divided into:
 * 1 = quarter, 2 = eighths, 4 = sixteenths, 3 = eighth triplets, 6 = sixteenth sextuplets.
 */
export type Subdivision = 1 | 2 | 3 | 4 | 6
export const SUBDIVISIONS: readonly Subdivision[] = [1, 2, 4, 3, 6]

export const BEATS_PER_BAR = 4

/** One beat: a subdivision shared by every instrument, and per-instrument hits. */
export interface Beat {
  sub: Subdivision
  hits: Record<InstrumentId, boolean[]>
}

export interface Pattern {
  beats: Beat[]
}

function emptyHits(sub: Subdivision): Record<InstrumentId, boolean[]> {
  const hits = {} as Record<InstrumentId, boolean[]>
  for (const id of INSTRUMENT_IDS) hits[id] = Array<boolean>(sub).fill(false)
  return hits
}

export function emptyBeat(sub: Subdivision = 4): Beat {
  return { sub, hits: emptyHits(sub) }
}

export function emptyPattern(sub: Subdivision = 4): Pattern {
  return { beats: Array.from({ length: BEATS_PER_BAR }, () => emptyBeat(sub)) }
}

export function isPatternEmpty(p: Pattern): boolean {
  return p.beats.every(b => INSTRUMENT_IDS.every(id => !b.hits[id].some(Boolean)))
}

/** Immutable update of one step. */
export function setHit(p: Pattern, inst: InstrumentId, beat: number, step: number, value: boolean): Pattern {
  const b = p.beats[beat]
  if (!b || step < 0 || step >= b.sub || b.hits[inst][step] === value) return p
  const row = [...b.hits[inst]]
  row[step] = value
  const hits = { ...b.hits, [inst]: row }
  const other = EXCLUSIVE[inst]
  if (value && other && hits[other][step]) {
    hits[other] = [...hits[other]]
    hits[other][step] = false
  }
  const beats = [...p.beats]
  beats[beat] = { ...b, hits }
  return { beats }
}

/**
 * Change a beat's subdivision. Each existing hit moves to the step closest to
 * its original position in time, so switching e.g. 2 → 4 keeps every hit in place.
 */
export function setSubdivision(p: Pattern, beat: number, sub: Subdivision): Pattern {
  const b = p.beats[beat]
  if (!b || b.sub === sub) return p
  const hits = emptyHits(sub)
  for (const id of INSTRUMENT_IDS) {
    b.hits[id].forEach((on, i) => {
      if (on) hits[id][Math.min(sub - 1, Math.round((i * sub) / b.sub))] = true
    })
  }
  const beats = [...p.beats]
  beats[beat] = { sub, hits }
  return { beats }
}

// ─── Serialization ──────────────────────────────────────────────────────────

/**
 * Compact text form, one line per instrument, beats separated by `|`,
 * `x` = hit, `.` = rest. The length of each beat segment sets its subdivision.
 * Instruments absent from the map are silent.
 *
 *   { hihat: 'x.x.|x.x.|x.x.|x.x.', snare: '....|x...|....|x...' }
 */
export function parsePattern(spec: Partial<Record<InstrumentId, string>>): Pattern {
  const entries = Object.entries(spec) as [InstrumentId, string][]
  if (entries.length === 0) return emptyPattern()

  const beats = Array.from({ length: BEATS_PER_BAR }, () => ({}) as Partial<Record<InstrumentId, string>>)
  for (const [id, line] of entries) {
    const segs = line.split('|')
    if (segs.length !== BEATS_PER_BAR) throw new Error(`${id}: pattern needs ${BEATS_PER_BAR} beats`)
    segs.forEach((seg, b) => { beats[b][id] = seg })
  }
  return { beats: beats.map(parseBeat) }
}

/** One beat in the same text form, e.g. `{ snare: 'xx..', tom: '..xx' }`. */
export function parseBeat(spec: Partial<Record<InstrumentId, string>>): Beat {
  const entries = Object.entries(spec) as [InstrumentId, string][]
  if (entries.length === 0) return emptyBeat()
  const sub = entries[0][1].length as Subdivision
  if (!SUBDIVISIONS.includes(sub)) throw new Error(`Invalid subdivision ${sub}`)
  const beat = emptyBeat(sub)
  for (const [id, seg] of entries) {
    if (!INSTRUMENT_IDS.includes(id)) throw new Error(`Unknown instrument ${id}`)
    if (seg.length !== sub) throw new Error(`${id}: beat has ${seg.length} steps, expected ${sub}`)
    beat.hits[id] = [...seg].map(c => c === 'x')
  }
  return beat
}

/** Validates untrusted data (e.g. from localStorage). Returns null if malformed. */
export function sanitizePattern(data: unknown): Pattern | null {
  if (!data || typeof data !== 'object') return null
  const beats = (data as { beats?: unknown }).beats
  if (!Array.isArray(beats) || beats.length !== BEATS_PER_BAR) return null
  const out: Beat[] = []
  for (const b of beats) {
    const sub = b?.sub
    if (!SUBDIVISIONS.includes(sub)) return null
    const beat = emptyBeat(sub)
    for (const id of INSTRUMENT_IDS) {
      const row = b.hits?.[id]
      if (Array.isArray(row) && row.length === sub) beat.hits[id] = row.map(Boolean)
    }
    out.push(beat)
  }
  return { beats: out }
}

// ─── Song: groove ×3 + break ────────────────────────────────────────────────

/** The groove bar is played this many times, then the break bar. */
export const GROOVE_REPEATS = 3
export const SONG_BARS = GROOVE_REPEATS + 1

/** A break takes the last half of bar 4, or the whole bar. */
export type BreakLength = 'half' | 'full'

export interface Song {
  groove: Pattern
  /** 4 beats; only the beats from `breakStart` on are played. Kept whole so switching length loses nothing. */
  fill: Pattern
  breakLength: BreakLength
  /** Name of the generated break, cleared once it is edited by hand. */
  fillName?: string
}

export type Part = 'groove' | 'fill'

/** First beat of bar 4 taken by the break. */
export function breakStart(length: BreakLength): number {
  return length === 'half' ? BEATS_PER_BAR / 2 : 0
}

/** Bar 4 as played: the groove up to the break, then the break. */
export function breakBar(song: Song): Pattern {
  const start = breakStart(song.breakLength)
  return { beats: song.groove.beats.map((b, i) => (i < start ? b : song.fill.beats[i])) }
}

/** Bar `bar` (0-based) of the 4-bar loop. */
export function songBar(song: Song, bar: number): Pattern {
  return bar < GROOVE_REPEATS ? song.groove : breakBar(song)
}

export function sanitizeSong(data: unknown): Song | null {
  if (!data || typeof data !== 'object') return null
  const d = data as Record<string, unknown>
  const groove = sanitizePattern(d.groove)
  const fill = sanitizePattern(d.fill)
  if (!groove || !fill) return null
  const song: Song = { groove, fill, breakLength: d.breakLength === 'full' ? 'full' : 'half' }
  if (typeof d.fillName === 'string') song.fillName = d.fillName
  return song
}

// ─── Presets ────────────────────────────────────────────────────────────────

export const PRESETS: Record<string, Partial<Record<InstrumentId, string>>> = {
  Metal: {
    crash: 'x...|....|....|....',
    hihat: '..x.|x.x.|x.x.|x.x.',
    snare: '....|x...|....|x...',
    kick:  'xxxx|xxxx|xxxx|xxxx',
  },
  Blast: {
    crash: 'x.x.|x.x.|x.x.|x.x.',
    snare: '.x.x|.x.x|.x.x|.x.x',
    kick:  'x.x.|x.x.|x.x.|x.x.',
  },
  Breakdown: {
    crash: 'x...|....|x...|....',
    snare: '....|....|x...|....',
    kick:  'x.xx|.x..|..x.|xx.x',
  },
  Rock: {
    hihat: 'xx|xx|xx|xx',
    snare: '..|x.|..|x.',
    kick:  'x.|..|xx|..',
  },
  'Hip Hop': {
    hihat: 'x.x.|x.x.|x.x.|x.x.',
    snare: '....|x...|....|x...',
    kick:  'x..x|....|x.x.|...x',
  },
  House: {
    openhat: '..x.|..x.|..x.|..x.',
    hihat:   'x...|x...|x...|x...',
    snare:   '....|x...|....|x...',
    kick:    'x...|x...|x...|x...',
  },
  Funk: {
    hihat: 'xxxx|xxxx|xxxx|xxxx',
    snare: '....|x..x|.x..|x...',
    kick:  'x.x.|....|..x.|.x..',
  },
  Shuffle: {
    hihat: 'x.x|x.x|x.x|x.x',
    snare: '...|x..|...|x..',
    kick:  'x..|..x|x..|...',
  },
}

/** Suggested tempo (BPM) applied when a preset is loaded. */
export const PRESET_TEMPO: Record<string, number> = {
  Metal: 160, Blast: 190, Breakdown: 90, Rock: 110, 'Hip Hop': 90, House: 124, Funk: 100, Shuffle: 110,
}

export const DEFAULT_PRESET = 'Metal'

