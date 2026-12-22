"""cocotb tests for rtl/hdmi/tmds_encoder.sv.

Checks the two promises a TMDS encoder makes:
  1. Every symbol decodes back to the exact byte that went in.
  2. The stream stays DC-balanced: the running count of (1s - 0s) stays small.
Plus: during blanking it sends the four standard control symbols.
"""

import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

CTRL = {0b00: 0b1101010100, 0b01: 0b0010101011, 0b10: 0b0101010100, 0b11: 0b1010101011}
DISPARITY_LIMIT = 10  # reference model never exceeds 8


def decode(q: int) -> int:
    """Reference TMDS decoder (what the monitor does)."""
    data = q & 0xFF
    if (q >> 9) & 1:            # bit 9: data bits were inverted
        data = ~data & 0xFF
    out = data & 1
    for i in range(1, 8):
        bit = ((data >> i) ^ (data >> (i - 1))) & 1
        if not (q >> 8) & 1:    # bit 8 = 0: XNOR chain was used
            bit ^= 1
        out |= bit << i
    return out


def ones(v: int) -> int:
    return bin(v).count("1")


async def setup(dut):
    cocotb.start_soon(Clock(dut.clk, 40, "ns").start(start_high=False))
    dut.rst.value = 1
    dut.de.value = 0
    dut.d.value = 0
    dut.c.value = 0
    for _ in range(3):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst.value = 0


async def send(dut, de: int, d: int, c: int) -> int:
    """Drive one input on the falling edge, return the symbol after the next rising edge."""
    await FallingEdge(dut.clk)
    dut.de.value = de
    dut.d.value = d
    dut.c.value = c
    await RisingEdge(dut.clk)
    await ReadOnly()
    return int(str(dut.q.value), 2)


@cocotb.test()
async def data_round_trips_and_stays_balanced(dut):
    """Random and worst-case bytes: each decodes exactly; DC balance stays bounded."""
    await setup(dut)
    random.seed(7)
    stimulus = [random.randrange(256) for _ in range(4000)]
    for pattern in (0x00, 0xFF, 0x0F, 0x55, 0x10):   # patterns that stress the balancer
        stimulus += [pattern] * 300

    running = 0
    for i, byte in enumerate(stimulus):
        q = await send(dut, 1, byte, 0)
        assert decode(q) == byte, f"sample {i}: sent {byte:#04x}, symbol {q:010b} decodes to {decode(q):#04x}"
        running += 2 * ones(q) - 10
        assert abs(running) <= DISPARITY_LIMIT, f"sample {i}: running disparity {running}"


@cocotb.test()
async def blanking_sends_control_symbols(dut):
    """With de = 0, each {c1, c0} value maps to its standard control symbol."""
    await setup(dut)
    for c, expected in CTRL.items():
        q = await send(dut, 0, 0xA5, c)
        assert q == expected, f"c={c:02b}: expected {expected:010b}, got {q:010b}"
