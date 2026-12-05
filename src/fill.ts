import {
  BEATS_PER_BAR, breakStart, emptyBeat, parseBeat,
  type Beat, type BreakLength, type InstrumentId, type Pattern,
} from './model'

/**
 * A well-known two-beat drum fill, in the same text form as presets
 * (`|` separates the two beats, the length of a beat sets its subdivision).
 */
interface Phrase {
  name: string
  spec: Partial<Record<InstrumentId, string>>
  /** Intensity 0–3. In a full-bar break the second half is never calmer than the first. */
  energy: number
  /** Only makes sense to open a full-bar break (it leaves space after it). */
  opener?: boolean
  /** Hands-only 16ths that can take double kick underneath (metal). */
  doubleKick?: boolean
}

/** Classic fills, orchestrated high → low (snare, then tom, then feet). */
const PHRASES: Phrase[] = [
  // ── Straight 16ths ──
  { name: 'Snare roll', energy: 2, doubleKick: true,
    spec: { snare: 'xxxx|xxxx' } },
  { name: 'Snare → tom', energy: 2, doubleKick: true,
    spec: { snare: 'xxxx|....', tom: '....|xxxx' } },
  { name: 'Down the kit', energy: 2, doubleKick: true,
    spec: { snare: 'xx..|....', tom: '..xx|xxxx' } },
  { name: 'Paradiddle', energy: 2, doubleKick: true, // RLRR LRLL, right hand on the tom
    spec: { tom: 'x.xx|.x..', snare: '.x..|x.xx' } },
  { name: 'Gallop', energy: 1, doubleKick: true, // 8th + two 16ths
    spec: { snare: 'x.xx|....', tom: '....|x.xx' } },
  { name: 'Linear', energy: 2, // hand, hand, foot, hand: no two limbs at once
    spec: { snare: 'xx.x|....', tom: '....|xx.x', kick: '..x.|..x.' } },
  { name: '8ths over double kick', energy: 2,
    spec: { snare: 'x...|x...', tom: '..x.|..x.', kick: 'xxxx|xxxx' } },
  { name: 'Blast', energy: 3,
    spec: { snare: '.x.x|.x.x', kick: 'x.x.|x.x.', crash: 'x...|....' } },
  { name: '3-3-2 stabs', energy: 3, // unison hits on 16ths 1, 4, 7
    spec: { crash: 'x..x|..x.', kick: 'x..x|..x.', snare: 'x..x|..x.' } },
  { name: 'Stop', energy: 0, opener: true, // hit and let it ring
    spec: { crash: 'x...|....', kick: 'x...|....' } },

  // ── Triplets / sextuplets ──
  { name: 'Bonham triplets', energy: 2, // hand, hand, foot
    spec: { snare: 'x..|x..', tom: '.x.|.x.', kick: '..x|..x' } },
  { name: 'Triplet roll → tom', energy: 2,
    spec: { snare: 'xxx|...', tom: '...|xxx' } },
  { name: 'Sextuplets RLRLFF', energy: 3,
    spec: { snare: 'x.x...|x.x...', tom: '.x.x..|.x.x..', kick: '....xx|....xx' } },
  { name: 'Sextuplet roll → tom', energy: 3,
    spec: { snare: 'xxxxxx|xxx...', tom: '......|...xxx' } },
]

function phraseBeats(p: Phrase): Beat[] {
  const beats: Partial<Record<InstrumentId, string>>[] = [{}, {}]
  for (const [id, line] of Object.entries(p.spec) as [InstrumentId, string][]) {
    line.split('|').forEach((seg, b) => { beats[b][id] = seg })
  }
  return beats.map(parseBeat)
}

/** Fastest subdivision used by the phrase: 4 = 16ths, 3 = triplets, 6 = sextuplets. */
const rate = (p: Phrase) => Math.max(...phraseBeats(p).map(b => b.sub))
const isTriplet = (p: Phrase) => rate(p) % 3 === 0

/**
 * Can `b` follow `a` in a full-bar break? Stay in the same feel (16ths or triplets),
 * or speed up into sextuplets; and never drop in intensity.
 */
function fits(a: Phrase, b: Phrase): boolean {
  if (b.opener) return false
  if (b.energy < a.energy) return false
  return a.opener || isTriplet(a) === isTriplet(b) || rate(b) === 6
}

export interface Fill {
  pattern: Pattern
  name: string
}

/** Every break the generator can produce for a given length, before the double-kick option. */
export function fillCandidates(length: BreakLength): Phrase[][] {
  const playable = PHRASES.filter(p => !p.opener)
  if (length === 'half') return playable.map(p => [p])
  return PHRASES.flatMap(a => PHRASES.filter(b => fits(a, b)).map(b => [a, b]))
}

function build(length: BreakLength, phrases: Phrase[], doubleKick: boolean): Fill {
  const beats: Beat[] = Array.from({ length: breakStart(length) }, () => emptyBeat())
  for (const p of phrases) {
    for (const beat of phraseBeats(p)) {
      if (doubleKick && p.doubleKick && beat.sub === 4 && !beat.hits.kick.some(Boolean)) {
        beat.hits.kick = beat.hits.kick.map(() => true)
      }
      beats.push(beat)
    }
  }
  const [a, b] = phrases
  let name = !b ? a.name : a === b ? `${a.name} ×2` : `${a.name} → ${b.name}`
  if (doubleKick) name += ' + double kick'
  return { pattern: { beats: beats.slice(0, BEATS_PER_BAR) }, name }
}

/**
 * Builds a break from well-known fills: one for a half bar, two that fit together for a full bar.
 * `avoid` is the name of the current break, so that a new one always sounds different.
 */
export function generateFill(length: BreakLength, random: () => number = Math.random, avoid?: string): Fill {
  const candidates = fillCandidates(length)
  for (let attempt = 0; ; attempt++) {
    const phrases = candidates[Math.floor(random() * candidates.length)]
    const doubleKick = phrases.some(p => p.doubleKick) && random() < 0.3
    const fill = build(length, phrases, doubleKick)
    if (fill.name !== avoid || attempt >= 10) return fill
  }
}

/** Break loaded with the default song. */
export const DEFAULT_BREAK: Fill = build('half', [PHRASES.find(p => p.name === 'Bonham triplets')!], false)
