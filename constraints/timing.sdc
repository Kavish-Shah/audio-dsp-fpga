# Timing constraints. Tells the tools how fast each clock runs so they can
# check every path meets it (the "slack" in the timing report).

# 27 MHz onboard crystal -> 37.037 ns period
create_clock -name clk_sys -period 37.037 -waveform {0 18.518} [get_ports {clk}]

# Phase 1 adds here:
#   - the PLL's 126 MHz serial clock and 25.2 MHz pixel clock
#   - set_clock_groups -asynchronous between clk_sys and the pixel clock,
#     because the only legal path between them is the async FIFO
