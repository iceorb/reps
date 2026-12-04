"""Build Reps' fingerstyle nylon bank and manifest from the CC0 WAV releases.

Usage: python3 tools/build-guitar-library.py PATH_TO_SHINYGUITAR PATH_TO_NYLON_WAVS
Requires NumPy and ffmpeg with libmp3lame. Source revisions and links are in
dist/assets/guitar-library-license.txt. No runtime dependencies or downloads.
"""
import argparse
import json
import math
from pathlib import Path
import re
import subprocess

import numpy as np


RATE = 32000
GUARD = int(RATE * 0.06)
STRINGS = [('HighE', 64), ('B', 59), ('G', 55), ('D', 50), ('A', 45), ('LowE', 40)]
BANK = "fingerstyle"
FILENAME = "guitar-fingerstyle.mp3"


def midi(name):
    note, alteration, octave = re.fullmatch(r'([A-Ga-g])([sb]?)(\d)', name).groups()
    chroma = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}
    return (1 + int(octave)) * 12 + chroma[note.upper()] + {'b': -1, 's': 1, '': 0}[alteration]


def regions(shiny, nylon):
    # Each nylon sample is a real finger pluck on a documented string and fret.
    # At each anchor use a neighboring fret, retuned by one semitone, as a second
    # performance. The source supplies one finger take per string and pitch.
    for string, (name, _) in enumerate(STRINGS):
        notes = {midi(p.stem.split('_')[-2]): p for p in nylon.glob(f'*_String{name}_Vel01Finger_*_01.wav')}
        roots = sorted(notes)
        assert len(roots) >= 19, name
        anchors = roots[::4]
        if roots[-1] - anchors[-1] > 1:
            anchors.append(roots[-1])
        for root in anchors:
            alternate = root + 1 if root + 1 in notes else root - 1
            for take, original in enumerate([root, alternate]):
                yield notes[original], string, root, take, 'sustain', root - original
    shiny_dir = shiny / "Samples" / "acoustic"
    for string, (_, root) in enumerate(STRINGS):
        # Shinyguitar's isolated dead-string strikes are numbered bass to treble.
        for take in range(3):
            path = shiny_dir / f'mute_string{6-string}_rr{take+1}_1.wav'
            yield path, string, root, take, 'mute', 0


def center_nylon_pitch(samples, frequency):
    # Individual frets can sit a few cents away from concert pitch. Preserve
    # the pluck's natural pitch movement while tuning its ringing portion.
    estimates = []
    fft_size = 65536
    center = frequency * fft_size / RATE
    lo, hi = math.floor(center * .96), math.ceil(center * 1.04)
    for position in (.14, .31):
        start = round(position * RATE)
        segment = samples[start:start + 8000]
        spectrum = np.abs(np.fft.rfft(segment * np.hanning(len(segment)), fft_size))
        peak = lo + np.argmax(spectrum[lo:hi + 1])
        if not lo < peak < hi:
            return samples
        left, middle, right = np.log(np.maximum(spectrum[peak-1:peak+2], 1e-12))
        estimates.append(peak + .5 * (left-right) / (left-2*middle+right))
    if abs(1200 * math.log2(estimates[0]/estimates[1])) > 12:
        return samples
    measured = float(np.mean(estimates))
    if abs(1200 * math.log2(measured/center)) < 4:
        return samples
    raw = subprocess.check_output(
        ['ffmpeg', '-nostdin', '-v', 'error', '-f', 'f32le', '-ar',
         str(round(RATE*center/measured)), '-ac', '1', '-i', '-', '-ar', str(RATE),
         '-f', 'f32le', '-'], input=samples.astype('<f4', copy=False).tobytes())
    return np.frombuffer(raw, dtype='<f4').copy()


