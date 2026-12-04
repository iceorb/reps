"""Locate audible attacks in independently identified recording windows. Requires ffmpeg and numpy."""
import argparse
import math
import subprocess

import numpy as np


def window(text):
    try:
        beat, bounds = text.split("=")
        beat = float(beat)
        start, end = map(float, bounds.split(".."))
        if all(map(math.isfinite, (beat, start, end))) and beat >= 0 and 0 <= start < end:
            return beat, start, end
    except ValueError:
        pass
    raise argparse.ArgumentTypeError("expected BEAT=START..END in seconds")


def locate(signal, rate, start, end):
    size, hop = 512, 48
    # Include adjacent frames so the transient at either edge has a spectral baseline.
    left = max(0, int(start * rate) - size)
    right = min(len(signal), int(end * rate) + size)
    if right - left < size + hop or end > len(signal) / rate:
        raise ValueError("recording does not cover the window")
    frames = np.lib.stride_tricks.sliding_window_view(signal[left:right], size)[::hop]
    spectrum = np.log1p(2 * np.abs(np.fft.rfft(frames * np.hanning(size))))
    flux = np.maximum(0, np.diff(spectrum, axis=0)).sum(axis=1)
    times = (left + np.arange(len(flux)) * hop + size / 2) / rate
    peaks = np.flatnonzero((times >= start) & (times <= end) &
                           (flux >= np.roll(flux, 1)) & (flux > np.roll(flux, -1)))
    if not len(peaks):
        raise ValueError("no distinct attack")
    best = peaks[np.argmax(flux[peaks])]
    if flux[best] <= max(0.08, 2 * np.median(flux)):
        raise ValueError("no distinct attack above the local background")
    for other in peaks:
        if abs(times[other] - times[best]) > 0.045 and flux[other] >= 0.8 * flux[best]:
            raise ValueError("competing attacks; identify a narrower musical landmark")
    return times[best]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("audio", help="matching audio file or video with an audio track")
    parser.add_argument("--window", action="append", required=True, type=window)
    args = parser.parse_args()
    rate = 22050
    decoded = subprocess.run(["ffmpeg", "-v", "error", "-i", args.audio, "-map", "0:a:0",
                              "-ac", "1", "-ar", str(rate), "-f", "f32le", "-"],
                             stdout=subprocess.PIPE, check=True)
    signal = np.frombuffer(decoded.stdout, dtype="<f4")
    marks = []
    for beat, start, end in args.window:
        try:
            seconds = locate(signal, rate, start, end)
        except ValueError as error:
            parser.exit(1, f"Beat {beat:g} ({start:g}–{end:g}s): {error}\n")
        marks.append(f"--mark {beat:g}={seconds:.4f}")
    print(" ".join(marks))


if __name__ == "__main__":
    main()
