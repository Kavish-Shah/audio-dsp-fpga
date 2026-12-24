"""cocotb test for rtl/spectrum/async_fifo.sv with two unrelated clocks.

Writer and reader run on different clocks (37.0 ns vs 39.7 ns, like the board's
27 MHz and 25.2 MHz) and push/pop at random. Checks: every word comes out once,
in order, unchanged; the writer never writes when full; the reader never reads when empty.
"""

import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge, Timer

N_WORDS = 3000


def u(sig) -> int:
    return int(str(sig.value), 2)


async def reset(dut):
    dut.wrst.value = 1
    dut.rrst.value = 1
    dut.winc.value = 0
    dut.rinc.value = 0
    dut.wdata.value = 0
    await Timer(400, "ns")
    await FallingEdge(dut.wclk)
    dut.wrst.value = 0
    await FallingEdge(dut.rclk)
    dut.rrst.value = 0


@cocotb.test()
async def words_cross_in_order(dut):
    random.seed(11)
    cocotb.start_soon(Clock(dut.wclk, 37, "ns").start(start_high=False))
    cocotb.start_soon(Clock(dut.rclk, 39.7, "ns").start(start_high=False))
    await reset(dut)

    words = [random.randrange(1 << 10) for _ in range(N_WORDS)]
    received = []

    async def write_side():
        i = 0
        while i < len(words):
            await FallingEdge(dut.wclk)
            full = u(dut.wfull)
            if not full and random.random() < 0.7:
                dut.winc.value = 1
                dut.wdata.value = words[i]
                i += 1
            else:
                dut.winc.value = 0
        await FallingEdge(dut.wclk)
        dut.winc.value = 0

    async def read_side():
        while len(received) < len(words):
            await FallingEdge(dut.rclk)
            empty = u(dut.rempty)
            if not empty and random.random() < 0.6:
                received.append(u(dut.rdata))   # first-word fall-through: data is already there
                dut.rinc.value = 1
            else:
                dut.rinc.value = 0

    w = cocotb.start_soon(write_side())
    r = cocotb.start_soon(read_side())
    await w
    await r

    assert len(received) == len(words)
    for i, (got, want) in enumerate(zip(received, words)):
        assert got == want, f"word {i}: got {got}, expected {want}"


@cocotb.test()
async def fills_up_and_drains(dut):
    """Write until full (reader stopped), check depth, then drain and check empty."""
    cocotb.start_soon(Clock(dut.wclk, 37, "ns").start(start_high=False))
    cocotb.start_soon(Clock(dut.rclk, 39.7, "ns").start(start_high=False))
    await reset(dut)

    written = 0
    while True:
        await FallingEdge(dut.wclk)
        if u(dut.wfull):
            dut.winc.value = 0
            break
        dut.winc.value = 1
        dut.wdata.value = written & 0x3FF
        written += 1
        assert written <= 200, "never reported full"
    assert written == 128, f"FIFO took {written} words before full, expected 128"

    out = []
    for _ in range(4):                 # let the write pointer reach the read side
        await FallingEdge(dut.rclk)
    while True:
        await FallingEdge(dut.rclk)
        if u(dut.rempty):
            dut.rinc.value = 0
            break
        out.append(u(dut.rdata))
        dut.rinc.value = 1
    assert out == [i & 0x3FF for i in range(128)], "drained data wrong"
