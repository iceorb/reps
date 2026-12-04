"""Compare one section's fixed-tempo tab timeline with independently observed recording attacks."""
import argparse
import math


def finite_number(text):
    value = float(text)
    if not math.isfinite(value):
        raise ValueError("expected a finite number")
    return value


def landmark(text):
    try:
        beat, seconds = map(finite_number, text.split("="))
        if min(beat, seconds) < 0:
            raise ValueError
        return beat, seconds
    except ValueError:
        raise argparse.ArgumentTypeError("use BEAT_OFFSET=RECORDING_SECONDS, both nonnegative")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bpm", required=True, type=finite_number)
    parser.add_argument("--start", required=True, type=finite_number,
                        help="predicted recording time of the start of this tab section, in seconds")
    parser.add_argument("--tolerance-ms", required=True, type=finite_number,
                        help="largest acceptable absolute error at any measured attack")
    parser.add_argument("--mark", action="append", required=True, type=landmark,
                        help="zero-based tab beat offset and measured recording time, e.g. 8=14.015")
    args = parser.parse_args()
    if not 20 <= args.bpm <= 350 or args.start < 0 or args.tolerance_ms <= 0:
        parser.error("use a playback BPM from 20 to 350, a nonnegative start, and a positive tolerance")
    if len(args.mark) < 3:
        parser.error("supply attacks from the beginning, middle and end of the passage")
    for previous, current in zip(args.mark, args.mark[1:]):
        if current[0] <= previous[0] or current[1] <= previous[1]:
            parser.error("tab beats and recording times must each increase across attacks")

    largest_error = 0
    for beat, observed in args.mark:
        predicted = args.start + beat * 60 / args.bpm
        error_ms = (observed - predicted) * 1000
        largest_error = max(largest_error, abs(error_ms))
        print(f"Beat {beat:g}  tab {predicted:.4f}s  recording {observed:.4f}s  difference {error_ms:+.1f} ms")
    passed = largest_error <= args.tolerance_ms + 1e-8
    print(f"{'PASS' if passed else 'FAIL'}  largest measured difference {largest_error:.1f} ms"
          f"  tolerance {args.tolerance_ms:g} ms")
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
