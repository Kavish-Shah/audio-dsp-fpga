"""cocotb test for the Day 1 blinky.

The Makefile shrinks the divider (CLK_HZ=8, STEP_HZ=1) so the LED steps
every 8 clock cycles instead of every 6.75 million, so the sim takes milliseconds.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, ReadOnly

DIV = 8  # must equal CLK_HZ / STEP_HZ set in the Makefile


def lit_pattern(dut) -> int:
    """LEDs are active-low, so invert the pins to get the one-hot pattern."""
    pins = int(str(dut.led.value), 2)
    return ~pins & 0x3F


def rotate_left(x: int) -> int:
    return ((x << 1) | (x >> 5)) & 0x3F


@cocotb.test()
async def led_walks_one_step_per_div(dut):
    """One LED is lit, and it moves one position every DIV clock cycles."""
    cocotb.start_soon(Clock(dut.clk, 37, "ns").start(start_high=False))

    # After the first edge, the counter has started but the LED hasn't moved.
    await ClockCycles(dut.clk, 1)
    await ReadOnly()
    expected = 0b000001
    assert lit_pattern(dut) == expected, f"start: got {lit_pattern(dut):06b}"

    # The first step lands on edge DIV (DIV-1 more edges), then every DIV edges.
    wait = DIV - 1
    for step in range(12):  # two full laps around the 6 LEDs
        await ClockCycles(dut.clk, wait)
        await ReadOnly()
        expected = rotate_left(expected)
        got = lit_pattern(dut)
        assert got == expected, f"step {step}: expected {expected:06b}, got {got:06b}"
        wait = DIV
