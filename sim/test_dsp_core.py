"""cocotb test for rtl/spectrum/dsp_core.sv: test tone in, 64 bar heights out per
frame, every height bit-exact against python/spectrum_model.py.

The Makefile sets SAMPLE_DIV = 20 (instead of 640) so a frame arrives every 10,240
clocks instead of 327,680 -- same logic, 32x faster to simulate. That still leaves
time for the ~7,500-clock load + FFT + readout, so overrun must stay 0.
"""

import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "python"))
from spectrum_model import FIRST_BIN, N, NUM_BARS, dds_samples, frame_heights  # noqa: E402


def u(sig) -> int:
    return int(str(sig.value), 2)


async def reset_with_bin(dut, bin_no):
    dut.rst.value = 1
    dut.bin_no.value = bin_no
    dut.ext_valid.value = 0
    dut.ext_sample.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst.value = 0


async def collect_frames(dut, count):
    """Return a list of `count` frames, each a list of 64 heights, checking bar_first."""
    frames, current = [], []
    while len(frames) < count:
        await RisingEdge(dut.clk)
        await ReadOnly()
        if u(dut.bar_valid):
            first = u(dut.bar_first)
            assert first == (1 if not current else 0), \
                f"bar_first={first} on bar {len(current)} of frame {len(frames)}"
            current.append(u(dut.bar_height))
            if len(current) == NUM_BARS:
                frames.append(current)
                current = []
        assert u(dut.overrun) == 0, "overrun: a frame arrived before the last one finished"
    return frames


def check(bin_no, frame_index, got):
    want = frame_heights(dds_samples(bin_no, N, start=frame_index * N))
    for i, (g, w) in enumerate(zip(got, want)):
        assert g == w, (f"tone bin {bin_no}, frame {frame_index}, bar {i} (bin {i + FIRST_BIN}): "
                        f"got height {g}, expected {w}")
    peak = max(range(NUM_BARS), key=lambda i: got[i]) + FIRST_BIN
    assert peak == bin_no, f"peak at bin {peak}, expected {bin_no}"


@cocotb.test()
async def tone_bin_12_three_frames(dut):
    cocotb.start_soon(Clock(dut.clk, 37, "ns").start(start_high=False))
    await reset_with_bin(dut, 12)
    frames = await collect_frames(dut, 3)
    for f, heights in enumerate(frames):
        check(12, f, heights)
    dut._log.info(f"bin 12: 3 frames x 64 bars match the model; peak height {max(frames[0])}")


@cocotb.test()
async def tone_bin_40(dut):
    cocotb.start_soon(Clock(dut.clk, 37, "ns").start(start_high=False))
    await reset_with_bin(dut, 40)
    frames = await collect_frames(dut, 1)
    check(40, 0, frames[0])
    dut._log.info("bin 40: 64 bars match the model")


@cocotb.test()
async def streamed_audio_is_used(dut):
    """Feed 'streamed' samples (two off-bin tones + noise) through ext_*; check the
    core switches to them and every bar matches the model."""
    import numpy as np

    cocotb.start_soon(Clock(dut.clk, 37, "ns").start(start_high=False))
    await reset_with_bin(dut, 12)

    rng = np.random.default_rng(9)
    t = np.arange(2 * N)
    x = 5000 * np.sin(2 * np.pi * 7.3 * t / N) + 2500 * np.sin(2 * np.pi * 30.6 * t / N) + rng.normal(0, 300, 2 * N)
    samples = [int(v) * 4 for v in np.clip(np.round(x), -8192, 8191)]   # 14-bit values, as received

    async def feeder():
        for v in samples:
            await FallingEdge(dut.clk)
            dut.ext_sample.value = v
            dut.ext_valid.value = 1
            await FallingEdge(dut.clk)
            dut.ext_valid.value = 0
            for _ in range(18):              # one sample every 20 clocks, like SAMPLE_DIV
                await FallingEdge(dut.clk)

    cocotb.start_soon(feeder())
    frames = await collect_frames(dut, 2)
    assert u(dut.using_ext) == 1, "core did not switch to streamed audio"
    for f, got in enumerate(frames):
        want = frame_heights(samples[f * N:(f + 1) * N])
        for i, (g, w) in enumerate(zip(got, want)):
            assert g == w, f"streamed frame {f}, bar {i}: got {g}, expected {w}"
    dut._log.info("streamed audio: 2 frames x 64 bars match the model")
