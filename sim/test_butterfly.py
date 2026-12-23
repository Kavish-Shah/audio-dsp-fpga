"""cocotb test for rtl/fft/butterfly.sv: must match fft_model.butterfly() exactly."""

import random
import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "python"))
from fft_model import butterfly as golden  # noqa: E402
from fft_model import twiddle_table  # noqa: E402


def sval(sig) -> int:
    """Read a signal as a signed integer."""
    bits = str(sig.value)
    v = int(bits, 2)
    return v - (1 << len(bits)) if bits[0] == "1" else v


@cocotb.test()
async def matches_golden_model(dut):
    cocotb.start_soon(Clock(dut.clk, 40, "ns").start(start_high=False))
    random.seed(3)

    wr_tab, wi_tab = twiddle_table(512)
    lo, hi = -32768, 32767
    edge = [lo, -1, 0, 1, hi]

    cases = []
    # Edge cases: extreme inputs against extreme and real twiddles
    for v in edge:
        for w in ((32767, 0), (0, -32767), (-32767, 0), (23170, -23170), (0, 0)):
            cases.append((v, v, v, -v if v != lo else hi, *w))
    # Random cases with real twiddles from the table
    for _ in range(3000):
        k = random.randrange(256)
        cases.append((random.randint(lo, hi), random.randint(lo, hi),
                      random.randint(lo, hi), random.randint(lo, hi),
                      wr_tab[k], wi_tab[k]))

    for i, (ar, ai, br, bi, wr, wi) in enumerate(cases):
        await FallingEdge(dut.clk)
        dut.ar.value, dut.ai.value, dut.br.value, dut.bi.value = ar, ai, br, bi
        dut.wr.value, dut.wi.value = wr, wi
        await RisingEdge(dut.clk)
        await ReadOnly()
        got = (sval(dut.xr), sval(dut.xi), sval(dut.yr), sval(dut.yi))
        want = golden(ar, ai, br, bi, wr, wi)
        assert got == want, (
            f"case {i}: A=({ar},{ai}) B=({br},{bi}) W=({wr},{wi})\n"
            f"  got  A'=({got[0]},{got[1]}) B'=({got[2]},{got[3]})\n"
            f"  want A'=({want[0]},{want[1]}) B'=({want[2]},{want[3]})")
