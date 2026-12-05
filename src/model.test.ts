import { describe, expect, it } from 'vitest'
import { DEFAULT_BREAK, fillCandidates, generateFill } from './fill'
import {
  INSTRUMENTS, INSTRUMENT_IDS, PRESETS, breakBar, emptyPattern, parsePattern, sanitizePattern, sanitizeSong,
  setHit, setSubdivision, songBar,
} from './model'
import { layoutBeat } from './notation-layout'
import { defaultSong, reducer, type EditorState } from './state'

const up = INSTRUMENTS.filter(i => i.voice === 'up')
const durations = (spec: string, inst: 'hihat' | 'kick' = 'hihat') => {
  const beat = parsePattern({ [inst]: `${spec}|${spec}|${spec}|${spec}` }).beats[0]
  return layoutBeat(beat, inst === 'kick' ? INSTRUMENTS.filter(i => i.voice === 'down') : up)
    .segments.map(s => s.duration + (s.keys.length ? '' : 'r'))
}

describe('presets', () => {
  it.each(Object.keys(PRESETS))('%s parses', name => {
    expect(parsePattern(PRESETS[name]).beats).toHaveLength(4)
  })

  it('rejects inconsistent beat lengths', () => {
    expect(() => parsePattern({ hihat: 'xx|xx|xx|xx', snare: 'x...|..|..|..' })).toThrow()
  })
})

describe('pattern edits', () => {
  it('setHit is immutable', () => {
    const p = emptyPattern()
    const q = setHit(p, 'kick', 0, 0, true)
    expect(p.beats[0].hits.kick[0]).toBe(false)
    expect(q.beats[0].hits.kick[0]).toBe(true)
    expect(q.beats[1]).toBe(p.beats[1])
  })

  it('changing subdivision keeps hits at the same time', () => {
    const p = parsePattern({ hihat: 'xx|xx|xx|xx' })
    expect(setSubdivision(p, 0, 4).beats[0].hits.hihat).toEqual([true, false, true, false])
    expect(setSubdivision(p, 0, 1).beats[0].hits.hihat).toEqual([true])
  })

  it('sanitizes stored data', () => {
    expect(sanitizePattern({ beats: [] })).toBeNull()
    expect(sanitizePattern('nope')).toBeNull()
    const p = parsePattern(PRESETS.Funk)
    expect(sanitizePattern(JSON.parse(JSON.stringify(p)))).toEqual(p)
  })
})

describe('notation layout', () => {
  it.each([
    ['....', ['qr']],
    ['x...', ['q']],
    ['xxxx', ['16', '16', '16', '16']],
    ['x.x.', ['8', '8']],
    ['x..x', ['8d', '16']],
    ['.x..', ['16r', '16', '8r']],
    ['...x', ['8r', '16r', '16']],
    ['..x.', ['8r', '8']],
    ['.x', ['8r', '8']],
  ])('%s → %j', (spec, expected) => {
    expect(durations(spec)).toEqual(expected)
  })

  it('writes triplets under a 3:2 tuplet', () => {
    const beat = parsePattern({ hihat: 'x.x|x.x|x.x|x.x' }).beats[0]
    const l = layoutBeat(beat, up)
    expect(l.tuplet).toEqual({ numNotes: 3, notesOccupied: 2 })
    expect(l.segments.map(s => s.duration)).toEqual(['8', '8', '8'])
  })

  it('stacks simultaneous instruments into one chord', () => {
    const beat = parsePattern({ hihat: 'x...|....|....|....', snare: 'x...|....|....|....' }).beats[0]
    expect(layoutBeat(beat, up).segments[0].keys).toEqual(expect.arrayContaining(['G/5/x2', 'C/5']))
  })
})

describe('history', () => {
  const song = { ...defaultSong(), groove: emptyPattern() }
  const start: EditorState = { past: [], present: song, future: [] }

  it('undo / redo', () => {
    let s = reducer(start, { type: 'setHit', part: 'groove', inst: 'kick', beat: 0, step: 0, value: true })
    s = reducer(s, { type: 'undo' })
    expect(s.present).toBe(start.present)
    s = reducer(s, { type: 'redo' })
    expect(s.present.groove.beats[0].hits.kick[0]).toBe(true)
  })

  it('a drag stroke is a single undo step', () => {
    let s = reducer(start, { type: 'setHit', part: 'groove', inst: 'kick', beat: 0, step: 0, value: true })
    s = reducer(s, { type: 'setHit', part: 'groove', inst: 'kick', beat: 0, step: 1, value: true, merge: true })
    s = reducer(s, { type: 'setHit', part: 'groove', inst: 'kick', beat: 0, step: 2, value: true, merge: true })
    expect(s.past).toHaveLength(1)
    expect(reducer(s, { type: 'undo' }).present).toBe(start.present)
  })

  it('no-op edits do not add history', () => {
    expect(reducer(start, { type: 'setHit', part: 'groove', inst: 'kick', beat: 0, step: 0, value: false })).toBe(start)
  })
})

