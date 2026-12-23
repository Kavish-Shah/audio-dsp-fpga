"""Bit-exact golden model of the hardware FFT.

This file defines what "correct" means for the RTL. The hardware must produce
exactly these integers, not just something close. So every choice here (bit
widths, rounding, scaling, the order of operations inside a butterfly) is a
design decision the Verilog copies.

Design choices
--------------
- Radix-2, decimation in time (DIT), in place. Input is loaded in bit-reversed
  order; output comes out in natural order (bin 0, 1, 2, ...).
- N = 2**LOG2N points. Hardware default: 512 (LOG2N = 9).
- Samples: 16-bit signed in, held as 18-bit signed inside (2 guard bits).
- Twiddles: W_k = exp(-2*pi*i*k/N), stored as 16-bit signed "Q1.15"
  (value * 32767, rounded). 32767 rather than 32768 so +1.0 still fits.
- Butterfly, exactly as the hardware does it:
      t  = B * W                  (complex multiply; each product >> 15, floor)
      A' = (A + t) >> 1           (floor)
      B' = (A - t) >> 1           (floor)
  The ">> 1" every stage means the output is X / N, so values can never grow
  and overflow is impossible. Python's >> on negative ints floors, same as an
  arithmetic shift (>>>) in SystemVerilog.
"""

import numpy as np

DATA_W = 18   # internal sample width (bits, signed)
TW_W = 16     # twiddle width (bits, signed, Q1.15)
TW_SCALE = (1 << (TW_W - 1)) - 1   # 32767
TW_SHIFT = TW_W - 1                # 15


def bit_reverse(i: int, bits: int) -> int:
    """Reverse the lowest `bits` bits of i (e.g. 3 bits: 0b001 -> 0b100)."""
    r = 0
    for _ in range(bits):
        r = (r << 1) | (i & 1)
        i >>= 1
    return r


def twiddle_table(n: int):
    """The N/2 twiddles the FFT needs: W_k = exp(-2*pi*i*k/N) for k = 0..N/2-1.
    Returned as two lists of ints (real, imag), Q1.15."""
    k = np.arange(n // 2)
    wr = np.round(np.cos(2 * np.pi * k / n) * TW_SCALE).astype(int)
    wi = np.round(-np.sin(2 * np.pi * k / n) * TW_SCALE).astype(int)
    return [int(v) for v in wr], [int(v) for v in wi]


def butterfly(ar, ai, br, bi, wr, wi):
    """One radix-2 butterfly, bit-exact to the hardware. All arguments are ints."""
    tr = (br * wr - bi * wi) >> TW_SHIFT
    ti = (br * wi + bi * wr) >> TW_SHIFT
    return ((ar + tr) >> 1, (ai + ti) >> 1,   # A'
            (ar - tr) >> 1, (ai - ti) >> 1)   # B'


def agu_sequence(log2n: int):
    """Every butterfly the FFT performs, in hardware order: a list of (a, b, k)
    where a and b are the two memory addresses and k is the twiddle index.

    For stage s with butterfly counter bf = 0 .. N/2-1:
        a = bf with a 0 bit inserted at bit position s
        b = a with bit s set           (b = a + 2**s)
        k = (bf mod 2**s) << (log2n - 1 - s)
    This visits butterflies in exactly the same order as fft_fixed's loops.
    """
    seq = []
    for s in range(log2n):
        low = (1 << s) - 1
        for bf in range(1 << (log2n - 1)):
            a = ((bf >> s) << (s + 1)) | (bf & low)
            b = a | (1 << s)
            k = (bf & low) << (log2n - 1 - s)
            seq.append((a, b, k))
    return seq


def fft_fixed(x_real, log2n: int):
    """Fixed-point FFT of real integer samples. Returns (re, im) lists of ints,
    bins 0..N-1, scaled by 1/N.

    The loops visit butterflies in the same order the hardware's address
    generator will: stage by stage, group by group, butterfly by butterfly.
    """
    n = 1 << log2n
    assert len(x_real) == n
    lim = 1 << 15
    assert all(-lim <= v < lim for v in x_real), "inputs must be 16-bit signed"

    # Load in bit-reversed order (this is how the hardware writes its input RAM)
    re = [0] * n
    im = [0] * n
    for i, v in enumerate(x_real):
        re[bit_reverse(i, log2n)] = int(v)

    wr_tab, wi_tab = twiddle_table(n)

    for s in range(log2n):            # stage 0 .. log2n-1
        half = 1 << s                 # distance between the two butterfly inputs
        step = n >> (s + 1)           # twiddle index step for this stage
        for group in range(0, n, 2 * half):
            for j in range(half):
                a = group + j
                b = a + half
                k = j * step          # twiddle index
                re[a], im[a], re[b], im[b] = butterfly(
                    re[a], im[a], re[b], im[b], wr_tab[k], wi_tab[k])

    lim18 = 1 << (DATA_W - 1)
    assert all(-lim18 <= v < lim18 for v in re + im), "overflowed 18 bits"
    return re, im


def hann_window(n: int, width: int = 16):
    """Hann window coefficients as unsigned ints scaled to 2**width - 1."""
    w = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(n) / n)
    return [int(v) for v in np.round(w * ((1 << width) - 1))]


def write_hex(path: str, values, width: int):
    """Write one hex value per line (two's complement), for $readmemh in the RTL."""
    digits = (width + 3) // 4
    mask = (1 << width) - 1
    with open(path, "w") as f:
        for v in values:
            f.write(f"{v & mask:0{digits}x}\n")


if __name__ == "__main__":
    # Self-check against NumPy's floating-point FFT.
    rng = np.random.default_rng(0)
    for log2n in (4, 9, 10):
        n = 1 << log2n
        x = rng.integers(-32768, 32768, n)
        re, im = fft_fixed(list(x), log2n)
        got = np.array(re) + 1j * np.array(im)
        ref = np.fft.fft(x) / n
        err = np.max(np.abs(got - ref))
        print(f"N={n:5d}: max error vs numpy = {err:.2f} LSB")
