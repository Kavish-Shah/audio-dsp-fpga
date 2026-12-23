"""See what the FFT does, using the bit-exact model.

Makes a 512-sample frame of "audio" (two tones mixed together), runs it through
the fixed-point FFT, and plots the input and the spectrum. Saves fft_explore.png.

Run:  python explore_fft.py
"""

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from fft_model import fft_fixed, hann_window

FS = 27_000_000 / 640   # sample rate: 42,187.5 Hz
LOG2N = 9
N = 1 << LOG2N          # 512 samples per frame
BIN_HZ = FS / N         # 82.4 Hz per bin

t = np.arange(N) / FS
# A loud 1 kHz tone plus a quieter 5 kHz tone, as 16-bit samples
x = 20000 * np.sin(2 * np.pi * 1000 * t) + 6000 * np.sin(2 * np.pi * 5000 * t)
x = np.round(x).astype(int)

# Without a window
re, im = fft_fixed(list(x), LOG2N)
mag_raw = np.hypot(re, im)[: N // 2]

# With a Hann window (what the hardware will do)
w = hann_window(N)
xw = [(int(v) * wi) >> 16 for v, wi in zip(x, w)]
re, im = fft_fixed(xw, LOG2N)
mag_win = np.hypot(re, im)[: N // 2]

freqs = np.arange(N // 2) * BIN_HZ

fig, ax = plt.subplots(3, 1, figsize=(10, 9))
ax[0].plot(t * 1000, x, lw=0.8)
ax[0].set(title="Input: 1 kHz + 5 kHz mixed (what the mic would give)",
          xlabel="time (ms)", ylabel="sample value")

ax[1].bar(freqs / 1000, mag_raw, width=BIN_HZ / 1000)
ax[1].set(title="FFT output, no window: two peaks, but with skirts (leakage)",
          xlabel="frequency (kHz)", ylabel="magnitude", xlim=(0, 8))

ax[2].bar(freqs / 1000, mag_win, width=BIN_HZ / 1000, color="tab:green")
ax[2].set(title="FFT output, Hann window: same peaks, much cleaner",
          xlabel="frequency (kHz)", ylabel="magnitude", xlim=(0, 8))

for a in ax[1:]:
    a.set_yscale("log")
    a.set_ylim(1, 20000)

fig.tight_layout()
fig.savefig("fft_explore.png", dpi=120)

print(f"bin width: {BIN_HZ:.1f} Hz")
print(f"1 kHz should land in bin {1000 / BIN_HZ:.1f}, 5 kHz in bin {5000 / BIN_HZ:.1f}")
peaks = [k for k in range(1, N // 2 - 1)
         if mag_win[k] > 1000 and mag_win[k] >= mag_win[k - 1] and mag_win[k] >= mag_win[k + 1]]
print(f"peaks found in bins: {peaks}")
print("saved fft_explore.png")
