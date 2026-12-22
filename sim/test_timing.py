"""cocotb test for rtl/hdmi/video_timing.sv.

The Makefile shrinks the timing parameters (a 16x8 "screen") so a whole frame
simulates in milliseconds. The logic is identical at 640x480; only the numbers change.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

# Must match the -P overrides for TEST=timing in the Makefile.
H_ACTIVE, H_FRONT, H_SYNC, H_BACK = 16, 2, 3, 4
V_ACTIVE, V_FRONT, V_SYNC, V_BACK = 8, 1, 2, 3
H_TOTAL = H_ACTIVE + H_FRONT + H_SYNC + H_BACK
V_TOTAL = V_ACTIVE + V_FRONT + V_SYNC + V_BACK


def bit(sig) -> int:
    return int(str(sig.value), 2)


@cocotb.test()
async def frame_has_correct_shape(dut):
    """Over two full frames: line length, sync widths, visible area, frame length."""
    cocotb.start_soon(Clock(dut.clk, 40, "ns").start(start_high=False))
    dut.rst.value = 1
    for _ in range(3):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst.value = 0

    # Wait for the first frame_start, then record two frames of outputs.
    while True:
        await RisingEdge(dut.clk)
        await ReadOnly()
        if bit(dut.frame_start):
            break

    samples = []
    for _ in range(2 * H_TOTAL * V_TOTAL):
        samples.append((bit(dut.hsync), bit(dut.vsync), bit(dut.de), bit(dut.x), bit(dut.y)))
        await RisingEdge(dut.clk)
        await ReadOnly()

    frame = samples[: H_TOTAL * V_TOTAL]
    lines = [frame[i * H_TOTAL:(i + 1) * H_TOTAL] for i in range(V_TOTAL)]

    # Every line: H_ACTIVE visible pixels on visible lines, hsync low for exactly H_SYNC clocks
    for row, line in enumerate(lines):
        de_count = sum(s[2] for s in line)
        expect_de = H_ACTIVE if row < V_ACTIVE else 0
        assert de_count == expect_de, f"line {row}: {de_count} visible pixels, expected {expect_de}"
        hsync_low = sum(1 for s in line if s[0] == 0)
        assert hsync_low == H_SYNC, f"line {row}: hsync low for {hsync_low} clocks, expected {H_SYNC}"
        first_low = next(i for i, s in enumerate(line) if s[0] == 0)
        assert first_low == H_ACTIVE + H_FRONT, f"line {row}: hsync starts at {first_low}"

    # vsync low for exactly V_SYNC whole lines, starting after the front porch
    vsync_rows = [row for row, line in enumerate(lines) if line[0][1] == 0]
    assert vsync_rows == list(range(V_ACTIVE + V_FRONT, V_ACTIVE + V_FRONT + V_SYNC)), vsync_rows

    # Visible pixels carry the right coordinates
    for row in range(V_ACTIVE):
        for col in range(H_ACTIVE):
            _, _, de, x, y = lines[row][col]
            assert de == 1 and x == col and y == row, f"pixel ({col},{row}) reported as ({x},{y}) de={de}"

    # The second frame is identical to the first (the counters wrap cleanly)
    assert samples[H_TOTAL * V_TOTAL:] == frame, "second frame differs from the first"
