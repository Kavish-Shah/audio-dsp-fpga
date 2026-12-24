"""Bit-exact model of the whole Phase 3 signal chain, sample in -> bar heights out.

    DDS test tone -> 512-sample frame -> Hann window -> FFT -> |X|^2 -> log2 -> bar height

Each function mirrors one hardware block, using exactly the same integer math,
so the RTL can be checked against it bit for bit.
"""

from fft_model import fft_fixed, hann_window

LOG2N = 9
N = 1 << LOG2N

# ---------------- DDS test tone (rtl/spectrum/dds.sv) ----------------
SINE_BITS = 10                      # sine ROM has 2**10 = 1024 entries
SINE_AMP = 20000                    # tone amplitude (16-bit signed samples)
PHASE_BITS = 32


def sine_table():
    import numpy as np
    i = np.arange(1 << SINE_BITS)
    return [int(v) for v in np.round(SINE_AMP * np.sin(2 * np.pi * i / (1 << SINE_BITS)))]


def phase_inc(bin_no: int) -> int:
    """Phase step for a tone exactly at FFT bin `bin_no`: bin * 2**32 / N."""
    return bin_no << (PHASE_BITS - LOG2N)


def dds_samples(bin_no: int, count: int, start: int = 0):
    """Samples start..start+count-1 of the tone, starting from phase 0 at sample 0."""
    table = sine_table()
    inc = phase_inc(bin_no)
    mask = (1 << PHASE_BITS) - 1
    return [table[((k * inc) & mask) >> (PHASE_BITS - SINE_BITS)] for k in range(start, start + count)]


# ---------------- Window (rtl/spectrum/window_loader.sv) ----------------
def apply_window(samples):
    """16-bit samples x 16-bit unsigned Hann coefficients, >> 16 (floor)."""
    w = hann_window(N)
    return [(s * c) >> 16 for s, c in zip(samples, w)]


# ---------------- Bar height (rtl/spectrum/readout.sv) ----------------
NUM_BARS = 64          # bars show bins 1..64 (82 Hz .. 5.3 kHz)
FIRST_BIN = 1
LOG_FLOOR = 32         # log2 value (in 1/8ths) treated as "silence": |X|^2 = 16
MAX_HEIGHT = 479


def log2_q3(p: int) -> int:
    """log2(p) with 3 fraction bits: 8 * (position of the leading 1) + next 3 bits."""
    if p <= 0:
        return 0
    msb = p.bit_length() - 1
    frac = ((p << 3) >> msb) & 7
    return 8 * msb + frac


def bar_height(re: int, im: int) -> int:
    """Power -> log scale -> pixels: (log2_q3(re^2+im^2) - LOG_FLOOR) * 2.5, clamped."""
    v = log2_q3(re * re + im * im) - LOG_FLOOR
    if v <= 0:
        return 0
    return min(MAX_HEIGHT, 2 * v + (v >> 1))


def frame_heights(samples):
    """One 512-sample frame in -> the 64 bar heights out."""
    re, im = fft_fixed(apply_window(samples), LOG2N)
    return [bar_height(re[k], im[k]) for k in range(FIRST_BIN, FIRST_BIN + NUM_BARS)]


if __name__ == "__main__":
    for b in (5, 12, 40):
        h = frame_heights(dds_samples(b, N))
        peak = max(range(NUM_BARS), key=lambda i: h[i]) + FIRST_BIN
        print(f"tone at bin {b:2d}: peak bar = bin {peak}, height {max(h)} px, "
              f"neighbors {h[b - 3:b + 2]}")
