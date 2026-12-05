import { useCallback, useEffect, useMemo, useReducer, useRef, useState } from 'react'
import { DrumKit } from '../audio'
import { generateFill } from '../fill'
import {
  GROOVE_REPEATS, INSTRUMENTS, PRESETS, PRESET_TEMPO, breakBar, breakStart, parsePattern, songBar, type BreakLength, type Part,
} from '../model'
import { Sequencer, type Position } from '../sequencer'
import { initialState, reducer, saveSong } from '../state'
import { Notation } from './Notation'
import { StepGrid } from './StepGrid'

export function App() {
  const [state, dispatch] = useReducer(reducer, undefined, initialState)
  const [bpm, setBpm] = useState(100)
  const [volume, setVolume] = useState(0.75)
  const [playing, setPlaying] = useState(false)
  const [position, setPosition] = useState<Position | null>(null)
  const [editing, setEditing] = useState<Part>('groove')

  const song = state.present
  const kit = useMemo(() => new DrumKit(), [])
  const [kitStatus, setKitStatus] = useState<'loading' | 'ready' | 'error'>('loading')
  useEffect(() => {
    kit.ready.then(() => setKitStatus('ready'), e => { console.error(e); setKitStatus('error') })
  }, [kit])

  // The sequencer reads the latest pattern / tempo through refs, so edits apply while playing.
  const songRef = useRef(song)
  const bpmRef = useRef(bpm)
  useEffect(() => { songRef.current = song }, [song])
  useEffect(() => { bpmRef.current = bpm }, [bpm])

  const sequencer = useMemo(
    () => new Sequencer(kit, () => songRef.current, () => bpmRef.current, setPosition),
    [kit],
  )
  useEffect(() => () => sequencer.stop(), [sequencer])

  useEffect(() => saveSong(song), [song])
  useEffect(() => kit.setVolume(volume), [kit, volume])

  const togglePlay = useCallback(() => {
    if (sequencer.playing) {
      sequencer.stop()
      setPlaying(false)
    } else {
      void sequencer.start()
      setPlaying(true)
    }
  }, [sequencer])

  const { breakLength, fillName } = song
  const newBreak = useCallback(() => {
    const fill = generateFill(breakLength, Math.random, fillName)
    dispatch({ type: 'load', part: 'fill', pattern: fill.pattern, name: fill.name })
    setEditing('fill')
  }, [breakLength, fillName])

  const changeBreakLength = (length: BreakLength) => {
    if (length === breakLength) return
    // A generated break is regenerated at the new length; a hand-made one is kept as is.
    dispatch({ type: 'setBreakLength', length, fill: fillName ? generateFill(length) : undefined })
  }

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.target instanceof HTMLInputElement && e.target.type !== 'range') return
      const mod = e.metaKey || e.ctrlKey
      if (e.code === 'Space') {
        e.preventDefault()
        if (!e.repeat) togglePlay()
      } else if (mod && e.key.toLowerCase() === 'z') {
        e.preventDefault()
        dispatch({ type: e.shiftKey ? 'redo' : 'undo' })
      } else if (mod && e.key.toLowerCase() === 'y') {
        e.preventDefault()
        dispatch({ type: 'redo' })
      } else if (!mod && !e.altKey && !e.repeat && e.key.toLowerCase() === 'g') {
        newBreak()
      } else if (!mod && !e.altKey && !e.repeat) {
        const inst = INSTRUMENTS.find(i => i.key === e.key)
        if (inst) kit.preview(inst.id)
      }
    }
    // Stop a focused button from also being "clicked" by the Space key.
    const onKeyUp = (e: KeyboardEvent) => { if (e.code === 'Space') e.preventDefault() }
    window.addEventListener('keydown', onKeyDown)
    window.addEventListener('keyup', onKeyUp)
    return () => {
      window.removeEventListener('keydown', onKeyDown)
      window.removeEventListener('keyup', onKeyUp)
    }
  }, [togglePlay, kit, newBreak])

  const cursor = position
    ? { bar: position.bar, time: position.beat + position.step / songBar(song, position.bar).beats[position.beat].sub }
    : null

  const inBreak = editing === 'fill'
  const gridPattern = inBreak ? breakBar(song) : song.groove
  const gridPosition = position && (position.bar === GROOVE_REPEATS) === inBreak ? position : null

  return (
    <div className="app">
      <header className="toolbar">
        <a className="back-link" href="https://youpinadi.github.io/" title="Back to youpinadi.github.io" aria-label="Back to youpinadi.github.io">
          <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M19 12H5M11 18l-6-6 6-6" /></svg>
        </a>
        <h1>Drum Beats</h1>

        <button className={`btn btn-play ${playing ? 'is-playing' : ''}`} onClick={togglePlay} title="Space">
          {playing ? '■ Stop' : '▶ Play'}
        </button>

        {kitStatus !== 'ready' && (
          <span className={`kit-status ${kitStatus}`}>
            {kitStatus === 'loading' ? 'Loading drum kit…' : 'Could not load drum samples'}
          </span>
        )}

        <label className="control">
          <span>BPM</span>
          <input type="range" min={40} max={220} value={bpm} onChange={e => setBpm(Number(e.target.value))} />
          <output>{bpm}</output>
        </label>

        <label className="control">
          <span>Vol</span>
          <input type="range" min={0} max={1} step={0.01} value={volume} onChange={e => setVolume(Number(e.target.value))} />
        </label>

        <div className="btn-group">
          <button className="btn" onClick={() => dispatch({ type: 'undo' })} disabled={!state.past.length} title="Ctrl/⌘+Z">Undo</button>
          <button className="btn" onClick={() => dispatch({ type: 'redo' })} disabled={!state.future.length} title="Ctrl/⌘+Shift+Z">Redo</button>
          <button className="btn" onClick={() => dispatch({ type: 'clear', part: editing })} title={`Clear the ${inBreak ? 'break' : 'groove'}`}>Clear</button>
        </div>

        <div className="btn-group presets">
          {Object.keys(PRESETS).map(name => (
            <button key={name} className="btn btn-preset" onClick={() => {
              dispatch({ type: 'load', part: 'groove', pattern: parsePattern(PRESETS[name]) })
              setEditing('groove')
              if (PRESET_TEMPO[name]) setBpm(PRESET_TEMPO[name])
            }}>
              {name}
            </button>
          ))}
        </div>
      </header>

      <Notation song={song} cursor={cursor} />

      <main className="panel">
        <div className="part-bar">
          <div className="tabs" role="tablist">
            <button role="tab" aria-selected={!inBreak} className={!inBreak ? 'active' : ''} onClick={() => setEditing('groove')}>
              Groove ×{GROOVE_REPEATS}
              {position && position.bar < GROOVE_REPEATS && <span className="tab-count">{position.bar + 1}/{GROOVE_REPEATS}</span>}
            </button>
            <button role="tab" aria-selected={inBreak} className={inBreak ? 'active' : ''} onClick={() => setEditing('fill')}>
              Break
              {position?.bar === GROOVE_REPEATS && <span className="tab-count">▶</span>}
            </button>
          </div>

          {inBreak && (
            <>
              <div className="segmented" role="radiogroup" aria-label="Break length">
                {(['half', 'full'] as const).map(len => (
                  <button
                    key={len}
                    role="radio"
                    aria-checked={song.breakLength === len}
                    className={song.breakLength === len ? 'active' : ''}
                    onClick={() => changeBreakLength(len)}
                  >
                    {len === 'half' ? '½ bar' : '1 bar'}
                  </button>
                ))}
              </div>
              <button className="btn btn-generate" onClick={newBreak} title="Combine well-known fills into a new break (G)">🎲 New break</button>
              <span className="fill-name">{fillName ?? 'Custom break'}</span>
            </>
          )}
        </div>

        <StepGrid
          pattern={gridPattern}
          part={editing}
          firstEditableBeat={inBreak ? breakStart(song.breakLength) : 0}
          position={gridPosition}
          dispatch={dispatch}
          onPreview={id => kit.preview(id)}
        />
      </main>

      <footer className="footer">
        The groove plays {GROOVE_REPEATS}×, then the break bar · click or drag across cells to place hits ·
        pick a subdivision per beat above the grid ·{' '}
        <kbd>Space</kbd> play/stop · <kbd>1</kbd>–<kbd>6</kbd> preview sounds · click a hi-hat cell twice for an open hat · <kbd>G</kbd> new break · <kbd>⌘/Ctrl+Z</kbd> undo
      </footer>
    </div>
  )
}
