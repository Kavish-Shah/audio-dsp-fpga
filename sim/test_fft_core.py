"""cocotb test for rtl/fft/fft_core.sv: load 512 samples, run, read 512 bins,
and compare every bin with fft_model.fft_fixed() -- bit for bit."""

import sys
from pathlib import Path

import cocotb
import numpy as np
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "python"))
from fft_model import fft_fixed  # noqa: E402

LOG2N = 9
N = 1 << LOG2N


def sval(sig) -> int:
    bits = str(sig.value)
    v = int(bits, 2)
    return v - (1 << len(bits)) if bits[0] == "1" else v


async def setup(dut):
    cocotb.start_soon(Clock(dut.clk, 40, "ns").start(start_high=False))
    dut.rst.value = 1
    dut.load_en.value = 0
    dut.load_addr.value = 0
    dut.load_data.value = 0
    dut.start.value = 0
    dut.rd_addr.value = 0
    for _ in range(3):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst.value = 0


async def run_frame(dut, samples):
    """Load, start, wait for done; return (re, im, cycles)."""
    for i, v in enumerate(samples):
        dut.load_en.value = 1
        dut.load_addr.value = i
        dut.load_data.value = int(v)
        await FallingEdge(dut.clk)
    dut.load_en.value = 0

    dut.start.value = 1
    await FallingEdge(dut.clk)
    dut.start.value = 0

    cycles = 1
    while True:
        await RisingEdge(dut.clk)
        await ReadOnly()
        if int(str(dut.done.value), 2):
            break
        cycles += 1
        assert cycles < 20000, "done never pulsed (stuck state machine?)"
    await FallingEdge(dut.clk)
    assert int(str(dut.busy.value), 2) == 0, "busy still high after done"

    re, im = [], []
    for k in range(N):
        dut.rd_addr.value = k
        await RisingEdge(dut.clk)
        await ReadOnly()
        re.append(sval(dut.rd_re))
        im.append(sval(dut.rd_im))
        await FallingEdge(dut.clk)
    return re, im, cycles


def check(name, samples, re, im):
    want_re, want_im = fft_fixed(list(samples), LOG2N)
    for k in range(N):
        assert (re[k], im[k]) == (want_re[k], want_im[k]), (
            f"{name}: bin {k}: got ({re[k]}, {im[k]}), expected ({want_re[k]}, {want_im[k]})")


@cocotb.test()
async def frames_match_golden_model(dut):
    """Impulse, single tone, two tones, full-scale square, random noise -- back to back."""
    await setup(dut)
    t = np.arange(N)
    rng = np.random.default_rng(5)
    frames = {
        "impulse": [20000] + [0] * (N - 1),
        "tone (bin 12)": np.round(30000 * np.sin(2 * np.pi * 12 * t / N)).astype(int),
        "two tones": np.round(15000 * np.sin(2 * np.pi * 12 * t / N)
                              + 9000 * np.cos(2 * np.pi * 61 * t / N)).astype(int),
        "full-scale square": np.where((t // 8) % 2 == 0, 32767, -32768),
        "random": rng.integers(-32768, 32768, N),
    }
    for name, samples in frames.items():
        re, im, cycles = await run_frame(dut, samples)
        check(name, samples, re, im)
        dut._log.info(f"{name}: all {N} bins match; FFT took {cycles} clocks")
