# Timing constraints for top_spectrum (Phase 3).

# 27 MHz crystal
create_clock -name clk_sys -period 37.037 -waveform {0 18.518} [get_ports {clk}]

# PLL serial clock (126 MHz) and pixel clock (126 / 5 = 25.2 MHz).
# If the timing report says it can't find these nets, open its Clock Summary
# section and use the clock names Gowin lists there instead.
create_clock -name clk_ser -period 7.937  [get_nets {ser_clk}]
create_clock -name clk_pix -period 39.683 [get_nets {pix_clk}]

# The only path between the crystal domain and the video domain is the async
# FIFO, whose pointers cross through 2-FF synchronizers, so the tools must not
# time paths between the two domains.
set_clock_groups -asynchronous -group [get_clocks {clk_sys}] -group [get_clocks {clk_pix clk_ser}]
