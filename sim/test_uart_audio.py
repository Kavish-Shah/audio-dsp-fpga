"""cocotb test for rtl/stream/uart_audio.sv (uart_rx + sample_assembler).

Drives the serial line bit by bit, exactly like the USB chip would, using the same
encode() the Mac script uses. Starts with a stray half-sample to check the stream
re-synchronizes, and leaves random idle gaps between bytes.

The Makefile sets CLKS_PER_BIT = 8 (instead of 27) to keep the sim short.
"""

import random
import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "python"))
from stream_audio import encode  # noqa: E402

CLKS_PER_BIT = 8


def sval(sig) -> int:
    bits = str(sig.value)
    v = int(bits, 2)
    return v - (1 << len(bits)) if bits[0] == "1" else v


async def send_byte(dut, b):
    """One 8N1 frame: start bit, 8 data bits LSB first, stop bit."""
    for level in [0] + [(b >> i) & 1 for i in range(8)] + [1]:
        dut.rx.value = level
        for _ in range(CLKS_PER_BIT):
            await FallingEdge(dut.clk)


@cocotb.test()
async def samples_survive_the_wire(dut):
    random.seed(4)
    cocotb.start_soon(Clock(dut.clk, 37, "ns").start(start_high=False))
    dut.rx.value = 1          # line idles high
    dut.rst.value = 1
    for _ in range(4):
        await FallingEdge(dut.clk)
    dut.rst.value = 0

    samples = [8191, -8192, 0, 1, -1, 4096, -4097] + [random.randint(-8192, 8191) for _ in range(300)]
    stream = bytes([0x35]) + encode(samples)   # 0x35 = a stray second-half byte: must be ignored

    got = []

    async def monitor():
        while True:
            await RisingEdge(dut.clk)
            await ReadOnly()
            if int(str(dut.sample_valid.value), 2):
                got.append(sval(dut.sample))

    cocotb.start_soon(monitor())

    for b in stream:
        await send_byte(dut, b)
        for _ in range(random.choice([0, 0, 1, 5])):        # occasional idle gaps
            for _ in range(CLKS_PER_BIT):
                await FallingEdge(dut.clk)
    for _ in range(3 * CLKS_PER_BIT):
        await FallingEdge(dut.clk)

    want = [s * 4 for s in samples]                          # 14-bit -> 16-bit (<< 2)
    assert len(got) == len(want), f"got {len(got)} samples, expected {len(want)}"
    for i, (g, w) in enumerate(zip(got, want)):
        assert g == w, f"sample {i}: got {g}, expected {w}"
