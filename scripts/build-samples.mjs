// Builds the drum samples in public/samples from open-licensed multi-mic recordings.
//
// Each output file is one take: the drum's close mic(s), overheads and room mics
// panned and summed, then processed like a metal drum production (EQ + compression),
// trimmed and faded, then leveled per instrument like a metal mix (kick & snare upfront).
//
// Usage: node scripts/build-samples.mjs <downloadDir> public/samples
// Requires ffmpeg-static (npm i --no-save ffmpeg-static) or FFMPEG=/path/to/ffmpeg.
import { execFileSync, spawnSync } from 'node:child_process'
import { existsSync, mkdirSync } from 'node:fs'
import { join } from 'node:path'

const ffmpeg = process.env.FFMPEG ?? (await import('ffmpeg-static')).default
const [dlDir, outDir] = process.argv.slice(2)
if (!dlDir || !outDir) throw new Error('Usage: node scripts/build-samples.mjs <downloadDir> <outDir>')
mkdirSync(dlDir, { recursive: true })
mkdirSync(outDir, { recursive: true })

// MuldjordKit by Lars Muldjord (CC BY 4.0), SFZ port in sfzinstruments.
const MK = 'https://raw.githubusercontent.com/sfzinstruments/DrumGizmo.MuldjordKit/master/DrumGizmo/MuldjordKit/Samples'

/** Mic mix: [mic, gain, pan(-1..1)]. OH and room pairs are hard-panned. */
const room = (oh, amb) => [['OHL', oh, -1], ['OHR', oh, 1], ['AmbL', amb, -1], ['AmbR', amb, 1]]
const mk = (piece, takes, mics) => takes.map(n => mics.map(([mic, gain, pan]) => ({ url: `${MK}/${piece}/${n}-${piece}-${mic}.flac`, gain, pan })))
const eq = (f, g, w = 1) => `equalizer=f=${f}:t=q:w=${w}:g=${g}`
const comp = (attackMs, ratio = 4) => `acompressor=threshold=0.125:ratio=${ratio}:attack=${attackMs}:release=90:makeup=1`

const SPEC = {
  // Tight, clicky kick that stays defined on fast double-bass runs.
  kick: {
    dur: 0.5,
    takes: mk('KdrumL', [22, 23, 24, 25], [['KdrumL', 1, 0], ...room(0.3, 0.12)]),
    fx: ['highpass=f=30', eq(55, 5), eq(350, -9, 1.2), eq(4000, 8), eq(9000, 2), comp(3, 5)],
  },
  // Fat body + crack, with room for size.
  snare: {
    dur: 1.0,
    takes: mk('Snare', [53, 54, 55, 56], [['Snare_top', 1, 0], ['Snare_bottom', 0.45, 0], ...room(0.6, 0.55)]),
    fx: ['highpass=f=80', eq(200, 4), eq(900, -3), eq(5000, 4), comp(8)],
  },
  tom: {
    dur: 1.5,
    takes: mk('Tom1', [6, 7, 8, 9], [['Tom1', 1, -0.3], ...room(0.5, 0.45)]),
    fx: ['highpass=f=50', eq(110, 4), eq(450, -6), eq(4000, 4), comp(10)],
  },
  hihat: {
    dur: 0.45,
    takes: mk('HihatClosed', [19, 20, 21, 22], [['Hihat', 1, -0.4], ...room(0.5, 0.15)]),
    fx: ['highpass=f=300'],
  },
  openhat: {
    dur: 1.6,
    takes: mk('HihatOpen', [15, 16, 17, 18], [['Hihat', 1, -0.4], ...room(0.5, 0.25)]),
    fx: ['highpass=f=300'],
  },
  crash: {
    dur: 2.4,
    takes: mk('CrashL', [6, 7, 8, 9], room(1, 0.5)),
    fx: ['highpass=f=250'],
  },
}

/** Loudest take of each instrument is brought to this peak (dBFS); takes keep their relative levels. */
const TARGET_PEAK_DB = { kick: -1, snare: -1.5, tom: -3, hihat: -11, openhat: -10, crash: -8 }

const ff = args => execFileSync(ffmpeg, ['-hide_banner', '-loglevel', 'error', '-y', ...args], { stdio: ['ignore', 'pipe', 'pipe'] })

function download(url) {
  const file = join(dlDir, decodeURIComponent(url.split('/').slice(-2).join('__')))
  if (!existsSync(file)) execFileSync('curl', ['-sfL', '--retry', '3', '-o', file, url])
  return file
}

function peakDb(file) {
  const { stderr } = spawnSync(ffmpeg, ['-hide_banner', '-i', file, '-af', 'volumedetect', '-f', 'null', '-'], { encoding: 'utf8' })
  return Number(/max_volume: (-?[\d.]+) dB/.exec(stderr)[1])
}

// Pass 1: pan + sum mics, process, trim; measure peaks.
const rendered = []
for (const [id, spec] of Object.entries(SPEC)) {
  spec.takes.forEach((mics, i) => {
    const files = mics.map(m => download(m.url))
    const pre = mics.map((m, k) => {
      // Constant-power pan of a mono mic into stereo.
      const angle = ((m.pan + 1) / 2) * (Math.PI / 2)
      const l = (m.gain * Math.cos(angle)).toFixed(4)
      const r = (m.gain * Math.sin(angle)).toFixed(4)
      return `[${k}:a]aformat=sample_fmts=fltp:sample_rates=44100,pan=stereo|c0=${l}*c0|c1=${r}*c0[a${k}]`
    })
    const chain = [
      `${mics.map((_, k) => `[a${k}]`).join('')}amix=inputs=${mics.length}:normalize=0:duration=longest`,
      ...spec.fx,
      'silenceremove=start_periods=1:start_threshold=-50dB:start_silence=0.001',
      `atrim=0:${spec.dur}`,
      `afade=t=out:st=${(spec.dur * 0.6).toFixed(3)}:d=${(spec.dur * 0.4).toFixed(3)}`,
    ].join(',')
    const tmp = join(dlDir, `mix_${id}_${i + 1}.wav`)
    ff([...files.flatMap(f => ['-i', f]), '-filter_complex', `${pre.join(';')};${chain}[out]`, '-map', '[out]', '-c:a', 'pcm_f32le', tmp])
    rendered.push({ id, n: i + 1, tmp, peak: peakDb(tmp) })
  })
}

// Pass 2: one gain per instrument, encode FLAC.
const maxPeak = {}
for (const r of rendered) maxPeak[r.id] = Math.max(maxPeak[r.id] ?? -Infinity, r.peak)
for (const r of rendered) {
  const gain = TARGET_PEAK_DB[r.id] - maxPeak[r.id]
  const out = join(outDir, `${r.id}-${r.n}.flac`)
  ff(['-i', r.tmp, '-af', `volume=${gain}dB`, '-c:a', 'flac', '-sample_fmt', 's16', '-compression_level', '8', out])
  console.log(`${r.id}-${r.n}.flac  peak ${(r.peak + gain).toFixed(1)} dBFS`)
}
