// Original soundtrack for the demo video, synthesized from scratch (no samples, no licensing).
//   node music.mjs  → music.wav (27 s, 44.1 kHz stereo), deterministic.
// Calm electronic: warm pad, plucked arpeggio with delay, soft kick and hats,
// plus UI clicks synced to the cursor clicks in video.html.
import { writeFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const SR = 44100;
const DURATION = 27;
const N = SR * DURATION;
const BPM = 100;
const BEAT = 60 / BPM;      // 0.6 s
const BAR = BEAT * 4;       // 2.4 s
const CLICKS = [4.4, 6.9, 10.8, 13.4]; // keep in sync with video.html

const L = new Float32Array(N), R = new Float32Array(N);
const padBus = new Float32Array(N), arpBus = new Float32Array(N); // reverb sends

let seed = 42; // deterministic noise
const rand = () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 4294967296) * 2 - 1;
const midi = m => 440 * Math.pow(2, (m - 69) / 12);
const env = (t, a, d, len) => t < 0 ? 0 : t < a ? t / a : t < len ? 1 : Math.max(0, 1 - (t - len) / d);

// Fmaj7 – Am7 – Cmaj7 – G6, voiced around middle C, bass an octave below
const CHORDS = [
  { bass: 41, notes: [53, 57, 60, 64] },
  { bass: 45, notes: [52, 55, 57, 60] },
  { bass: 48, notes: [52, 55, 59, 60] },
  { bass: 43, notes: [50, 55, 59, 64] },
];
const chordAt = t => CHORDS[Math.floor(t / BAR) % CHORDS.length];
const END_CHORD = { bass: 41, notes: [53, 57, 60, 64, 67] }; // outro resolves on Fmaj9

function add(buf, start, samples, gain = 1) {
  const s0 = Math.floor(start * SR);
  for (let i = 0; i < samples.length && s0 + i < N; i++) if (s0 + i >= 0) buf[s0 + i] += samples[i] * gain;
}

// Pad: detuned additive tones per chord, slow swell
function pad(freqs, len, gain) {
  const n = Math.floor((len + 1.6) * SR), out = new Float32Array(n);
  for (const f of freqs) for (const det of [-0.12, 0.12]) {
    const ff = f * Math.pow(2, det / 12);
    for (let i = 0; i < n; i++) {
      const t = i / SR, w = 2 * Math.PI * ff * t;
      out[i] += (Math.sin(w) + .28 * Math.sin(2 * w) + .1 * Math.sin(3 * w)) * env(t, .9, 1.4, len);
    }
  }
  const k = gain / (freqs.length * 2);
  for (let i = 0; i < n; i++) out[i] *= k;
  return out;
}

// Pluck: sine with a little FM bite and exponential decay
function pluck(f, gain) {
  const n = Math.floor(1.2 * SR), out = new Float32Array(n);
  for (let i = 0; i < n; i++) {
    const t = i / SR, e = Math.exp(-t * 5.5) * Math.min(1, t / .004);
    out[i] = Math.sin(2 * Math.PI * f * t + 1.4 * Math.exp(-t * 18) * Math.sin(2 * Math.PI * f * 2 * t)) * e * gain;
  }
  return out;
}

function bass(f, len, gain) {
  const n = Math.floor((len + .3) * SR), out = new Float32Array(n);
  for (let i = 0; i < n; i++) {
    const t = i / SR, w = 2 * Math.PI * f * t;
    out[i] = (Math.sin(w) + .2 * Math.sin(2 * w)) * env(t, .02, .3, len) * gain;
  }
  return out;
}

function kick(gain) {
  const n = Math.floor(.35 * SR), out = new Float32Array(n);
  let ph = 0;
  for (let i = 0; i < n; i++) {
    const t = i / SR, f = 45 + 75 * Math.exp(-t * 30);
    ph += 2 * Math.PI * f / SR;
    out[i] = Math.sin(ph) * Math.exp(-t * 9) * gain;
  }
  return out;
}

function hat(gain) {
  const n = Math.floor(.06 * SR), out = new Float32Array(n);
  let prev = 0;
  for (let i = 0; i < n; i++) {
    const x = rand(), hp = x - prev; prev = x; // crude high-pass
    out[i] = hp * Math.exp(-i / SR * 70) * gain;
  }
  return out;
}

function click(gain) {
  const n = Math.floor(.03 * SR), out = new Float32Array(n);
  for (let i = 0; i < n; i++) {
    const t = i / SR;
    out[i] = (Math.sin(2 * Math.PI * 2400 * t) * .6 + rand() * .4) * Math.exp(-t * 260) * gain;
  }
  return out;
}

// --- Arrangement -----------------------------------------------------------
const bars = Math.ceil(DURATION / BAR);
for (let b = 0; b < bars; b++) {
  const t0 = b * BAR;
  const outro = t0 >= 23.2 - BAR / 2;
  const c = outro ? END_CHORD : chordAt(t0);
  add(padBus, t0, pad(c.notes.map(midi), outro ? DURATION - t0 : BAR, outro ? .5 : .42));
  if (outro) break;
  if (t0 >= BAR) add(L, t0, bass(midi(c.bass - 12), BAR - .1, .22)), add(R, t0, bass(midi(c.bass - 12), BAR - .1, .22));
}

