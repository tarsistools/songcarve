#!/usr/bin/env python3
"""Synthetic test-song generator for Songcarve's chord engine.

Usage: gen_test_audio.py OUT.wav "C G Am F" [--bpm 100] [--beats-per-chord 4] [--seed 1]
Writes a 44.1 kHz 16-bit stereo WAV with bass, chord pad, kick, snare and hats.
"""
import math
import random
import struct
import sys
import wave

SR = 44100
NOTE_PC = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6,
           "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}
QUALITY = {"": [0, 4, 7], "m": [0, 3, 7], "7": [0, 4, 7, 10], "m7": [0, 3, 7, 10],
           "maj7": [0, 4, 7, 11], "sus4": [0, 5, 7], "sus2": [0, 2, 7], "dim": [0, 3, 6]}


def parse_chord(name):
    if name in ("N.C.", "N", "NC", "-"):
        return None
    for l in (2, 1):
        root = name[:l]
        if root in NOTE_PC:
            qual = name[l:]
            if qual in QUALITY:
                return NOTE_PC[root], QUALITY[qual]
    raise ValueError("bad chord " + name)


def midi_hz(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


class Buf:
    def __init__(self, n):
        self.n = n
        self.L = [0.0] * n
        self.R = [0.0] * n

    def add(self, start, samples, gain=1.0, pan=0.0):
        gl = gain * math.cos((pan + 1) * math.pi / 4)
        gr = gain * math.sin((pan + 1) * math.pi / 4)
        for i, s in enumerate(samples):
            k = start + i
            if 0 <= k < self.n:
                self.L[k] += s * gl
                self.R[k] += s * gr


def tone(freq, dur, harmonics=8, rolloff=1.0, attack=0.01, decay=None, vibrato=0.0):
    n = int(dur * SR)
    out = [0.0] * n
    w = 2 * math.pi * freq / SR
    for k in range(1, harmonics + 1):
        fk = freq * k
        if fk > SR * 0.45:
            break
        amp = 1.0 / (k ** rolloff)
        phase = random.random() * 6.28
        wk = w * k
        for i in range(n):
            t = i / SR
            env = min(1.0, t / attack) if attack > 0 else 1.0
            if decay:
                env *= math.exp(-t / decay)
            else:
                # gentle release at the end
                rel = min(1.0, (dur - t) / 0.05)
                env *= max(0.0, rel)
            out[i] += amp * env * math.sin(wk * i + phase)
    # normalize roughly
    peak = max(1e-9, max(abs(x) for x in out))
    return [x / peak for x in out]


def bass_tone(freq, dur):
    return tone(freq, dur, harmonics=5, rolloff=1.4, attack=0.005, decay=min(dur * 1.2, 1.2))


def kick():
    n = int(0.22 * SR)
    out = []
    for i in range(n):
        t = i / SR
        f = 48 + 90 * math.exp(-t / 0.035)
        env = math.exp(-t / 0.075)
        out.append(math.sin(2 * math.pi * f * t) * env)
    return out


def snare(rng):
    n = int(0.16 * SR)
    out = []
    lp = 0.0
    for i in range(n):
        t = i / SR
        noise = rng.uniform(-1, 1)
        lp += 0.35 * (noise - lp)
        hp = noise - lp
        body = math.sin(2 * math.pi * 185 * t) * math.exp(-t / 0.04)
        out.append((hp * 0.8 + body * 0.5) * math.exp(-t / 0.055))
    return out


def hat(rng):
    n = int(0.045 * SR)
    out = []
    prev = 0.0
    for i in range(n):
        t = i / SR
        noise = rng.uniform(-1, 1)
        hp = noise - prev
        prev = noise
        out.append(hp * math.exp(-t / 0.012))
    return out


def render(chords, bpm, beats_per_chord, tail=1.2, seed=1, drums=True, pad_gain=0.22, bass_gain=0.36,
           double_time_hats=True):
    rng = random.Random(seed)
    random.seed(seed)
    beat = 60.0 / bpm
    total_beats = len(chords) * beats_per_chord
    n = int((total_beats * beat + tail) * SR)
    buf = Buf(n)
    k, s, h = kick(), snare(rng), hat(rng)

    for ci, cname in enumerate(chords):
        parsed = parse_chord(cname)
        start_beat = ci * beats_per_chord
        if parsed is None:
            continue
        pc, intervals = parsed
        # bass: root around octave 2 (C2=36 .. B2=47)
        root_midi = 36 + pc
        dur = beats_per_chord * beat
        b = bass_tone(midi_hz(root_midi), dur)
        buf.add(int(start_beat * beat * SR), b, gain=bass_gain, pan=0.0)
        # chord pad: voicing around C3..C5
        for j, iv in enumerate(intervals):
            m = 48 + pc + iv
            while m > 66:
                m -= 12
            f = midi_hz(m)
            p = tone(f, dur, harmonics=7, rolloff=1.1, attack=0.012, decay=None)
            pan = (-0.35 + 0.7 * (j / max(1, len(intervals) - 1))) if len(intervals) > 1 else 0.0
            buf.add(int(start_beat * beat * SR), p, gain=pad_gain, pan=pan)
            # soft re-attack every beat
            for extra in range(1, beats_per_chord):
                tt = (start_beat + extra) * beat
                if tt < start_beat * beat + dur - 0.05:
                    p2 = tone(f, min(beat * 0.9, dur - extra * beat), harmonics=6, rolloff=1.2, attack=0.015,
                              decay=0.8)
                    buf.add(int(tt * SR), p2, gain=pad_gain * 0.45, pan=pan)
        # drums
        if drums:
            for bindex in range(beats_per_chord):
                gb = start_beat + bindex
                t = gb * beat
                if gb % 4 in (0, 2):
                    buf.add(int(t * SR), k, gain=0.5, pan=0.0)
                if gb % 4 in (1, 3):
                    buf.add(int(t * SR), s, gain=0.32, pan=0.05)
                buf.add(int(t * SR), h, gain=0.14, pan=-0.1)
                if double_time_hats:
                    buf.add(int((t + beat * 0.5) * SR), h, gain=0.1, pan=0.1)
    return buf


def write_wav(path, buf):
    peak = 1e-9
    for i in range(buf.n):
        peak = max(peak, abs(buf.L[i]), abs(buf.R[i]))
    scale = 0.9 / peak
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        frames = bytearray()
        for i in range(buf.n):
            l = max(-1.0, min(1.0, buf.L[i] * scale))
            r = max(-1.0, min(1.0, buf.R[i] * scale))
            frames += struct.pack("<hh", int(l * 32767), int(r * 32767))
        w.writeframes(bytes(frames))


def main():
    args = sys.argv[1:]
    if len(args) < 2:
        print(__doc__)
        return
    out = args[0]
    chords = args[1].split()
    bpm = 100.0
    bpc = 4
    seed = 1
    drums = True
    i = 2
    while i < len(args):
        if args[i] == "--bpm":
            bpm = float(args[i + 1]); i += 2
        elif args[i] == "--beats-per-chord":
            bpc = int(args[i + 1]); i += 2
        elif args[i] == "--seed":
            seed = int(args[i + 1]); i += 2
        elif args[i] == "--no-drums":
            drums = False; i += 1
        else:
            i += 1
    buf = render(chords, bpm, bpc, seed=seed, drums=drums)
    write_wav(out, buf)
    print(f"wrote {out}: {len(chords)} chords, {bpm} bpm, {bpc} beats/chord, {buf.n / SR:.2f}s")


if __name__ == "__main__":
    main()
