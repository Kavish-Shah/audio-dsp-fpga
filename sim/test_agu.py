"""cocotb test for rtl/fft/fft_agu.sv: the address sequence must match
fft_model.agu_sequence() for every butterfly, and busy/last must behave."""

import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "python"))
from fft_model import agu_sequence  # noqa: E402

LOG2N = 9  # module default


def u(sig) -> int:
    return int(str(sig.value), 2)


async def reset_and_start(dut):
    cocotb.start_soon(Clock(dut.clk, 40, "ns").start(start_high=False))
    dut.rst.value = 1
    dut.start.value = 0
    dut.advance.value = 0
    for _ in range(2):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst.value = 0
    await FallingEdge(dut.clk)
    dut.start.value = 1
    await FallingEdge(dut.clk)
    dut.start.value = 0


@cocotb.test()
async def full_sequence_matches_model(dut):
    """Advance every cycle; record (a, b, k) while busy; compare with the model."""
    await reset_and_start(dut)
    expected = agu_sequence(LOG2N)
    dut.advance.value = 1

    got = []
    for _ in range(len(expected) + 10):
        await ReadOnly()
        if not u(dut.busy):
            break
        got.append((u(dut.addr_a), u(dut.addr_b), u(dut.tw_k)))
        is_last = len(got) == len(expected)
        assert u(dut.last) == int(is_last), f"butterfly {len(got) - 1}: last={u(dut.last)}"
        await FallingEdge(dut.clk)

    assert len(got) == len(expected), f"busy for {len(got)} butterflies, expected {len(expected)}"
    for i, (g, e) in enumerate(zip(got, expected)):
        assert g == e, f"butterfly {i} (stage {i // 256}): got (a,b,k)={g}, expected {e}"


@cocotb.test()
async def holds_still_without_advance(dut):
    """With advance low, the addresses must not change."""
    await reset_and_start(dut)
    await ReadOnly()
    first = (u(dut.addr_a), u(dut.addr_b), u(dut.tw_k), u(dut.busy))
    for _ in range(5):
        await FallingEdge(dut.clk)
        await ReadOnly()
        now = (u(dut.addr_a), u(dut.addr_b), u(dut.tw_k), u(dut.busy))
        assert now == first, f"changed without advance: {first} -> {now}"
    assert first == (0, 1, 0, 1), f"after start expected a=0 b=1 k=0 busy=1, got {first}"