// Arpeggio from the desktop reveal (3 s) to the outro, eighth notes, pattern up-down
const arpStart = 3.0, arpEnd = 23.2;
const PATTERN = [0, 1, 2, 3, 2, 1, 3, 2];
for (let t = Math.ceil(arpStart / (BEAT / 2)) * (BEAT / 2), i = 0; t < arpEnd; t += BEAT / 2, i++) {
  const c = chordAt(t), note = c.notes[PATTERN[i % PATTERN.length]] + 12;
  const accent = i % 2 === 0 ? 1 : .7;
  const fadeIn = Math.min(1, (t - arpStart) / 2.4);
  add(arpBus, t, pluck(midi(note), .16 * accent * fadeIn));
}

// Drums once the panel is open, out for the outro
for (let t = 4.8; t < 22.8; t += BEAT) {
  const beat = Math.round((t - 4.8) / BEAT) % 4;
  if (beat === 0 || beat === 2) { const k = kick(.5); add(L, t, k); add(R, t, k); }
  const h = hat(.03); add(L, t + BEAT / 2, h, .9); add(R, t + BEAT / 2, h, 1.1);
}

// Soft riser into the outro and a low hit on the outro card
{
  const n = Math.floor(2.0 * SR), riser = new Float32Array(n);
  let lp = 0;
  for (let i = 0; i < n; i++) { const t = i / SR; lp += (rand() - lp) * (.02 + .25 * t / 2); riser[i] = lp * (t / 2) * .12; }
  add(L, 21.2, riser); add(R, 21.2, riser);
  const k = kick(.55); add(L, 23.2, k); add(R, 23.2, k);
}

for (const t of CLICKS) { const c = click(.22); add(L, t, c); add(R, t, c, .9); }

// --- Effects ---------------------------------------------------------------
// Ping-pong delay on the arp (dotted eighth)
{
  const d = Math.floor(BEAT * .75 * SR), fb = .38, mix = .32;
  const dl = new Float32Array(N), dr = new Float32Array(N);
  for (let i = 0; i < N; i++) {
    const inL = arpBus[i] + (i >= d ? dr[i - d] * fb : 0);
    const inR = i >= d ? dl[i - d] : 0;
    dl[i] = inL; dr[i] = inR;
    L[i] += arpBus[i] * .85 + dr[i] * mix;
    R[i] += arpBus[i] * .85 + dl[i] * mix;
  }
}

// Schroeder reverb on pad + arp
function reverb(input, combs, allpasses) {
  const out = new Float32Array(N);
  for (const [len, g] of combs) {
    const buf = new Float32Array(len); let idx = 0, lp = 0;
    for (let i = 0; i < N; i++) {
      const y = buf[idx]; lp = y * .7 + lp * .3;
      buf[idx] = input[i] + lp * g; idx = (idx + 1) % len;
      out[i] += y / combs.length;
    }
  }
  for (const len of allpasses) {
    const buf = new Float32Array(len); let idx = 0;
    for (let i = 0; i < N; i++) {
      const b = buf[idx], x = out[i];
      out[i] = -x * .5 + b; buf[idx] = x + b * .5; idx = (idx + 1) % len;
    }
  }
  return out;
}
const send = new Float32Array(N);
for (let i = 0; i < N; i++) send[i] = padBus[i] + arpBus[i] * .6;
const revL = reverb(send, [[1557, .84], [1617, .84], [1491, .84], [1422, .84]], [225, 556]);
const revR = reverb(send, [[1580, .84], [1640, .84], [1514, .84], [1445, .84]], [248, 579]);
for (let i = 0; i < N; i++) {
  L[i] += padBus[i] * .8 + revL[i] * .55;
  R[i] += padBus[i] * .8 + revR[i] * .55;
}

// --- Master: fades, soft clip, normalize -------------------------------------
let peak = 0;
for (let i = 0; i < N; i++) {
  const t = i / SR;
  const fade = Math.min(1, t / .6) * Math.min(1, (DURATION - t) / 2.5);
  L[i] = Math.tanh(L[i] * 1.2) * fade;
  R[i] = Math.tanh(R[i] * 1.2) * fade;
  peak = Math.max(peak, Math.abs(L[i]), Math.abs(R[i]));
}
const norm = .89 / peak; // about -1 dBFS

const data = Buffer.alloc(44 + N * 4);
data.write('RIFF', 0); data.writeUInt32LE(36 + N * 4, 4); data.write('WAVE', 8);
data.write('fmt ', 12); data.writeUInt32LE(16, 16); data.writeUInt16LE(1, 20); data.writeUInt16LE(2, 22);
data.writeUInt32LE(SR, 24); data.writeUInt32LE(SR * 4, 28); data.writeUInt16LE(4, 32); data.writeUInt16LE(16, 34);
data.write('data', 36); data.writeUInt32LE(N * 4, 40);
for (let i = 0; i < N; i++) {
  data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, L[i] * norm)) * 32767), 44 + i * 4);
  data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, R[i] * norm)) * 32767), 46 + i * 4);
}
const out = join(dirname(fileURLToPath(import.meta.url)), 'music.wav');
writeFileSync(out, data);
console.log('marketing/music.wav');
