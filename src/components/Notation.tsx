import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { GROOVE_REPEATS, type Song } from '../model'
import { NOTATION_HEIGHT, renderSong, type TimeToX } from '../notation'

const MIN_WIDTH = 640

interface Props {
  song: Song
  /** Playback position: bar of the song (0..3) and time in beats within it, or null when stopped. */
  cursor: { bar: number; time: number } | null
}

export function Notation({ song, cursor }: Props) {
  const wrapper = useRef<HTMLDivElement>(null)
  const canvas = useRef<HTMLDivElement>(null)
  const [width, setWidth] = useState(0)
  const [maps, setMaps] = useState<TimeToX[] | null>(null)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    const el = wrapper.current!
    const ro = new ResizeObserver(([entry]) => setWidth(Math.max(MIN_WIDTH, Math.floor(entry.contentRect.width))))
    ro.observe(el)
    return () => ro.disconnect()
  }, [])

  useLayoutEffect(() => {
    if (!width || !canvas.current) return
    try {
      setMaps(renderSong(canvas.current, song, width))
      setError(null)
    } catch (e) {
      console.error(e)
      setError('Unable to render this pattern as notation.')
    }
  }, [song, width])

  return (
    <div className="notation" ref={wrapper}>
      <div className="notation-scroll" style={{ height: NOTATION_HEIGHT }}>
        <div ref={canvas} />
        {cursor !== null && maps && (
          <div
            className="notation-cursor"
            // The three groove bars are written once, between repeat signs.
            style={{ transform: `translateX(${maps[cursor.bar < GROOVE_REPEATS ? 0 : 1](cursor.time)}px)` }}
          />
        )}
      </div>
      {error && <p className="notation-error">{error}</p>}
    </div>
  )
}