def prepare(path, semitones, root, muted):
    filters = ['highpass=f=25']
    frequency = 440 * 2 ** ((root - 69) / 12)
    if not muted:
        # High-fret classical plucks are quiet enough for microphone rumble to
        # mask their note. Remove the sub-fundamental range on that string/fret.
        filters = [f'highpass=f={frequency*.43}:p=2'] * 2
    if semitones:
        filters.insert(0, 'asetrate=' + str(round(48000 * 2 ** (semitones / 12))))
    raw = subprocess.check_output(['ffmpeg', '-nostdin', '-v', 'error', '-i', str(path),
                                   '-af', ','.join(filters), '-ac', '1', '-ar', str(RATE),
                                   '-f', 'f32le', '-'])
    samples = np.frombuffer(raw, dtype='<f4').copy()
    # Align the first audible attack, retaining 2.5 ms of pick/finger movement.
    width = 64
    envelope = np.sqrt(np.mean(samples[:len(samples)//width*width].reshape(-1, width)**2, axis=1))
    threshold = max(float(np.max(envelope[:250])) * .022, .00035)
    audible = np.flatnonzero(envelope[:250] >= threshold)
    if not len(audible):
        raise ValueError(f'No clear attack in {path}')
    start = max(0, int(audible[0]) * width - 80)
    samples = samples[start:]
    if not muted:
        samples = center_nylon_pitch(samples, frequency)
    # Bounded natural tails keep decoded memory small, especially for long nylon notes.
    limit = .46 if muted else max(2.8, 4.5 - .035 * (root - 40))
    samples = samples[:int(limit * RATE)]
    block = 320
    rms = np.sqrt(np.mean(samples[:len(samples)//block*block].reshape(-1, block)**2, axis=1))
    last = np.flatnonzero(rms > max(rms.max() * .006, .00015))
    if len(last):
        samples = samples[:min(len(samples), (int(last[-1])+9)*block)]
    tail = min(round(RATE*(.052 if muted else .32)), len(samples)//3)
    if tail:
        samples[-tail:] *= np.cos(np.linspace(0, np.pi/2, tail))**2
    samples[:12] *= np.linspace(0, 1, 12)
    # Match early loudness gently and leave headroom for strong attacks and chords.
    attack_rms = float(np.sqrt(np.mean(samples[:int(RATE*.12)]**2)))
    target = .058 if muted else .17
    gain = target / max(attack_rms, .002)
    samples *= min(gain, .88 / max(float(np.max(np.abs(samples))), .001))
    return samples


def encode(output, entries):
    path = output / FILENAME
    command = ['ffmpeg','-nostdin','-y','-v','error','-f','f32le','-ar',str(RATE),'-ac','1','-i','-',
               '-codec:a','libmp3lame','-q:a','2','-map_metadata','-1','-write_xing','1',str(path)]
    process = subprocess.Popen(command, stdin=subprocess.PIPE)
    rows, offset = [], GUARD
    silence = bytes(GUARD * 4)
    try:
        process.stdin.write(silence)
        for path_in, string, root, take, art, semitones in entries:
            x = prepare(path_in, semitones, root, art == 'mute')
            process.stdin.write(x.astype('<f4', copy=False).tobytes())
            process.stdin.write(silence)
            rows.append(dict(bank=BANK, string=string, root=root, velocity=.72, take=take,
                             start=offset/RATE, duration=len(x)/RATE, articulation=art))
            offset += len(x)+GUARD
    finally:
        process.stdin.close()
        if process.wait():
            raise RuntimeError('Could not encode fingerstyle recordings')
    # libmp3lame records encoder delay/padding in the Xing header. Gapless decoders
    # should recover the exact PCM frame count, preserving every recorded onset.
    decoded = subprocess.check_output(['ffmpeg','-v','error','-i',str(path),'-f','f32le','-'])
    assert len(decoded)//4 == offset, (path, len(decoded)//4, offset)
    audio = np.frombuffer(decoded, dtype='<f4')
    for row in rows:
        first = round(row['start'] * RATE)
        last = first + round(row['duration'] * RATE)
        assert .015 < np.max(np.abs(audio[first:last])) < 1, row
        assert np.max(np.abs(audio[first-GUARD//2:first-GUARD//4])) < .002, row
    print(f'{BANK}: {len(rows)} regions, {offset/RATE:.1f}s, {len(decoded)/1e6:.1f} MB decoded, {path.stat().st_size/1e6:.1f} MB encoded')
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('shiny', type=Path)
    parser.add_argument('nylon', type=Path)
    parser.add_argument('--output', type=Path, default=Path(__file__).resolve().parents[1]/'dist'/'assets')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    samples = encode(args.output, regions(args.shiny, args.nylon))
    # One row per line keeps locations inspectable without inflating the bundle.
    names = {BANK: FILENAME}
    content = '{\n  "version": 1,\n  "banks": ' + json.dumps(names) + ',\n  "samples": [\n'
    content += ',\n'.join('    '+json.dumps(row) for row in samples) + '\n  ]\n}\n'
    (args.output/'guitar-library.json').write_text(content)


if __name__ == '__main__':
    main()
