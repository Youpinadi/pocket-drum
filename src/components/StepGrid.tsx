import { useEffect, useRef, type Dispatch } from 'react'
import {
  HAT_PAIR, INSTRUMENTS, SUBDIVISIONS, getInstrument, type Beat, type Instrument, type InstrumentId, type Part, type Pattern,
  type Subdivision,
} from '../model'
import type { Action } from '../state'

const SUB_LABELS: Record<Subdivision, { label: string; title: string }> = {
  1: { label: '♩', title: 'Quarter note' },
  2: { label: '♫', title: 'Eighth notes' },
  4: { label: '♬', title: 'Sixteenth notes' },
  3: { label: '3', title: 'Eighth-note triplets' },
  6: { label: '6', title: 'Sixteenth-note sextuplets' },
}

/** The open hi-hat has no row: it is the third state of a hi-hat cell. */
const ROWS = INSTRUMENTS.filter(i => i.id !== HAT_PAIR.open)
const OPEN_HAT = getInstrument(HAT_PAIR.open)

/** 0 = off, 1 = on (closed for the hi-hat), 2 = open hi-hat. */
type CellState = 0 | 1 | 2

function cellState(beat: Beat, inst: InstrumentId, step: number): CellState {
  if (beat.hits[inst][step]) return 1
  return inst === HAT_PAIR.closed && beat.hits[HAT_PAIR.open][step] ? 2 : 0
}

/** Click cycles off → on → off, or off → closed → open → off on the hi-hat row. */
function nextState(inst: InstrumentId, state: CellState): CellState {
  if (inst !== HAT_PAIR.closed) return state ? 0 : 1
  return ((state + 1) % 3) as CellState
}

interface Props {
  /** The bar shown: the groove, or bar 4 (groove beats + break) when editing the break. */
  pattern: Pattern
  part: Part
  /** Beats before this one are shown for context but belong to the groove (read-only). */
  firstEditableBeat: number
  /** Step currently audible in this bar, if any. */
  position: { beat: number; step: number } | null
  dispatch: Dispatch<Action>
  onPreview: (id: InstrumentId) => void
}

export function StepGrid({ pattern, part, firstEditableBeat, position, dispatch, onPreview }: Props) {
  // While the pointer is held down, dragging over cells paints them with the same value.
  const paint = useRef<CellState | null>(null)

  useEffect(() => {
    const end = () => { paint.current = null }
    window.addEventListener('pointerup', end)
    window.addEventListener('pointercancel', end)
    return () => {
      window.removeEventListener('pointerup', end)
      window.removeEventListener('pointercancel', end)
    }
  }, [])

  const apply = (inst: InstrumentId, beat: number, step: number, state: CellState, merge: boolean) => {
    if (beat < firstEditableBeat) return
    if (state === 0) {
      dispatch({ type: 'setHit', part, inst, beat, step, value: false, merge })
      // Clearing a hi-hat step clears both closed and open.
      if (inst === HAT_PAIR.closed) dispatch({ type: 'setHit', part, inst: HAT_PAIR.open, beat, step, value: false, merge: true })
      return
    }
    // Turning one hi-hat on turns the other off at that step (see setHit).
    const target = state === 2 ? HAT_PAIR.open : inst
    dispatch({ type: 'setHit', part, inst: target, beat, step, value: true, merge })
    onPreview(target)
  }

  const cellStyle = (inst: Instrument, state: CellState) => {
    const color = state === 2 ? OPEN_HAT.color : inst.color
    return state ? { background: color, borderColor: color } : undefined
  }

  return (
    <div className="grid" style={{ gridTemplateColumns: `auto repeat(${pattern.beats.length}, 1fr)` }}>
      <div />
      {pattern.beats.map((beat, b) => (
        <div key={b} className="grid-beat-header">
          <span className="grid-beat-number">{b + 1}</span>
          {b < firstEditableBeat ? <span className="grid-locked-note">groove</span> : <div className="sub-picker" role="radiogroup" aria-label={`Beat ${b + 1} subdivision`}>
            {SUBDIVISIONS.map(sub => (
              <button
                key={sub}
                role="radio"
                aria-checked={beat.sub === sub}
                title={SUB_LABELS[sub].title}
                className={beat.sub === sub ? 'active' : ''}
                onClick={() => dispatch({ type: 'setSubdivision', part, beat: b, sub })}
              >
                {SUB_LABELS[sub].label}
              </button>
            ))}
          </div>}
        </div>
      ))}

      {ROWS.map(inst => (
        <div key={inst.id} className="grid-row" style={{ display: 'contents' }}>
          <button className="grid-label" onClick={() => onPreview(inst.id)} title={`Preview (key ${inst.key})`}>
            <span className="dot" style={{ background: inst.color }} />
            {inst.name}
            <kbd>{inst.key}</kbd>
            {inst.id === HAT_PAIR.closed && <kbd className="kbd-extra" title={`Open hat (key ${OPEN_HAT.key})`}>{OPEN_HAT.key}</kbd>}
          </button>
          {pattern.beats.map((beat, b) => (
            <div key={b} className={`grid-beat ${position?.beat === b ? 'playing' : ''} ${b < firstEditableBeat ? 'locked' : ''}`}>
              {beat.hits[inst.id].map((_, s) => {
                const state = cellState(beat, inst.id, s)
                const current = position?.beat === b && position.step === s
                const label = state === 2 ? 'open' : state && inst.id === HAT_PAIR.closed ? 'closed' : state ? 'on' : 'off'
                return (
                  <button
                    key={s}
                    disabled={b < firstEditableBeat}
                    className={`cell ${state ? 'on' : ''} ${state === 2 ? 'open' : ''} ${current ? 'current' : ''}`}
                    style={cellStyle(inst, state)}
                    aria-label={`${inst.name}, beat ${b + 1}, step ${s + 1}: ${label}`}
                    onPointerDown={e => {
                      if (e.button !== 0) return
                      // Release implicit touch capture so pointerenter fires on other cells.
                      e.currentTarget.releasePointerCapture(e.pointerId)
                      paint.current = nextState(inst.id, state)
                      apply(inst.id, b, s, paint.current, false)
                    }}
                    onPointerEnter={() => {
                      if (paint.current === null) return
                      // Only the hi-hat row has an "open" state; elsewhere it paints a plain hit.
                      const value = inst.id === HAT_PAIR.closed ? paint.current : (Math.min(paint.current, 1) as CellState)
                      if (value !== state) apply(inst.id, b, s, value, true)
                    }}
                    // Keyboard activation (Enter/Space) only: pointer clicks are handled above.
                    onClick={e => { if (e.detail === 0) apply(inst.id, b, s, nextState(inst.id, state), false) }}
                  />
                )
              })}
            </div>
          ))}
        </div>
      ))}
    </div>
  )
}
