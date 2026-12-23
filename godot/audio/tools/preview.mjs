// Offline listening copy. Collapse the game's synchronized stems to the four
// anchor arrangements. Decoding data embedded in a local script works offline.
import { readFileSync, writeFileSync, mkdirSync, mkdtempSync, rmSync } from 'node:fs'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import { fileURLToPath } from 'node:url'
import { execFileSync } from 'node:child_process'

const root = fileURLToPath(new URL('../', import.meta.url))
const out = process.argv[2] || join(root, '../../output/white-ash')
const code = readFileSync(join(root, 'audio.gd'), 'utf8')
const rows = code.match(/const LAYERS := \{([\s\S]*?)\}/)[1]
const levels = Object.fromEntries([...rows.matchAll(/(\w+)\s*=\s*(\[[^\]]+\])/g)].map(([, name, a]) => [name, JSON.parse(a)]))
const gain = Number(code.match(/const MUSIC_GAIN := ([\d.]+)/)[1])
const manifest = JSON.parse(readFileSync(join(root, 'bank/manifest.json')))
const files = { ...manifest.stems, rush: '../cues/rush.ogg' }
const args = Object.values(files).flatMap(file => ['-i', join(root, 'bank', file)])
const data = []
const temp = mkdtempSync(join(tmpdir(), 'ashfall-score-'))
const ffmpeg = (options, output = false) => execFileSync(process.env.FFMPEG || 'ffmpeg',
  ['-nostdin', '-hide_banner', '-v', 'error', '-xerror', ...options], { maxBuffer: 64 * 1024 * 1024, stdio: ['ignore', output ? 'pipe' : 'ignore', 'inherit'] })

try {
  for (let level = 0; level < 4; ++level) {
    const path = join(temp, level + '.mp3')
    const weights = Object.keys(files).map(k => levels[k][level] * gain)
    const filter = 'amix=inputs=' + weights.length + ':normalize=0:duration=shortest:weights=' + weights.join(' ')
    ffmpeg([...args, '-filter_complex', filter, '-map_metadata', '-1', '-ar', '48000', '-ac', '2', '-c:a', 'libmp3lame', '-b:a', '160k', path])
    const raw = ffmpeg(['-i', path, '-f', 'f32le', '-'], true)
    const samples = new Float32Array(raw.buffer, raw.byteOffset, raw.length / 4)
    if (samples.length !== manifest.loopSamples * 2) throw new Error('Incorrect sample count')
    let sum = 0, peak = 0
    for (const x of samples) { sum += x * x; peak = Math.max(peak, Math.abs(x)) }
    if (peak >= 0.999) throw new Error('Clipped preview')
    console.log('Level', level, samples.length / 2, 'frames', (10 * Math.log10(sum / samples.length)).toFixed(2), 'dB RMS', (20 * Math.log10(peak)).toFixed(2), 'dB peak')
    data.push(readFileSync(path).toString('base64'))
  }
  data.push(readFileSync(join(root, 'cues/danger.wav')).toString('base64'))
  mkdirSync(out, { recursive: true })
  writeFileSync(join(out, 'score-data.js'), 'window.ashTracks=' + JSON.stringify(data) + '\n')
} finally {
  rmSync(temp, { recursive: true, force: true })
}