describe('song', () => {
  const song = defaultSong()

  it('plays the groove three times, then the break bar', () => {
    expect([0, 1, 2].map(b => songBar(song, b))).toEqual([song.groove, song.groove, song.groove])
    expect(songBar(song, 3)).toEqual(breakBar(song))
  })

  it('a half-bar break keeps the groove on beats 1–2', () => {
    const bar = breakBar({ ...song, breakLength: 'half' })
    expect(bar.beats.slice(0, 2)).toEqual(song.groove.beats.slice(0, 2))
    expect(bar.beats.slice(2)).toEqual(DEFAULT_BREAK.pattern.beats.slice(2))
  })

  it('a full-bar break replaces the whole bar', () => {
    expect(breakBar({ ...song, breakLength: 'full' })).toEqual(song.fill)
  })

  it('break edits only touch the break', () => {
    const s = reducer({ past: [], present: song, future: [] }, { type: 'setHit', part: 'fill', inst: 'crash', beat: 3, step: 0, value: true })
    expect(s.present.groove).toBe(song.groove)
    expect(s.present.fill.beats[3].hits.crash[0]).toBe(true)
  })

  it('break length is undoable', () => {
    let s: EditorState = { past: [], present: song, future: [] }
    s = reducer(s, { type: 'setBreakLength', length: 'full' })
    expect(s.present.breakLength).toBe('full')
    expect(reducer(s, { type: 'undo' }).present.breakLength).toBe('half')
  })

  it('round-trips through storage', () => {
    expect(sanitizeSong(JSON.parse(JSON.stringify(song)))).toEqual(song)
    expect(sanitizeSong({ groove: song.groove })).toBeNull()
  })
})

describe('break generator', () => {
  // Small deterministic PRNG so failures are reproducible.
  const seeded = (seed: number) => () => ((seed = (seed * 16807) % 2147483647) - 1) / 2147483646
  const hasHits = (beat: { hits: Record<string, boolean[]> }) => INSTRUMENT_IDS.some(id => beat.hits[id].some(Boolean))

  it.each(['half', 'full'] as const)('fills exactly the %s-bar break', length => {
    for (let seed = 1; seed <= 200; seed++) {
      const { pattern, name } = generateFill(length, seeded(seed))
      const start = length === 'half' ? 2 : 0
      expect(pattern.beats).toHaveLength(4)
      pattern.beats.forEach((b, i) => {
        if (i < start) expect(hasHits(b)).toBe(false)
      })
      expect(hasHits(pattern.beats[start])).toBe(true)
      expect(sanitizePattern(pattern)).toEqual(pattern)
      expect(name).toBeTruthy()
    }
  })

  it('full-bar breaks never get calmer and never end on a stop', () => {
    for (const [a, b] of fillCandidates('full')) {
      expect(b.energy).toBeGreaterThanOrEqual(a.energy)
      expect(b.opener).toBeFalsy()
    }
  })

  it('does not mix triplets into a 16th-note break, except speeding up to sextuplets', () => {
    const subs = (p: { spec: Record<string, string> }) => Object.values(p.spec)[0].split('|').map(s => s.length)
    for (const [a, b] of fillCandidates('full')) {
      if (a.opener) continue
      const triplet = (n: number) => n % 3 === 0
      if (triplet(Math.max(...subs(a))) !== triplet(Math.max(...subs(b)))) expect(Math.max(...subs(b))).toBe(6)
    }
  })

  it('a new break differs from the current one', () => {
    for (let seed = 1; seed <= 50; seed++) {
      const first = generateFill('half', seeded(seed))
      expect(generateFill('half', seeded(seed), first.name).name).not.toBe(first.name)
    }
  })
})

describe('hi-hat', () => {
  it('closed and open are never on at the same step', () => {
    let p = setHit(emptyPattern(), 'hihat', 0, 0, true)
    p = setHit(p, 'openhat', 0, 0, true)
    expect(p.beats[0].hits.hihat[0]).toBe(false)
    expect(p.beats[0].hits.openhat[0]).toBe(true)
    p = setHit(p, 'hihat', 0, 0, true)
    expect(p.beats[0].hits.openhat[0]).toBe(false)
  })
})

describe('generated break name', () => {
  it('is dropped once the break is edited by hand', () => {
    const song = defaultSong()
    expect(song.fillName).toBeTruthy()
    const s = reducer({ past: [], present: song, future: [] }, { type: 'setHit', part: 'fill', inst: 'tom', beat: 3, step: 0, value: true })
    expect(s.present.fillName).toBeUndefined()
  })
})
