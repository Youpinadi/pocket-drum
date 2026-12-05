import {
  DEFAULT_PRESET, PRESETS, emptyPattern, parsePattern, sanitizePattern, sanitizeSong, setHit, setSubdivision,
  type BreakLength, type InstrumentId, type Part, type Pattern, type Song, type Subdivision,
} from './model'
import { DEFAULT_BREAK } from './fill'

const HISTORY_LIMIT = 100
const STORAGE_KEY = 'drum-beats:song'
/** Single-bar pattern saved by earlier versions, migrated into the groove. */
const LEGACY_STORAGE_KEY = 'drum-beats:pattern'

export interface EditorState {
  past: Song[]
  present: Song
  future: Song[]
}

export type Action =
  /** `merge` folds the change into the previous history entry (used while click-dragging). */
  | { type: 'setHit'; part: Part; inst: InstrumentId; beat: number; step: number; value: boolean; merge?: boolean }
  | { type: 'setSubdivision'; part: Part; beat: number; sub: Subdivision }
  /** `name`: name of a generated break. */
  | { type: 'load'; part: Part; pattern: Pattern; name?: string }
  | { type: 'clear'; part: Part }
  /** `fill`: a break regenerated for the new length, applied in the same undo step. */
  | { type: 'setBreakLength'; length: BreakLength; fill?: { pattern: Pattern; name: string } }
  | { type: 'undo' }
  | { type: 'redo' }

function commit(state: EditorState, next: Song, merge = false): EditorState {
  if (next === state.present) return state
  if (merge) return { ...state, present: next }
  return {
    past: [...state.past, state.present].slice(-HISTORY_LIMIT),
    present: next,
    future: [],
  }
}

/** Applies `fn` to one part of the song, keeping the song identity when nothing changed. */
function updatePart(song: Song, part: Part, fn: (p: Pattern) => Pattern, fillName?: string): Song {
  const next = fn(song[part])
  if (next === song[part]) return song
  const updated: Song = { ...song, [part]: next }
  // A generated break keeps its name only until it is edited by hand.
  if (part === 'fill') updated.fillName = fillName
  if (updated.fillName === undefined) delete updated.fillName
  return updated
}

export function reducer(state: EditorState, action: Action): EditorState {
  const song = state.present
  switch (action.type) {
    case 'setHit':
      return commit(state, updatePart(song, action.part, p => setHit(p, action.inst, action.beat, action.step, action.value)), action.merge)
    case 'setSubdivision':
      return commit(state, updatePart(song, action.part, p => setSubdivision(p, action.beat, action.sub)))
    case 'load':
      return commit(state, updatePart(song, action.part, () => action.pattern, action.name))
    case 'clear':
      return commit(state, updatePart(song, action.part, () => emptyPattern()))
    case 'setBreakLength': {
      if (song.breakLength === action.length) return state
      const next: Song = { ...song, breakLength: action.length }
      return commit(state, action.fill ? { ...next, fill: action.fill.pattern, fillName: action.fill.name } : next)
    }
    case 'undo': {
      if (state.past.length === 0) return state
      return {
        past: state.past.slice(0, -1),
        present: state.past[state.past.length - 1],
        future: [state.present, ...state.future],
      }
    }
    case 'redo': {
      if (state.future.length === 0) return state
      return {
        past: [...state.past, state.present],
        present: state.future[0],
        future: state.future.slice(1),
      }
    }
  }
}

export function defaultSong(): Song {
  return { groove: parsePattern(PRESETS[DEFAULT_PRESET]), fill: DEFAULT_BREAK.pattern, fillName: DEFAULT_BREAK.name, breakLength: 'half' }
}

function loadSong(): Song | null {
  try {
    const raw = localStorage.getItem(STORAGE_KEY)
    if (raw) return sanitizeSong(JSON.parse(raw))
    const legacy = localStorage.getItem(LEGACY_STORAGE_KEY)
    const groove = legacy ? sanitizePattern(JSON.parse(legacy)) : null
    if (groove) return { ...defaultSong(), groove }
  } catch {
    // Corrupt or unavailable storage: fall back to the default song.
  }
  return null
}

export function initialState(): EditorState {
  return { past: [], present: loadSong() ?? defaultSong(), future: [] }
}

export function saveSong(song: Song) {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(song))
  } catch {
    // Storage full or disabled: persistence is best-effort.
  }
}
